import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'lights_hub.dart';
import 'lights_hue.dart';
import 'lights_monkey.dart';
import 'lights_wifi.dart';

/// The room's lights go down when a film opens, up a little when it's paused, and back as they were when it's left (the
/// owner, 2026-12-27: "it came out perfect" on the TV, then "put it on the phone and the PC"). Kept in this device's own
/// keystore, all of it, never synced. A light that was off stays off, and none is ever put brighter than it was.
/// The same file on the phone and the PC; the TV's is Lights.java.
class Lights extends ChangeNotifier {
  Lights([this._vault = const FlutterSecureStorage()]);
  static final Lights i = Lights();

  /// Left as they are; while paused, as they were before the film.
  static const leave = -1, asWere = 101;

  final FlutterSecureStorage _vault;
  Map<String, dynamic> _k = {};
  Future<void>? _loaded;

  /// Read from the keystore, once.
  Future<void> load() => _loaded ??= () async {
    try {
      final t = await _vault.read(key: 'lights');
      if (t != null && jsonDecode(t) is Map<String, dynamic>) _k = jsonDecode(t) as Map<String, dynamic>;
    } on Object {
      // none kept, or not readable: as new
    }
    notifyListeners();
  }();

  Future<void> _keep() async {
    notifyListeners();
    await _vault.write(key: 'lights', value: jsonEncode(_k));
  }

  int get start => _k['start'] as int? ?? 0;
  int get pause => _k['pause'] as int? ?? 20;
  bool get back => _k['back'] as bool? ?? true;
  bool get on => _k['on'] as bool? ?? true;
  bool get games => _k['games'] as bool? ?? false;
  int get from => _k['from'] as int? ?? -1;
  int get until => _k['until'] as int? ?? 6;
  Future<void> put(String key, Object value) async {
    // never over what's kept, before it's read
    await load();
    _k[key] = value;
    return _keep();
  }

  bool get paired => _k['pass'] is Map;
  List<Light> get all => [
    for (final k in const ['lights', 'hue_lights', 'govee'])
      for (final l in (_k[k] as List? ?? const []))
        if (l is List && l.length >= 3) Light('${l[0]}', '${l[1]}', l[2] == true),
  ];
  Set<String> get _use => {for (final x in (_k['use'] as List? ?? const [])) '$x'};
  bool uses(Light l) => _use.contains(l.id);
  Future<void> use(Light l, bool on) => put('use', (on ? (_use..add(l.id)) : (_use..remove(l.id))).toList());
  List<Light> get _chosen => all.where(uses).toList();

  // ---- the film ----
  Object? _owner;
  _State _want = _State.idle;
  int _turn = 0;
  late final _makes = <_Make>[_LutronMake(this), _HueMake(this), for (final w in WifiLights.all) _WifiMake(this, w), _AlexaMake(this)];

  /// A film opening, or going on after a pause.
  Future<void> playing(Object player, {required bool film}) async {
    await load();
    if (!on || _chosen.isEmpty && !alexa || !film && !games) return;
    if (!await atHome()) return;
    // it closed while this was looked up
    if (_gone[player] == true) return;
    // the hours count for a film starting, not for one already on
    if (_want == _State.idle && _owner == null && !inHours(DateTime.now().hour, from, until)) return;
    _owner = player;
    _to(_State.playing);
  }

  void paused(Object player) {
    if (identical(_owner, player)) _to(_State.paused);
  }

  /// Its player closed. A moment's wait: the next episode's may be opening.
  void over(Object player) {
    _gone[player] = true;
    if (!identical(_owner, player)) return;
    _owner = null;
    _to(_State.idle, after: const Duration(milliseconds: 1500));
  }

  final _gone = Expando<bool>();

  /// Let go for now, the player still there: it may take them again.
  void letGo(Object player) {
    if (!identical(_owner, player)) return;
    _owner = null;
    _to(_State.idle);
  }

  /// The app is closing over a film: the lights back now, nothing left to do it later.
  Future<void> closing() async {
    if (_want == _State.idle && _makes.every((m) => m.at == _State.idle)) return;
    _owner = null;
    _want = _State.idle;
    _turn++;
    await Future.wait([for (final m in _makes) m._inTurn(() => m._apply(_State.idle)).then((_) {}, onError: (_) {})]).timeout(const Duration(seconds: 4), onTimeout: () => const []);
  }

  // ---- at home ----

