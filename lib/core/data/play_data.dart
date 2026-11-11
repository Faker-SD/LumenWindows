import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

import '../net/live_proxy.dart' show liveTvProxy;
import '../db.dart';
import '../knobs.dart';
import 'player_prefs.dart' show picturePref, zoomPref;
import '../sources/private_address.dart';
import '../sources/xtream_client.dart';
import '../store.dart';
import 'channel_data.dart';
import 'multi_try_data.dart';
import 'version_data.dart';

// Multi's limits moved out to keep this file small. Callers still find them here.
export 'multi_try_data.dart';

/// Past this share of a title it counts as finished.
const finishedAt = 0.92;

// ---------------------------------------------------------------------------
// HLS master playlists. See the note at the top of engine.dart for why these
// are read at all. Variant URLs can carry a provider's token, so they stay in
// memory and only [HlsVariant.label] ever reaches the screen.
// ---------------------------------------------------------------------------

class HlsVariant {
  const HlsVariant(this.url, this.bandwidth, this.height, this.audioGroup, this.hasVideo);
  final String url;
  final int bandwidth;
  final int height;
  final String? audioGroup;
  final bool hasVideo;

  String get label {
    final rate = bandwidth > 0 ? '${(bandwidth / 1e6).toStringAsFixed(1)} Mbps' : '';
    return [if (height > 0) '${height}p', if (rate.isNotEmpty) rate].join(' · ');
  }
}

class HlsMaster {
  const HlsMaster(this.variants, this.separateAudio, this.hasExtraTracks);
  final List<HlsVariant> variants;

  /// Audio groups whose default track is its own playlist.
  final Set<String> separateAudio;

  /// Any alternate audio or subtitle playlist.
  final bool hasExtraTracks;

  /// The one variant to open directly, or null to open the master as it is.
  ///
  /// Null keeps whatever a direct open would lose: a short list is quick
  /// anyway, a film's subtitles matter, and separately carried audio drifts on
  /// a live stream when it is loaded as a second file.
  HlsVariant? choose({required bool live, int? maxHeight, int? pinned}) {
    final video = variants.where((v) => v.hasVideo).toList();
    if (video.isEmpty) return null;
    if (pinned == null && (video.length < 3 || (!live && hasExtraTracks))) return null;
    video.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    final HlsVariant pick;
    if (pinned != null) {
      pick = video.where((v) => v.height == pinned).firstOrNull ?? video.first;
    } else if (maxHeight != null) {
      pick = video.where((v) => v.height <= maxHeight).firstOrNull ?? video.last;
    } else {
      pick = video.first;
    }
    return separateAudio.contains(pick.audioGroup) ? null : pick;
  }
}

Map<String, String> _attrs(String line) => {
  for (final m in RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)').allMatches(line)) m[1]!: m[2]!.replaceAll('"', ''),
};

/// Null when the text is not a master playlist.
HlsMaster? parseMaster(String text, Uri base) {
  final lines = const LineSplitter().convert(text).map((l) => l.trim()).toList();
  if (lines.isEmpty || !lines.first.startsWith('#EXTM3U')) return null;
  final variants = <HlsVariant>[];
  final audio = <String, List<Map<String, String>>>{};
  var extra = false;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.startsWith('#EXT-X-MEDIA:')) {
      final a = _attrs(l);
      if (a['URI'] != null) extra = true;
      if (a['TYPE'] == 'AUDIO') (audio[a['GROUP-ID'] ?? ''] ??= []).add(a);
    } else if (l.startsWith('#EXT-X-STREAM-INF:')) {
      final uri = lines.skip(i + 1).where((n) => n.isNotEmpty && !n.startsWith('#')).firstOrNull;
      if (uri == null) continue;
      final a = _attrs(l);
      final size = a['RESOLUTION']?.toLowerCase().split('x') ?? const [];
      final height = size.length == 2 ? int.tryParse(size[1]) ?? 0 : 0;
      final codecs = (a['CODECS'] ?? '').toLowerCase();
      final video = height > 0 || codecs.isEmpty || RegExp(r'avc|hvc|hev|vp0?9|av01|dvh').hasMatch(codecs);
      variants.add(HlsVariant(base.resolve(uri).toString(), int.tryParse(a['BANDWIDTH'] ?? '') ?? 0, height, a['AUDIO'], video));
    }
  }
  if (variants.isEmpty) return null;
  final separate = <String>{
    for (final g in audio.entries)
      if ((g.value.where((a) => a['DEFAULT'] == 'YES').firstOrNull ?? g.value.first)['URI'] != null) g.key,
  };
  return HlsMaster(variants, separate, extra);
}

