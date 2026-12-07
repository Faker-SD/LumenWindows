import 'data/player_prefs.dart' show defaultSubtitleSize;
import 'data/subtitle_data.dart';
import 'popout_wire.dart';

// What the pop-out window is told to play, in one message. The window has no
// database, so everything the Playback page and the full player decided comes
// with it: decoding, mpv's options, the buffer, the tracks, how subtitles look,
// the volume and the speed. Tracks go by language and name, because a track's
// number can differ between two opens of the same file.

/// An audio or subtitle track, by what it says it is.
class PopTrack {
  const PopTrack({this.lang, this.label});
  final String? lang;
  final String? label;

  Map<String, Object?> toJson() => {'lang': ?lang, 'label': ?label};
  static PopTrack? fromJson(Object? j) => j is Map ? PopTrack(lang: j['lang'] as String?, label: j['label'] as String?) : null;
}

/// An addon's subtitle file. Its link is only ever in an open message.
class PopAddonSub {
  const PopAddonSub({required this.key, required this.url, this.lang});
  final String key;
  final String url;
  final String? lang;
}

class PopOpen {
  const PopOpen({
    required this.url,
    this.headers = const {},
    required this.title,
    this.line,
    this.from = Duration.zero,
    this.art,
    this.audio,
    this.subtitle,
    this.subtitlesOff = false,
    this.addonSub,
    this.subStyle = const SubtitleStyle(),
    this.volume = 100,
    this.unmuted = 100,
    this.speed = 1,
    this.shape = 'fit',
    this.subDelay = Duration.zero,
    this.audioDelay = Duration.zero,
    this.night = false,
    this.props = const {},
    this.hwdec,
    this.output,
    this.simple = false,
    this.buffer = 'standard',
    this.place,
    this.main,
    this.tint,
    this.game = false,
  });

  /// A game from Multi, in its own window to take to another screen (the owner, 2026-12-07): a normal window, not
  /// over every app, and two clicks fill the screen it is on rather than going back to the full player.
  final bool game;

  /// The link to play. Holds the person's key.
  final String url;
  final Map<String, String> headers;

  /// The title, and the episode under it, such as "S1 · E3".
  final String title;
  final String? line;
  final Duration from;

  /// A picture of the title, shown until the stream starts.
  final String? art;
  final PopTrack? audio;

  /// One of the stream's own subtitle tracks, or [subtitlesOff], or [addonSub].
  final PopTrack? subtitle;
  final bool subtitlesOff;
  final PopAddonSub? addonSub;
  final SubtitleStyle subStyle;

  /// 0 to 100. At 0, [unmuted] is what the speaker key goes back to.
  final double volume;
  final double unmuted;
  final double speed;

  /// Fit, fill or crop, by the full player's names.
  final String shape;
  final Duration subDelay;
  final Duration audioDelay;
  final bool night;

  /// mpv's options from the Playback page, as the full player sets them.
  final Map<String, String> props;
  final String? hwdec;
  final String? output;
  final bool simple;

  /// The name of the Playback page's buffer size.
  final String buffer;

  /// Where the window was last: x, y, width and height, in logical pixels.
  final List<double>? place;

  /// The main Vesper's own window, by its Windows handle, which keeps the keyboard.
  final int? main;

  /// The color that marks progress, as the main window shows it, as ARGB.
  final int? tint;

  PopMsg toMsg() => PopMsg(PopTo.open, {
    'url': url,
    'headers': headers,
    'title': title,
    'line': ?line,
    'from': from.inMilliseconds,
    'art': ?art,
    'audio': ?audio?.toJson(),
    'sub': ?subtitle?.toJson(),
    'subOff': subtitlesOff,
    if (addonSub != null) ...{'subKey': addonSub!.key, 'subUrl': addonSub!.url, 'subLang': addonSub!.lang},
    'style': {'color': subStyle.color, 'outline': subStyle.outline, 'edge': subStyle.edge.name, 'box': subStyle.box, 'size': subStyle.size, 'position': subStyle.position, 'font': subStyle.font.name, 'animeFont': subStyle.animeFont},
    'vol': volume,
    'unmuted': unmuted,
    'speed': speed,
    'shape': shape,
    'subDelay': subDelay.inMilliseconds,
    'audioDelay': audioDelay.inMilliseconds,
    'night': night,
    'props': props,
    'hwdec': ?hwdec,
    'vo': ?output,
    'simple': simple,
    'buffer': buffer,
    'place': ?place,
    'main': ?main,
    'tint': ?tint,
    'game': game,
  });

  /// Null for a message that is not a usable open.
  static PopOpen? fromMsg(PopMsg m) {
    final d = m.data;
    final url = m.text('url');
    if (m.type != PopTo.open || url == null) return null;
    Map<String, String> strings(Object? o) => o is Map ? {for (final e in o.entries) '${e.key}': '${e.value}'} : const {};
    final st = d['style'] is Map ? d['style']! as Map : const {};
    final subKey = m.text('subKey');
    final subUrl = m.text('subUrl');
    final place = d['place'];
    return PopOpen(
      url: url,
      headers: strings(d['headers']),
      title: m.text('title') ?? '',
      line: m.text('line'),
      from: Duration(milliseconds: m.integer('from') ?? 0),
      art: m.text('art'),
      audio: PopTrack.fromJson(d['audio']),
      subtitle: PopTrack.fromJson(d['sub']),
      subtitlesOff: m.flag('subOff'),
      addonSub: subKey != null && subUrl != null ? PopAddonSub(key: subKey, url: subUrl, lang: m.text('subLang')) : null,
      subStyle: SubtitleStyle(
        color: st['color'] as String? ?? 'White',
        outline: st['outline'] as String? ?? 'Black',
        edge: SubtitleEdge.named(st['edge'] as String?) ?? SubtitleEdge.medium,
        box: (st['box'] as num?)?.toInt() ?? 0,
        size: (st['size'] as num?)?.toInt() ?? defaultSubtitleSize,
        position: (st['position'] as num?)?.toInt() ?? subtitlePositionMost,
        font: SubtitleFont.named(st['font'] as String?) ?? defaultSubtitleFont,
        animeFont: st['animeFont'] != false,
      ),
      volume: m.number('vol') ?? 100,
      unmuted: m.number('unmuted') ?? 100,
      speed: m.number('speed') ?? 1,
      shape: m.text('shape') ?? 'fit',
      subDelay: Duration(milliseconds: m.integer('subDelay') ?? 0),
      audioDelay: Duration(milliseconds: m.integer('audioDelay') ?? 0),
      night: m.flag('night'),
      props: strings(d['props']),
      hwdec: m.text('hwdec'),
      output: m.text('vo'),
      simple: m.flag('simple'),
      buffer: m.text('buffer') ?? 'standard',
      place: place is List && place.length == 4 ? [for (final v in place) (v as num).toDouble()] : null,
      main: m.integer('main'),
      tint: m.integer('tint'),
      game: m.flag('game'),
    );
  }
}