  /// Only on the Wi-Fi it was set up on: a film on the train must not put the lights out over whoever is at home.
  bool get homeOnly => _k['home_only'] as bool? ?? true;
  List<String> get _home => [for (final n in (_k['home'] as List? ?? const [])) '$n'];

  Future<bool> atHome() async {
    if (!homeOnly) return true;
    final now = (await networks()).keys;
    if (now.isEmpty) return false;
    if (_home.isEmpty) await hereToo();
    return now.any(_home.contains);
  }

  /// This Wi-Fi is home as well.
  Future<void> hereToo() async {
    final now = (await networks()).keys;
    if (now.isEmpty) return;
    _k['home'] = {..._home, ...now}.toList();
    await _keep();
  }

  void _to(_State s, {Duration after = Duration.zero}) {
    if (_want == s) return;
    _want = s;
    final mine = ++_turn;
    for (final m in _makes) {
      m.later(s, after, () => mine == _turn);
    }
  }

  @visibleForTesting
  static bool inHours(int now, int from, int until) {
    if (from < 0 || from == until) return true;
    return from < until ? now >= from && now < until : now >= from || now < until;
  }

  /// What a light that was at [was] goes to; -1 to leave it.
  int _level(_State s, int was, bool dims) {
    if (s == _State.idle) return was;
    final v = s == _State.playing ? start : pause;
    if (v == leave) return -1;
    if (v >= asWere) return was;
    // a switch: off for the film; on in a pause that asks for any light
    if (!dims) return s == _State.playing ? (v < 100 ? 0 : was) : (v > 0 ? was : 0);
    return was < v ? was : v;
  }

  /// Those picked (or [only] one) changed for a moment, then back. False when one make didn't answer.
  Future<bool> tryIt([Light? only]) async {
    final of = only == null ? _chosen : [only];
    final ok = await Future.wait([for (final m in _makes) m.show(of.where(m.mine).toList(), Duration(milliseconds: only == null ? 3000 : 600))]);
    return !ok.contains(false);
  }

  // ---- finding them ----

  /// Pairs with the hub on this network. [ready]: it was found, its button is waited for. Null when it went well, else what
  /// went wrong, in plain words.
  Future<String?> pair(void Function(void Function() stop) ready) async {
    await load();
    final hubs = await findHubs();
    if (hubs.isEmpty) return 'No Lutron box found. Check it has power and is on the same network as this device. If you were just asked about your local network, allow it and try again.';
    var end = 'The box was found but would not connect. Unplug it a moment, plug it in and try again.';
    for (final h in hubs) {
      var asked = false;
      try {
        final p = await LutronHub.pair(h, ready: (stop) {
          asked = true;
          ready(stop);
        });
        _k['pass'] = {'key': p.key, 'cert': p.cert, 'ca': p.ca, 'hub': p.hub};
        _k['host'] = h;
        await read();
        await hereToo();
        return null;
      } on TimeoutException {
        if (asked) end = 'The button was not pressed in time. Try again.';
      } on Object {
        // the next one, if there is another
      }
    }
    return end;
  }

  /// The hubs' lights read again.
  Future<void> read() async {
    if (hue) await _readHue();
    if (!paired) return;
    final c = await _hub();
    try {
      _k['lights'] = [
        for (final l in await c.lights()) [l.id, l.name, l.dims],
      ];
    } finally {
      c.close();
    }
    await _keep();
  }

  Future<LutronHub> _hub() async {
    final m = _k['pass'];
    if (m is! Map) throw StateError('not paired');
    final p = HubPass('${m['key']}', '${m['cert']}', '${m['ca']}', '${m['hub']}');
    try {
      return await LutronHub.connect('${_k['host']}', p);
    } on Object {
      // the router gave it another number: found again, and only the one it paired with is taken
      for (final h in await findHubs()) {
        if (h == _k['host']) continue;
        try {
          final c = await LutronHub.connect(h, p);
          _k['host'] = h;
          await _keep();
          return c;
        } on Object {
          continue;
        }
      }
      rethrow;
    }
  }

  Future<void> forget() {
    for (final k in const ['pass', 'host', 'lights']) {
      _k.remove(k);
    }
    return _keep();
  }

  // ---- Alexa ----

