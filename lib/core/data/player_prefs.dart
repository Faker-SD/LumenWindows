import 'dart:io' show Platform;

import '../db.dart';
import '../device.dart';
import '../knobs.dart';
import '../store.dart';
import 'play_data.dart';
import 'later_data.dart';

// What the Playback page saves, and the decisions made from it. Everything that
// can go wrong here is a plain function, because a real player can't run in a test.

const autoNextPref = 'player.auto_next';
const nextButtonPref = 'player.next_button';
const bufferSecondsPref = 'player.buffer_s';

/// Seconds held before a live stream plays. It arrives only as fast as it plays,
/// so without this there is nothing to ride out the smallest gap in delivery.
const liveCushionS = 2;

// A dropped connection picks up again underneath the picture.
const resumeOptions = 'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=2';
const zapDelayPref = 'player.zap_ms';
const offerSwitchPref = 'player.offer_switch';
const lowerQualityPref = 'player.lower_quality';
const checkFeedsPref = 'player.check_feeds';
const hideAfterPref = 'player.hide_after';
const detailsPref = 'player.details';
const deinterlacePref = 'player.deinterlace';
const picturePref = 'player.picture';
const zoomPref = 'player.zoom';
const audioLanguagePref = 'player.audio_lang';
const previewSoundPref = 'player.preview_sound';
const spdifFilmsPref = 'player.spdif_films';
const spdifLivePref = 'player.spdif_live';
const audioDelayPref = 'player.audio_delay_ms';
const boostPref = 'player.boost_db';
const rememberVolumePref = 'player.keep_volume';
const volumePref = 'player.volume';
const subtitleLanguagePref = 'player.sub_lang';
const subtitleAutoPref = 'player.sub_auto';
const subtitleSizePref = 'player.sub_size';
const subtitleColorPref = 'player.sub_color';

/// Before outline and box were settings of their own: outline, shaded or solid.
/// Still read while those two are unset. See subtitle_data.dart.
const subtitleBackPref = 'player.sub_back';
const smoothPref = 'player.smooth';
const subtitleOutlinePref = 'player.sub_outline';
const subtitleEdgePref = 'player.sub_edge';
const subtitleBoxPref = 'player.sub_box';
const subtitlePositionPref = 'player.sub_pos';

/// The subtitle font's name, from `SubtitleFont`.
const subtitleFontPref = 'player.sub_font';

/// '0': anime uses the chosen font too, rather than the Anime one.
const subtitleAnimeFontPref = 'player.sub_anime_font';
const decodePref = 'player.decode';
const simplePref = 'player.simple';
const threadsPref = 'player.threads';

/// Absent or anything but '0': live channels play through the clip relay, so
/// the last few minutes can be saved as a clip.
const clipBufferPref = 'player.clip_buffer';

/// Everything the Reset button on the Playback page puts back. A channel's
/// remembered tracks and the live rewind buffer are not on that page's list of defaults.
const playbackPrefs = [
  autoNextPref,
  nextButtonPref,
  bufferSecondsPref,
  zapDelayPref,
  offerSwitchPref,
  lowerQualityPref,
  checkFeedsPref,
  hideAfterPref,
  detailsPref,
  deinterlacePref,
  picturePref,
  zoomPref,
  audioLanguagePref,
  previewSoundPref,
  spdifFilmsPref,
  spdifLivePref,
  audioDelayPref,
  boostPref,
  rememberVolumePref,
  volumePref,
  subtitleLanguagePref,
  subtitleAutoPref,
  subtitleSizePref,
  subtitleColorPref,
  subtitleBackPref,
  subtitleOutlinePref,
  subtitleEdgePref,
  subtitleBoxPref,
  subtitlePositionPref,
  subtitleFontPref,
  subtitleAnimeFontPref,
  decodePref,
  simplePref,
  threadsPref,
  clipBufferPref,
];

const bufferSteps = [0, 2, 4, 6, 8, 10, 15, 20, 30, 45, 60];
const zapStepMs = 100;
const zapMostMs = 2000;