/// Worth one extra request? Only for playlists that can list variants. Xtream
/// paths are skipped: those playlists are single streams, and on a one-stream
/// account an extra request can take the only slot.
bool hlsWorthProbing(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !u.path.toLowerCase().endsWith('.m3u8')) return false;
  if (!u.isScheme('http') && !u.isScheme('https')) return false;
  return !RegExp(r'^/(live|movie|series)/[^/]+/[^/]+/[^/]+$').hasMatch(u.path);
}

/// Any failure returns null and playback opens the URL as usual. Errors from
/// `http` quote the URL, so they are dropped here and never passed on.
Future<HlsMaster?> fetchMaster(String url) async {
  // Live TV only, so through Live TV's proxy when it is on, wherever it moves to.
  final client = IOClient(HttpClient()..findProxy = liveTvProxy);
  try {
    final req = http.Request('GET', Uri.parse(url))..headers['User-Agent'] = agentOr('libmpv');
    final res = await client.send(req).timeout(const Duration(milliseconds: 2500));
    if (res.statusCode != 200) return null;
    final body = await res.stream.take(64).fold<List<int>>([], (a, b) => a..addAll(b)).timeout(const Duration(milliseconds: 2500));
    final base = res is http.BaseResponseWithUrl ? (res as http.BaseResponseWithUrl).url : Uri.parse(url);
    return parseMaster(utf8.decode(body, allowMalformed: true), base);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

class StreamStats {
  const StreamStats({this.width, this.height, this.fps, this.codec, this.audio, this.hardware, this.bitrate, this.buffered, this.dropped, this.reconnects = 0, this.container, this.engine});
  final int? width;
  final int? height;
  final double? fps;
  final String? codec;
  final String? audio;
  final String? hardware;
  final double? bitrate;
  final double? buffered;
  final int? dropped;
  final int reconnects;
  final String? container;
  final String? engine;

  List<(String, String)> rows() {
    const none = 'Not known yet';
    final hw = hardware == null || hardware!.isEmpty ? none : (hardware == 'no' ? 'Off' : 'On ($hardware)');
    return [
      if (container != null) ('Container', container!),
      ('Resolution', width == null || height == null ? none : '$width x $height'),
      ('Frame rate', fps == null ? none : '${fps!.toStringAsFixed(fps! % 1 == 0 ? 0 : 2)} fps'),
      ('Video codec', codec ?? none),
      ('Audio codec', audio ?? none),
      ('Hardware decoding', hw),
      ('Bitrate', bitrate == null ? none : '${(bitrate! / 1e6).toStringAsFixed(1)} Mbps'),
      ('Buffer', buffered == null ? none : '${buffered!.toStringAsFixed(1)} s'),
      ('Dropped frames', dropped == null ? none : '$dropped'),
      ('Reconnects', '$reconnects'),
      if (engine != null) ('Engine', engine!),
    ];
  }

  /// What to paste into a support thread. It holds only the rows above, and a
  /// row that somehow reads like an address is dropped, so neither a stream's
  /// URL nor a host or password can travel with it.
  String report() => [
    'Vesper stream stats',
    for (final (name, value) in rows())
      if (!_addressy.hasMatch(value)) '$name: $value',
  ].join('\n');
}

final _addressy = RegExp(r'://|/(live|movie|series|timeshift)/|\b\d{1,3}(\.\d{1,3}){3}\b|\.m3u8?\b|[?&](username|password|token)=', caseSensitive: false);

// ---------------------------------------------------------------------------
// "Why won't it play". Only local facts and plain words reach the screen.
// ---------------------------------------------------------------------------

class Diagnosis {
  const Diagnosis(this.title, this.body);
  final String title;
  final String body;
}

/// What a provider's server said, if anything.
class ProviderCheck {
  const ProviderCheck({this.answered = false, this.status, this.accountActive, this.activeStreams, this.maxStreams});
  final bool answered;
  final int? status;
  final bool? accountActive;
  final int? activeStreams;
  final int? maxStreams;
}

// Past this a list is too long to walk with a remote anyway.
const _folderMost = 5000;

const _privateNetwork = Diagnosis('This source may be on a private network', privateAddressHelp);

/// [privateAddress] is about the words only. An address that answers never gets them.
Diagnosis explainFailure({required bool internet, required ProviderCheck provider, int inUseHere = 0, int? limit, bool privateAddress = false}) {
  if (!provider.answered && privateAddress) return _privateNetwork;
  if (!internet) return const Diagnosis('No internet connection', 'This PC cannot reach the internet right now. Check your network, then try again.');
  if (!provider.answered) return const Diagnosis('Your provider is not answering', 'Your internet is working, but the provider\'s server did not respond. It may be down for a while.');
  if (provider.accountActive == false) return const Diagnosis('Your account is not active', 'The provider says this account has expired or been turned off. Check with your provider.');
  final max = provider.maxStreams ?? limit;
  final busy = provider.activeStreams ?? inUseHere;
  final s = provider.status;
  if (max != null && max > 0 && busy >= max) {
    return Diagnosis('Your stream limit is probably reached', 'This account allows $max at a time and $busy ${busy == 1 ? 'is' : 'are'} in use. Stop one, here or on another device, then try again.');
  }
  if (s == 429 || s == 456 || s == 458 || s == 503 || s == 509) return const Diagnosis('Your stream limit is probably reached', 'The provider turned this stream away, which usually means too many are playing at once. Stop one, here or on another device, then try again.');
  if (s == 403) return const Diagnosis('The provider blocked this stream', 'The server turned this connection away. That is usually about your network or location. If this account needs a VPN, connect it and try again. If you are already on one, turn it off or change location. It can also mean this channel is not in your plan.');
  if (s == 451) return const Diagnosis('Not available in your country', 'The server says this stream cannot be shown where you are. If your provider told you to use a VPN, connect it and try again.');
  if (s == 401 || s == 402 || s == 407) return const Diagnosis('The provider refused this stream', 'The login may have expired, or this channel may not be part of your plan. Check with your provider.');
  if (s == 404 || s == 410) return const Diagnosis('This channel is gone', 'The provider no longer has it at this address. Refreshing the source may bring back the new one.');
  if (s != null && s >= 500) return const Diagnosis('Your provider is having trouble', 'Its server answered with an error. That is usually temporary, so try again in a few minutes.');
  return const Diagnosis('This channel is not sending video', 'Your internet and your provider both look fine, so the fault is probably this channel. Try another one, or come back later.');
}

/// A name lookup through the user's own DNS is enough to tell if the internet is
/// up, and it contacts no outside server, even with sports turned off.
Future<bool> _online() async {
  try {
    final found = await InternetAddress.lookup('example.com').timeout(const Duration(seconds: 3));
    return found.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Only the status matters, so the stream is dropped as soon as headers land.
Future<int?> streamStatus(String url) async {
  final u = Uri.tryParse(url);
  if (u == null || (!u.isScheme('http') && !u.isScheme('https'))) return null;
  // Live TV only, so through Live TV's proxy when it is on, wherever it moves to.
  final client = IOClient(HttpClient()..findProxy = liveTvProxy);
  try {
    final res = await client.send(http.Request('GET', u)..headers['User-Agent'] = agentOr('libmpv')).timeout(const Duration(seconds: 5));
    return res.statusCode;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Picture shapes, in menu order. The player turns these into a real fit.
const pictureShapes = ['Fit', 'Fill', 'Stretch', '4:3', '16:9', '2.39:1'];
const pictureZooms = [1.0, 1.1, 1.25, 1.5];

/// What can be the default for every channel.
const zoomChoice = 'Zoom 1.1x';
const pictureChoices = [...pictureShapes, zoomChoice];
const defaultPicturePref = 'picture.default';

/// How one channel fills the screen.
class PictureChoice {
  const PictureChoice(this.shape, this.zoom);
  final String shape;
  final double zoom;

  /// A bad or old value is the plain picture, never a broken one.
  static PictureChoice parse(String? text) {
    if (text == zoomChoice) return const PictureChoice('Fit', 1.1);
    final parts = (text ?? '').split('|');
    final zoom = parts.length > 1 ? double.tryParse(parts[1]) : null;
    return PictureChoice(pictureShapes.contains(parts[0]) ? parts[0] : 'Fit', pictureZooms.contains(zoom) ? zoom! : 1);
  }
}

class MultiMemory {
  const MultiMemory(this.layout, this.sound, this.tiles);
  final int? layout;
  final int sound;
  final Map<int, String> tiles;
}

extension PlayData on Store {
  /// Where to pick up a title, whichever of its copies stopped there. Finished
  /// titles start over.
  int resumePoint(String id) {
    final r = resumeRow(id);
    if (r == null) return 0;
    final pos = r['pos_ms'] as int;
    final len = (r['len_ms'] as int?) ?? 0;
    return len > 0 && pos / len >= finishedAt ? 0 : pos;
  }

  /// Finishing clears the resume point and stamps `watched`, so Continue
  /// Watching drops the title and a title page can tell it was finished.
  /// Does not notify: the player also calls this while it is being torn down.
  void noteProgress(String id, int posMs, int lenMs) {
    if (lenMs <= 0) return;
    if (posMs / lenMs >= finishedAt) {
      dropResume(id);
      db.execute('INSERT OR REPLACE INTO watched (item_id, at) VALUES (?, ?)', [id, nowS()]);
    } else if (posMs >= 5000) {
      saveResume(id, posMs, lenMs);
    }
  }

  Row0? nextEpisode(Row0 e) => sql(
    'SELECT * FROM episode WHERE show_id = ? AND (season > ? OR (season = ? AND number > ?)) ORDER BY season, number LIMIT 1',
    [e['show_id'], e['season'], e['season'], e['number']],
  ).firstOrNull;

  /// The channel before or after this one in the order the lists show, skipping
  /// anything hidden.
  /// The next channel. [within] keeps to one list and goes round at its ends,
  /// which is how a remote walks a favorites folder.
  String? neighbourChannel(String id, int step, {ChannelView? within}) {
    if (within != null && !within.isAll) {
      final ids = channelIdsOn(db, within, limit: _folderMost, offset: 0);
      if (ids.isEmpty) return null;
      final at = ids.indexOf(id);
      final to = ids[at < 0 ? 0 : (at + (step > 0 ? 1 : -1)) % ids.length];
      return to == id ? null : to;
    }
    final me = _spot(id);
    if (me == null) return null;
    final (way, dir) = step > 0 ? ('>', 'ASC') : ('<', 'DESC');
    return sql(
      'SELECT i.id FROM item i INDEXED BY item_place WHERE $liveVisible AND i.source_id = ? AND ($chanPlace, i.id) $way (?, ?) ORDER BY $chanPlace $dir, i.id $dir LIMIT 1',
      [me.source, me.place, id],
    ).firstOrNull?['id'] as String?;
  }

  ({int source, num place})? _spot(String id) {
    final r = sql('SELECT i.source_id, $chanPlace AS place FROM item i WHERE i.id = ?', [id]).firstOrNull;
    return r == null ? null : (source: r['source_id'] as int, place: r['place'] as num);
  }

  /// The first or last channel of a source's list.
  String? edgeChannel(String id, {required bool last}) {
    final me = item(id);
    if (me == null) return null;
    return sql('SELECT i.id FROM item i WHERE $liveVisible AND i.source_id = ? ORDER BY $chanPlace ${last ? 'DESC' : 'ASC'} LIMIT 1', [me['source_id']]).firstOrNull?['id'] as String?;
  }

  /// Channels matching a name or a channel number, exact numbers first. Paged.
  List<Row0> pickChannels(String text, {int limit = 60, int offset = 0}) {
    final t = text.trim();
    if (t.isEmpty) return channels(limit: limit, offset: offset);
    final like = '%${t.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';
    final n = int.tryParse(t);
    return sql(
      "${channelSql(nowS())} WHERE $liveVisible AND (COALESCE(i.custom_name, i.title) LIKE ? ESCAPE '\\' ${n == null ? '' : 'OR $chanNumber = ?'}) ORDER BY ${n == null ? '' : '($chanNumber = $n) DESC, '}$chanOrder LIMIT ? OFFSET ?",
      [like, ?n, limit, offset],
    );
  }

  String _overlayWhere(int tab) => switch (tab) {
    1 => '$liveVisible AND i.id IN (SELECT item_id FROM star)',
    2 => '$liveVisible AND i.id IN (SELECT item_id FROM watched)',
    _ => liveVisible,
  };

  /// One page of the player's guide. Tab 0 is all, 1 starred, 2 recent.
  List<Row0> overlayPage(int tab, int offset, int limit) => sql(
    "${channelSql(nowS())} WHERE ${_overlayWhere(tab)} ORDER BY ${tab == 2 ? '(SELECT at FROM watched w WHERE w.item_id = i.id) DESC' : chanOrder} LIMIT ? OFFSET ?",
    [limit, offset],
  );

  int overlayCount(int tab) => sql('SELECT count(*) n FROM item i WHERE ${_overlayWhere(tab)}').first['n'] as int;

  /// Where a channel sits in the full list, so the guide can open on it.
  int overlayIndex(String id) {
    final me = _spot(id);
    if (me == null) return 0;
    return sql('SELECT count(*) n FROM item i WHERE $liveVisible AND (i.source_id, $chanPlace, i.id) < (?, ?, ?)', [me.source, me.place, id]).first['n'] as int;
  }

  Row0? gameRow(String id) => sql('SELECT * FROM game WHERE id = ?', [id]).firstOrNull;
  List<Row0> liveGames() => games().where((g) => g['state'] == 'in').toList();
  String sourceName(int sourceId) => (sql('SELECT name FROM source WHERE id = ?', [sourceId]).firstOrNull?['name'] as String?) ?? 'This source';

  /// Opens a channel without it counting as something the user watched.
  Future<Playable?> playQuietly(String id) async {
    final before = sql('SELECT at FROM watched WHERE item_id = ?', [id]).firstOrNull?['at'] as int?;
    final pl = await playChannel(id);
    if (before == null) {
      db.execute('DELETE FROM watched WHERE item_id = ?', [id]);
    } else {
      db.execute('UPDATE watched SET at = ? WHERE item_id = ?', [before, id]);
    }
    return pl;
  }

  /// The best feed of a channel not tried yet, and marks it tried.
  Future<Playable?> fallbackFeed(String home, Set<String> tried, {bool quiet = false}) async {
    for (final f in feeds(home)) {
      final id = f['id'] as String;
      if (!tried.add(id)) continue;
      final pl = quiet ? await playQuietly(id) : await playChannel(id);
      if (pl != null) return pl;
    }
    return null;
  }

  /// Looks at the connection, the provider and the account, in that order.
  Future<Diagnosis> diagnose(Playable p, {int inUseHere = 0}) async {
    final results = await Future.wait<Object?>([_online(), streamStatus(p.url)]);
    final internet = results[0] as bool;
    final status = results[1] as int?;
    final me = p.itemId == null ? null : item(p.itemId!.split('#').first);
    final source = me == null ? null : me['source_id'] as int;
    final account = source == null ? null : await _account(source, p.url);
    final limit = source == null ? null : multiLimit(source);
    return explainFailure(
      internet: internet,
      inUseHere: inUseHere,
      limit: limit,
      privateAddress: looksPrivateAddress(p.url) || (source != null && sourceLooksPrivate(source)),
      provider: ProviderCheck(answered: status != null || account != null, status: status, accountActive: account?.$1, activeStreams: account?.$2, maxStreams: account?.$3),
    );
  }

  /// Whether a source's own address looks like it is on a private network.
  bool sourceLooksPrivate(int sourceId) {
    final s = sql('SELECT host, url FROM source WHERE id = ?', [sourceId]).firstOrNull;
    return s != null && looksPrivateAddress((s['host'] ?? s['url']) as String?);
  }

  /// What to say when a channel gives no link to open. A portal makes its link
  /// at play time, so one it can't reach ends here and not in the player.
  Diagnosis cannotOpen(String? channelId) {
    final me = channelId == null ? null : item(channelId);
    final private = me != null && sourceLooksPrivate(me['source_id'] as int);
    return private ? _privateNetwork : const Diagnosis('This title cannot be opened', 'Its source may have been removed. Refresh the source, then try again.');
  }

  /// Xtream reports the account's state. The password is read back from the
  /// URL already in memory and is used for this one call to the same provider.
  Future<(bool, int?, int?)?> _account(int sourceId, String url) async {
    final s = sql('SELECT type, host, username FROM source WHERE id = ?', [sourceId]).firstOrNull;
    if (s == null || s['type'] != 'xtream' || s['host'] == null) return null;
    final parts = Uri.tryParse(url)?.pathSegments ?? const [];
    if (parts.length != 4 || parts[1] != s['username']) return null;
    final c = XtreamClient(base: s['host'] as String, user: parts[1], password: parts[2]);
    try {
      final info = await c.login().timeout(const Duration(seconds: 6));
      final u = (info['user_info'] as Map?) ?? const {};
      return ('${u['status'] ?? 'Active'}'.toLowerCase() == 'active', int.tryParse('${u['active_cons']}'), int.tryParse('${u['max_connections']}'));
    } on XtreamAuthFailure {
      return (false, null, null);
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// The channel's own choice, or the default for every channel from Settings.
  PictureChoice pictureFor(String id) => PictureChoice.parse(pref('picture.$id') ?? pref(defaultPicturePref) ?? '${pref(picturePref) ?? pictureShapes.first}|${pref(zoomPref) ?? 1.0}');

  void savePicture(String id, PictureChoice p) => setPref('picture.$id', '${p.shape}|${p.zoom}');

  String get defaultPicture => pictureChoices.contains(pref(defaultPicturePref)) ? pref(defaultPicturePref)! : pictureShapes.first;

  void setDefaultPicture(String choice) => setPref(defaultPicturePref, choice);

  void saveMulti(int layout, int sound, Map<int, String> tiles) {
    setPref('multi.layout', '$layout');
    setPref('multi.sound', '$sound');
    setPref('multi.tiles', jsonEncode({for (final t in tiles.entries) '${t.key}': t.value}));
  }

  MultiMemory loadMulti() {
    final Map<int, String> tiles = {};
    try {
      final m = jsonDecode(pref('multi.tiles') ?? '{}') as Map<String, dynamic>;
      m.forEach((k, v) {
        final slot = int.tryParse(k);
        if (slot != null && v is String) tiles[slot] = v;
      });
    } catch (_) {
      // A damaged preference only costs the remembered tiles.
    }
    return MultiMemory(int.tryParse(pref('multi.layout') ?? ''), int.tryParse(pref('multi.sound') ?? '') ?? 0, tiles);
  }
}