  /// The button for each moment, started, paused and over: where its id is kept.
  static const moments = ['va_start', 'va_pause', 'va_end'];
  bool get alexa => '${_k['va'] ?? ''}'.isNotEmpty;
  List<(String, String)> get buttons => [
    for (final b in (_k['va_all'] as List? ?? const []))
      if (b is List && b.length >= 2) ('${b[0]}', '${b[1]}'),
  ];
  String button(int moment) => '${_k[moments[moment]] ?? ''}';

  /// Voice Monkey's token, tried, then kept; the buttons with it, each at the moment its name says. Null when it went well,
  /// else what went wrong, in plain words.
  Future<String?> connectAlexa(String token) async {
    await load();
    try {
      final b = await Monkey.buttons(token);
      _k['va'] = token;
      await _keepButtons(b);
      await hereToo();
      return null;
    } on MonkeyRefused {
      return 'Voice Monkey did not take that token. Copy it again.';
    } on Object {
      return 'Voice Monkey did not answer. Try again in a moment.';
    }
  }

  /// What Lumen on the TV needs of it, sent there over the home's own network by the phone (tv_send.dart).
  Map<String, String> get alexaForTv => {'token': '${_k['va'] ?? ''}', 'start': button(0), 'pause': button(1), 'end': button(2)};

  Future<void> readAlexa() async => _keepButtons(await Monkey.buttons('${_k['va']}'));

  Future<void> _keepButtons(List<(String, String)> b) {
    _k['va_all'] = [
      for (final x in b) [x.$1, x.$2],
    ];
    for (var i = 0; i < 3; i++) {
      if (!b.any((x) => x.$1 == button(i))) _k[moments[i]] = Monkey.named(b, i);
    }
    return _keep();
  }

  Future<void> _press(int moment) async {
    final id = button(moment);
    if (alexa && id.isNotEmpty) await Monkey.press('${_k['va']}', id);
  }

  /// The start's routine, and the end's some seconds after.
  Future<void> tryAlexa() async {
    await _press(0);
    await Future<void>.delayed(const Duration(seconds: 7));
    await _press(2);
  }

  Future<void> forgetAlexa() {
    for (final k in ['va', 'va_all', ...moments]) {
      _k.remove(k);
    }
    return _keep();
  }