/// Seconds the controls stay up. Zero is never.
const hideSteps = [1.5, 2.3, 3.0, 4.6, 6.0, 8.0, 10.0, 15.0, 30.0, 0.0];

/// Quick to clear the picture, and longer on a TV, where a remote is slower to reach for.
/// Live clears fastest. Movies & Shows waits [watchHideDefaultS] until the setting is changed.
const hideDefaultS = 1.5;
const hideDefaultTvS = 4.6;
const watchHideDefaultS = 2.3;
const audioDelayStepMs = 50;
const audioDelayMostMs = 2000;
const boostSteps = [0, 3, 6, 9, 12];
const subtitleSizes = [24, 28, 32, 40, 48, 56, 64, 72];
const defaultSubtitleSize = 32;
const subtitlePositionLeast = 50;

/// Languages a stream can carry, with the codes tracks and channel names use.
class ContentLanguage {
  const ContentLanguage(this.code, this.name, this.tags, this.nameTags);
  final String code;
  final String name;

  /// How audio and subtitle tracks label it.
  final Set<String> tags;

  /// How a provider marks it at the start of a channel name.
  final Set<String> nameTags;
}

const contentLanguages = [
  ContentLanguage('en', 'English', {'en', 'eng', 'english'}, {'EN', 'ENG', 'UK', 'US', 'USA', 'CA', 'AU', 'IE'}),
  ContentLanguage('es', 'Spanish', {'es', 'spa', 'esp', 'spanish'}, {'ES', 'ESP', 'SPA', 'MX', 'AR', 'LATAM', 'LAT'}),
  ContentLanguage('fr', 'French', {'fr', 'fra', 'fre', 'french'}, {'FR', 'FRA', 'BE'}),
  ContentLanguage('de', 'German', {'de', 'deu', 'ger', 'german'}, {'DE', 'GER', 'AT', 'CH'}),
  ContentLanguage('it', 'Italian', {'it', 'ita', 'italian'}, {'IT', 'ITA'}),
  ContentLanguage('pt', 'Portuguese', {'pt', 'por', 'portuguese'}, {'PT', 'POR', 'BR'}),
  ContentLanguage('nl', 'Dutch', {'nl', 'nld', 'dut', 'dutch'}, {'NL', 'NLD'}),
  ContentLanguage('sv', 'Swedish', {'sv', 'swe', 'swedish'}, {'SE', 'SWE'}),
  ContentLanguage('no', 'Norwegian', {'no', 'nor', 'nob', 'nno', 'norwegian'}, {'NO', 'NOR'}),
  ContentLanguage('da', 'Danish', {'da', 'dan', 'danish'}, {'DK', 'DAN'}),
  ContentLanguage('fi', 'Finnish', {'fi', 'fin', 'finnish'}, {'FI', 'FIN'}),
  ContentLanguage('pl', 'Polish', {'pl', 'pol', 'polish'}, {'PL', 'POL'}),
  ContentLanguage('tr', 'Turkish', {'tr', 'tur', 'turkish'}, {'TR', 'TUR'}),
  ContentLanguage('ar', 'Arabic', {'ar', 'ara', 'arabic'}, {'AR', 'ARA', 'KSA', 'UAE'}),
  // Original languages of much that Movies & Shows plays, so a preview can be
  // in them. No channel-name tags, so Live's lists don't change.
  ContentLanguage('ja', 'Japanese', {'ja', 'jpn', 'japanese'}, {}),
  ContentLanguage('ko', 'Korean', {'ko', 'kor', 'korean'}, {}),
  ContentLanguage('zh', 'Chinese', {'zh', 'zho', 'chi', 'chinese', 'mandarin', 'cmn'}, {}),
  ContentLanguage('hi', 'Hindi', {'hi', 'hin', 'hindi'}, {}),
];

ContentLanguage? contentLanguage(String? code) => contentLanguages.where((l) => l.code == code).firstOrNull;

/// The language of this device, when it is one streams carry.
ContentLanguage? deviceLanguage([String? locale]) => contentLanguage((locale ?? Platform.localeName).split(RegExp(r'[_-]')).first.toLowerCase());

const languageAuto = 'auto';
const languageStream = 'stream';

/// The language to look for from a saved choice: a code, automatic, or none at all.
ContentLanguage? wantedLanguage(String? pref, {String? locale}) => switch (pref ?? languageAuto) {
  languageAuto => deviceLanguage(locale),
  languageStream => null,
  final code => contentLanguage(code),
};

/// The first track in [wanted], by the language it reports. Takes (id, language) pairs.
String? trackFor(Iterable<(String, String?)> tracks, ContentLanguage? wanted) {
  if (wanted == null) return null;
  for (final (id, lang) in tracks) {
    if (id != 'no' && id != 'auto' && lang != null && wanted.tags.contains(lang.toLowerCase())) return id;
  }
  return null;
}

/// How video is decoded. Safe mode copies frames through memory, which is
/// slower but steers clear of most driver trouble.
/// The subtitle background as our movies player's Style sheet offers it.
enum SubtitleBack {
  outline('Outline'),
  shaded('Shaded box'),
  solid('Solid box');

  const SubtitleBack(this.label);
  final String label;
  static SubtitleBack named(String? n) => values.where((d) => d.name == n).firstOrNull ?? outline;
}

enum DecodeMode {
  auto('Auto', null),
  safe('Safe mode', 'auto-copy'),
  software('Software', 'no'),

  /// Android only. The chip's decoder writes straight to the screen with nothing
  /// drawn through the GPU, so a weak box keeps up, but it has no fallback.
  direct('Direct to screen', 'mediacodec', output: 'mediacodec_embed');

  const DecodeMode(this.label, this.hwdec, {this.output});
  final String label;
  final String? hwdec;
  final String? output;
  static DecodeMode named(String? n) => values.where((d) => d.name == n).firstOrNull ?? auto;
}

const _dtsAndDolby = 'ac3,eac3,dts,dts-hd,truehd';

/// One reading of the Playback page, so a player needs only this.
class PlayerPrefs {
  const PlayerPrefs({
    this.autoNext = true,
    this.nextButton = true,
    this.bufferSeconds = 0,
    this.zapDelayMs = 0,
    this.offerSwitch = true,
    this.lowerQuality = true,
    this.checkFeeds = true,
    this.hideAfterS,
    this.details = false,
    this.deinterlace = false,
    this.picture = 'Fit',
    this.zoom = 1,
    this.spdifFilms = false,
    this.spdifLive = false,
    this.audioDelayMs = 0,
    this.boostDb = 0,
    this.threads = 0,
    this.clipBuffer = true,
  });
  final bool autoNext;
  final bool nextButton;
  final int bufferSeconds;
  final int zapDelayMs;
  final bool offerSwitch;
  final bool lowerQuality;
  final bool checkFeeds;

  /// Seconds, in tenths. Null keeps the device's usual time, and zero never hides.
  final double? hideAfterS;
  final bool details;
  final bool deinterlace;
  final String picture;
  final double zoom;
  final bool spdifFilms;
  final bool spdifLive;
  final int audioDelayMs;
  final int boostDb;
  final int threads;

  /// Live channels play through the clip relay. See [clipBufferPref].
  final bool clipBuffer;

  /// How long the controls stay up, or null for always.
  Duration? get hideAfter {
    final s = hideAfterS ?? (isTv ? hideDefaultTvS : hideDefaultS);
    return s == 0 ? null : Duration(milliseconds: (s * 1000).round());
  }