  Map<String, String> get _at => {for (final e in (_k['govee_at'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'};

  /// Govee, WiZ and LIFX lights looked for, all at once, and kept beside those known: how many answered.
  Future<int> findWifi() async {
    await load();
    final near = await neighbours();
    final got = await Future.wait([for (final w in WifiLights.all) w.find(near).then((m) => m, onError: (_) => <String, (String, String)>{})]);
    final at = _at;
    final known = [for (final l in all) if (l.wifi) l];
    var n = 0;
    for (var k = 0; k < got.length; k++) {
      for (final e in got[k].entries) {
        n++;
        final id = '${WifiLights.all[k].letter}:${e.key}';
        at[id] = e.value.$2;
        if (known.any((l) => l.id == id)) continue;
        var name = e.value.$1;
        for (var i = 2; known.any((l) => l.name == name); i++) {
          name = '${e.value.$1} ($i)';
        }
        known.add(Light(id, name, true));
      }
    }
    // kept where the Govee ones were, the first of them
    _k['govee'] = [
      for (final l in known) [l.id, l.name, true],
    ];
    _k['govee_at'] = at;
    if (n > 0) await hereToo();
    await _keep();
    return n;
  }

  /// One make's looked for again: true when one had moved.
  Future<bool> _moved(WifiLights w) async {
    final got = await w.find(await neighbours(), wait: const Duration(milliseconds: 1500)), at = _at;
    var moved = false;
    for (final e in got.entries) {
      final id = '${w.letter}:${e.key}';
      if (at[id] != e.value.$2) moved = true;
      at[id] = e.value.$2;
    }
    if (moved) {
      _k['govee_at'] = {..._at, for (final e in at.entries) if (e.key.startsWith('${w.letter}:')) e.key: e.value};
      await _keep();
    }
    return moved;
  }

  // ---- Philips Hue ----

  bool get hue => _k['hue'] is Map;

  /// As [pair], with a Hue bridge.
  Future<String?> pairHue(void Function(void Function() stop) ready) async {
    await load();
    final at = await Hue.find(await neighbours());
    if (at.isEmpty) return 'No Hue bridge found. Check it has power and is on the same network as this device. If you were just asked about your local network, allow it and try again.';
    var end = 'The bridge was found but would not connect. Unplug it a moment, plug it in and try again.';
    for (final h in at) {
      try {
        final b = await Hue.pair(h, ready: ready);
        _k['hue'] = {'at': b.at, 'user': b.user, 'pin': b.pin};
        await _readHue();
        await hereToo();
        return null;
      } on TimeoutException {
        end = 'The button was not pressed in time. Try again.';
      } on Object {
        // the next one, if there is another
      }
    }
    return end;
  }

  Hue get _bridge {
    final m = _k['hue'];
    return m is Map ? Hue('${m['at']}', '${m['user']}', '${m['pin']}') : throw StateError('not paired');
  }

  Future<void> _readHue() async {
    _k['hue_lights'] = [
      for (final l in await _bridge.lights()) [l.id, l.name, l.dims],
    ];
    await _keep();
  }

  Future<void> forgetHue() {
    _k
      ..remove('hue')
      ..remove('hue_lights');
    return _keep();
  }
}

/// What the pages say, the same on both.
const lightsStart = {0: 'Off', 5: '5%', 10: '10%', 20: '20%', Lights.leave: 'Don\'t change them'};
const lightsPause = {Lights.leave: 'Don\'t change them', 10: '10%', 20: '20%', 40: '40%', Lights.asWere: 'As they were'};
String lightsHour(int h) => h < 0 ? 'Any time' : '${h % 12 == 0 ? 12 : h % 12}:00 ${h < 12 ? 'AM' : 'PM'}';

enum _State { idle, playing, paused }

/// One make's lights, its own things in turn: one that's slow or gone doesn't hold the other back.
abstract class _Make {
  _Make(this.o);
  final Lights o;
  _State at = _State.idle;
  Map<Light, int>? _before, _were;
  DateTime _wereAt = DateTime(0);
  Future<void> _last = Future.value();

  bool mine(Light l);
  Future<Map<Light, int>> levels(List<Light> of);
  Future<void> set(Map<Light, int> to, Map<Light, int> was, int seconds);

  Future<T> _inTurn<T>(Future<T> Function() f) {
    final r = _last.then((_) => f());
    _last = r.then((_) {}, onError: (_) {});
    return r;
  }

  void later(_State s, Duration after, bool Function() still, [int tries = 2]) {
    Timer(after, () => unawaited(_inTurn(() async {
      if (!still()) return;
      try {
        await _apply(s);
      } on Object {
        // no word over a film: Settings → Lights says it when tried there; and the room isn't left dark for one missed answer
        if (tries > 0) later(s, const Duration(seconds: 2), still, tries - 1);
      }
    })));
  }

  Future<void> _apply(_State s) async {
    if (s == at) return;
    if (s == _State.idle && (_before == null || !o.back)) {
      _before = null;
      at = s;
      return;
    }
    if (_before == null) {
      // the last film left a moment ago, the lights still on their way up: how they were before that one
      if (_were != null && DateTime.now().difference(_wereAt).inSeconds < 8) {
        _before = _were;
      } else {
        final of = o._chosen.where(mine).toList();
        _before = of.isEmpty ? {} : ((await levels(of))..removeWhere((_, v) => v <= 0));
      }
    }
    final to = <Light, int>{}, was = <Light, int>{};
    for (final e in _before!.entries) {
      final v = o._level(s, e.value, e.key.dims), w = o._level(at, e.value, e.key.dims);
      if (v < 0) continue;
      to[e.key] = v;
      was[e.key] = w < 0 ? e.value : w;
    }
    if (to.isNotEmpty) await set(to, was, s == _State.playing ? 2 : 1);
    at = s;
    if (s == _State.idle) {
      _were = _before;
      _wereAt = DateTime.now();
      _before = null;
    }
  }

  Future<bool> show(List<Light> of, Duration hold) => of.isEmpty
      ? Future.value(true)
      : _inTurn(() async {
          try {
            final now = await levels(of);
            if (now.isEmpty) return false;
            // one that's off is lit, so there's something to see
            final to = {
              for (final e in now.entries) e.key: e.value == 0 ? (e.key.dims ? 40 : 100) : o._level(_State.playing, e.value, e.key.dims).clamp(0, 100),
            };
            await set(to, now, 1);
            await Future<void>.delayed(hold);
            await set(now, to, 1);
            return true;
          } on Object {
            return false;
          }
        });
}

class _LutronMake extends _Make {
  _LutronMake(super.o);

  /// The line to the hub, kept open while a film's on, so a pause or the end shows at once.
  LutronHub? _line;
  Timer? _tend;

  @override
  bool mine(Light l) => !l.id.contains(':');

  @override
  Future<Map<Light, int>> levels(List<Light> of) => _on((h) => h.levels(of));

  @override
  Future<void> set(Map<Light, int> to, Map<Light, int> was, int seconds) => _on((h) => h.set(to, seconds));

  Future<T> _on<T>(Future<T> Function(LutronHub h) f) async {
    final kept = _line != null;
    try {
      final r = await f(_line ??= await o._hub());
      _tend?.cancel();
      _tend = Timer(const Duration(seconds: 45), () => unawaited(_inTurn(_look)));
      return r;
    } on Object {
      _hangUp();
      // a line kept open that had died: once more on a new one, at once
      if (!kept) rethrow;
      return _on(f);
    }
  }

  /// A word every 45 seconds with a film on, hung up a little after.
  Future<void> _look() async {
    if (_line == null) return;
    if (at == _State.idle) return _hangUp();
    try {
      await _on((h) => h.ping());
    } on Object {
      // a new one when there's something to do
    }
  }

  void _hangUp() {
    _tend?.cancel();
    _line?.close();
    _line = null;
  }
}

/// Alexa's routines: no levels to read or set, only the button for each moment.
class _AlexaMake extends _Make {
  _AlexaMake(super.o);

  @override
  bool mine(Light l) => false;

  @override
  Future<Map<Light, int>> levels(List<Light> of) async => {};

  @override
  Future<void> set(Map<Light, int> to, Map<Light, int> was, int seconds) async {}

  @override
  Future<void> _apply(_State s) async {
    if (s == at) return;
    // no button for a pause (two are enough): nothing said then, nor again as it goes on
    if (s == _State.paused && o.button(1).isEmpty) return;
    await o._press(s == _State.playing ? 0 : (s == _State.paused ? 1 : 2));
    at = s;
  }
}

class _HueMake extends _Make {
  _HueMake(super.o);

  @override
  bool mine(Light l) => l.id.startsWith('h:');

  @override
  Future<Map<Light, int>> levels(List<Light> of) async {
    try {
      return await o._bridge.levels(of);
    } on Object {
      // the router gave it another number: found again, and only the one paired with is spoken to
      final b = o._bridge;
      for (final h in await Hue.find(await neighbours())) {
        if (h == b.at) continue;
        try {
          final now = await Hue(h, b.user, b.pin).levels(of);
          await o.put('hue', {'at': h, 'user': b.user, 'pin': b.pin});
          return now;
        } on Object {
          continue;
        }
      }
      rethrow;
    }
  }

  @override
  Future<void> set(Map<Light, int> to, Map<Light, int> was, int seconds) => o._bridge.set(to, seconds);
}

/// A make with its lights on the Wi-Fi by themselves.
class _WifiMake extends _Make {
  _WifiMake(super.o, this.w);
  final WifiLights w;
  DateTime _lookedAt = DateTime(0);

  @override
  bool mine(Light l) => l.id.startsWith('${w.letter}:');

  @override
  Future<Map<Light, int>> levels(List<Light> of) async {
    var at = o._at;
    Iterable<String> hosts() => [for (final l in of) at[l.id]].whereType<String>();
    var got = await w.levels(hosts());
    if (got.isEmpty) {
      // the router may have given them other numbers: looked for again
      if (await o._moved(w)) {
        at = o._at;
        got = await w.levels(hosts());
      }
    } else if (got.length < of.length && DateTime.now().difference(_lookedAt).inMinutes >= 10) {
      // one didn't answer (unplugged, or given another number): looked for after, the others not held up by it
      _lookedAt = DateTime.now();
      Timer(const Duration(seconds: 5), () => unawaited(_inTurn(() => o._moved(w).then((_) {}, onError: (_) {}))));
    }
    final now = <Light, int>{};
    for (final l in of) {
      final v = got[at[l.id]];
      if (v != null) now[l] = v;
    }
    return now;
  }

  @override
  Future<void> set(Map<Light, int> to, Map<Light, int> was, int seconds) {
    final at = o._at;
    Map<String, int> by(Map<Light, int> m) => {
      for (final e in m.entries)
        if (at.containsKey(e.key.id)) at[e.key.id]!: e.value,
    };
    return w.set(by(to), by(was), seconds);
  }
}