  /// For an addon's game: straight to the player, not through the clip relay. Its address seldom says it is a list
  /// (HLS), which the relay can't take, and the time that cost lost the source (the owner's PC, 2026-12-27).
  PlayerPrefs get noClips => PlayerPrefs(autoNext: autoNext, nextButton: nextButton, bufferSeconds: bufferSeconds, zapDelayMs: zapDelayMs, offerSwitch: offerSwitch, lowerQuality: lowerQuality, checkFeeds: checkFeeds, hideAfterS: hideAfterS, details: details, deinterlace: deinterlace, picture: picture, zoom: zoom, spdifFilms: spdifFilms, spdifLive: spdifLive, audioDelayMs: audioDelayMs, boostDb: boostDb, threads: threads, clipBuffer: false);

  /// libmpv properties for one stream. Boost uses the replay gain stage, which
  /// sits ahead of the volume slider and needs no audio filter in this build.
  Map<String, String> engineProps({required bool live}) => {
    'cache': bufferSeconds > 0 ? 'yes' : 'auto',
    'cache-secs': '${bufferSeconds > 0 ? bufferSeconds : 3600}',
    'demuxer-readahead-secs': '${bufferSeconds > 0 ? bufferSeconds : 1}',
    // A film or episode starts at once, whatever buffer is set for channels:
    // the owner asked for films to start as fast as they can (2026-11-09).
    // A TV box fetches and decodes slower, and a film started at once stuttered
    // until it caught up (the owner's Google TV, 2026-11-11), so on a TV it
    // waits for about 3 seconds of film first.
    'cache-pause-initial': live || isTv ? 'yes' : 'no',
    'cache-pause-wait': '${!live ? (isTv ? 3 : 1) : (bufferSeconds > 0 ? bufferSeconds : liveCushionS)}',
    // A film or an episode is read for its tracks for half a second, not two: a 4K file's two seconds were tens of
    // MB before its first picture (the owner, 2026-12-22, asked for films to start faster, the player's opening
    // included). Channels keep the two seconds their tracks need.
    'demuxer-lavf-analyzeduration': live ? '2' : '0.5',
    'stream-lavf-o': resumeOptions,
    'deinterlace': deinterlace ? 'yes' : 'no',
    'audio-spdif': (live ? spdifLive : spdifFilms) ? _dtsAndDolby : '',
    'audio-delay': '${audioDelayMs / 1000}',
    'replaygain': boostDb > 0 ? 'track' : 'no',
    'replaygain-fallback': '$boostDb',
    'vd-lavc-threads': '$threads',
  };
}

/// What happens at this moment near the end of an episode.
enum NextStep { nothing, showCard, playNext }

NextStep nextStep({required PlayerPrefs prefs, required int leftS, required bool ended, required int leadS, required bool cancelled}) {
  if (cancelled) return NextStep.nothing;
  if (ended || leftS <= 0) return prefs.autoNext ? NextStep.playNext : NextStep.nothing;
  return prefs.nextButton && leftS <= leadS ? NextStep.showCard : NextStep.nothing;
}

/// How long to wait before a channel change opens, or null to open at once.
/// A remote always waits a little, so held presses land on one channel.
Duration? zapWait(PlayerPrefs prefs, {required bool tv, int settleMs = 280}) {
  final ms = prefs.zapDelayMs + (tv ? settleMs : 0);
  return ms == 0 ? null : Duration(milliseconds: ms);
}

/// Counts stalls, to tell a stream that keeps freezing from a single hiccup. The
/// engine's own retries reset once playback holds, so they never see this.
class FreezeWatch {
  FreezeWatch({this.limit = 2, this.window = const Duration(minutes: 5)});
  final int limit;
  final Duration window;
  final _at = <DateTime>[];

  /// Records a stall. True once this many have landed inside the window.
  bool note(DateTime now) {
    _at
      ..removeWhere((t) => now.difference(t) > window)
      ..add(now);
    return _at.length >= limit;
  }

  void reset() => _at.clear();
}

/// The next step down from [pinned], or from the top when nothing is pinned.
/// Null when there is nothing lower to go to.
int? lowerHeight(List<HlsVariant> variants, int? pinned) {
  final heights = {
    for (final v in variants)
      if (v.height > 0) v.height,
  }.toList()..sort((a, b) => b.compareTo(a));
  if (heights.length < 2) return null;
  if (pinned == null) return heights[1];
  final i = heights.indexOf(pinned);
  return i < 0 || i + 1 >= heights.length ? null : heights[i + 1];
}

/// What to turn on from a stream's tracks, given (id, language) pairs. A track
/// saved for the channel has already been applied when these are asked.
String? audioTrackToPick(Iterable<(String, String?)> tracks, String? pref) => trackFor(tracks, wantedLanguage(pref));

String? subtitleToPick(Iterable<(String, String?)> tracks, String? pref, {required bool auto}) {
  if (!auto) return null;
  return trackFor(tracks, wantedLanguage(pref)) ?? tracks.where((t) => t.$1 != 'no' && t.$1 != 'auto').firstOrNull?.$1;
}

extension PlayerPrefData on Store {
  bool _on(String name) => pref(name) != '0';
  bool _set(String name) => pref(name) == '1';
  int _int(String name, [int fallback = 0]) => int.tryParse(pref(name) ?? '') ?? fallback;

  PlayerPrefs get playerPrefs => PlayerPrefs(
    autoNext: _on(autoNextPref),
    nextButton: _on(nextButtonPref),
    bufferSeconds: _int(bufferSecondsPref),
    zapDelayMs: _int(zapDelayPref),
    offerSwitch: _on(offerSwitchPref),
    lowerQuality: _on(lowerQualityPref),
    checkFeeds: _on(checkFeedsPref),
    hideAfterS: double.tryParse(pref(hideAfterPref) ?? ''),
    details: _set(detailsPref),
    deinterlace: _set(deinterlacePref),
    picture: pref(picturePref) ?? 'Fit',
    zoom: double.tryParse(pref(zoomPref) ?? '') ?? 1,
    spdifFilms: _set(spdifFilmsPref),
    spdifLive: _set(spdifLivePref),
    audioDelayMs: _int(audioDelayPref),
    boostDb: _int(boostPref),
    threads: _int(threadsPref),
    clipBuffer: _on(clipBufferPref),
  );

  /// A feed of [home] that has not been tried yet, to offer in place of a
  /// freezing stream. With a stream to spare, up to three are asked whether they
  /// answer first. On a one-stream account that would take the only slot.
  Future<Row0?> feedToOffer(String home, Set<String> tried, {required bool check}) async {
    final me = item(home);
    final left = feeds(home).where((f) => !tried.contains(f['id'])).toList();
    if (left.isEmpty || me == null) return null;
    if (!check || (multiLimit(me['source_id'] as int) ?? 1) < 2) return left.first;
    for (final f in left.take(3)) {
      final pl = await playQuietly(f['id'] as String);
      if (pl != null && await streamStatus(pl.url) == 200) return f;
    }
    return null;
  }

  bool get previewSound => _set(previewSoundPref);

  /// On unless turned off, so a film or episode opens at the level left last.
  bool get keepVolume => pref(rememberVolumePref) != '0';

  /// Where a player starts: the volume left last time when that is kept, else full.
  double get openingVolume => (keepVolume ? double.tryParse(pref(volumePref) ?? '') : null) ?? 100;
  // Until chosen, an Android box draws through Direct to screen: Auto decodes
  // and then copies each frame back, which a TV box could not keep up with
  // (the owner's Google TV, 2026-11-11: channels fell 1 to 6 s behind their
  // sound, and Direct to screen played them right).
  DecodeMode get decodeMode {
    final saved = pref(decodePref);
    if (saved == null && Platform.isAndroid) return DecodeMode.direct;
    return DecodeMode.named(saved);
  }
  bool get simpleRendering => _set(simplePref);

  void resetPlayback() {
    for (final name in playbackPrefs) {
      later.dropPref(name);
      db.execute('DELETE FROM pref WHERE name = ?', [name]);
    }
    changed();
  }
}

/// The agent the engine should send, so a test can see the setting reach it.
String get engineAgent => agentOr('libmpv');
