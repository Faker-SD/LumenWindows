import 'package:flutter/foundation.dart';

import '../log.dart';
import '../net/live_proxy.dart';
import '../store.dart';

// Kept on this device only: none of these names start with a setting that
// travels to other devices (vesper_sync.dart), and the password is in the keystore.
const liveProxyOnPref = 'proxy.live.on';
const _kindPref = 'proxy.live.kind';
const _hostPref = 'proxy.live.host';
const _portPref = 'proxy.live.port';
const _userPref = 'proxy.live.user';
const _secret = 'proxy-live';

LiveBridge? _bridge;

/// What the proxy is doing now, in plain words, for Settings.
final liveProxyState = ValueNotifier<String>('Off');

extension LiveProxyData on Store {
  bool get liveProxyOn => pref(liveProxyOnPref) == '1';

  /// The saved proxy, without its password.
  ProxySettings get liveProxySaved => ProxySettings(
    kind: ProxyKind.values.where((k) => k.name == pref(_kindPref)).firstOrNull ?? ProxyKind.socks5,
    host: pref(_hostPref) ?? '',
    port: int.tryParse(pref(_portPref) ?? '') ?? 1080,
    user: pref(_userPref) ?? '',
  );

  Future<ProxySettings> _withPassword() async {
    final s = liveProxySaved;
    return ProxySettings(kind: s.kind, host: s.host, port: s.port, user: s.user, password: (await readSecret(_secret)) ?? '');
  }

  /// Saves the proxy. A null [password] keeps the saved one.
  Future<void> saveLiveProxy(ProxySettings s, {String? password}) async {
    setPref(_kindPref, s.kind.name);
    setPref(_hostPref, s.host.trim());
    setPref(_portPref, '${s.port}');
    setPref(_userPref, s.user.trim());
    if (password != null) await writeSecret(_secret, password.isEmpty ? null : password);
    if (password != null && password.isNotEmpty) vlog.hide([password]);
    if (liveProxyOn) await applyLiveProxy();
  }

  /// Tries the saved proxy, or [s] with [password] when given.
  Future<String> testLiveProxy({ProxySettings? s, String? password}) async {
    final saved = await _withPassword();
    final use = s == null ? saved : ProxySettings(kind: s.kind, host: s.host, port: s.port, user: s.user, password: password ?? saved.password);
    // Each Live TV source is tried too, at the address Vesper signs in to.
    final providers = <(String, String)>[
      for (final r in sql("SELECT name, type, host, url FROM source WHERE type IN ('xtream', 'portal', 'm3u')"))
        switch ('${r['type']}') {
          'm3u' => ('${r['name']}', '${r['url'] ?? ''}'),
          'portal' => ('${r['name']}', '${r['host'] ?? ''}'),
          _ => ('${r['name']}', '${'${r['host'] ?? ''}'.replaceAll(RegExp(r'/+$'), '')}/player_api.php'),
        },
    ];
    return testProxy(use, providers: [for (final (n, l) in providers) (n, l.startsWith('http') ? l : 'http://$l')]);
  }

  /// Turns Live TV's proxy on or off. Off sends everything direct at once.
  Future<void> setLiveProxyOn(bool on) async {
    setPref(liveProxyOnPref, on ? '1' : '0');
    await applyLiveProxy();
  }

  /// Starts or stops the bridge to match the settings. Called at launch too.
  Future<void> applyLiveProxy() async {
    await _bridge?.close();
    _bridge = null;
    if (!liveProxyOn) {
      useLiveRoute(null);
      liveProxyState.value = 'Off';
      return;
    }
    final s = await _withPassword();
    if (!s.valid) {
      useLiveRoute(null);
      liveProxyState.value = 'On, but no proxy is filled in, so Live TV goes direct.';
      return;
    }
    try {
      _bridge = await LiveBridge.start(s, onProblem: (t) => vlog.info('proxy', t), onReport: (t) => vlog.info('proxy', t));
      useLiveRoute(LiveRoute(_bridge!.address, liveTvHosts()));
      liveProxyState.value = 'On: Live TV goes through ${s.kind.label} ${s.host}:${s.port}.';
      vlog.info('proxy', 'Live TV goes through a ${s.kind.label} proxy');
    } on Object catch (e) {
      useLiveRoute(null);
      liveProxyState.value = 'On, but it could not start (${e.runtimeType}), so Live TV goes direct.';
    }
  }

  /// Every host Live TV reaches: its sources, their guides and their streams.
  Set<String> liveTvHosts() {
    final out = <String>{};
    void add(Object? link) {
      final t = '${link ?? ''}'.trim();
      if (t.isEmpty) return;
      final h = Uri.tryParse(t.startsWith('http') ? t : 'http://$t')?.host.toLowerCase();
      if (h != null && h.isNotEmpty) out.add(h);
    }

    for (final r in sql('SELECT host, url FROM source')) {
      add(r['host']);
      add(r['url']);
    }
    for (final r in sql('SELECT url FROM source_guide')) {
      add(r['url']);
    }
    // A playlist's streams may sit on other hosts than the playlist itself.
    for (final r in sql("SELECT DISTINCT substr(url, 1, instr(substr(url, 9), '/') + 7) AS o FROM item WHERE url LIKE 'http%'")) {
      add(r['o']);
    }
    return out;
  }

  /// After a source is added or refreshed, its hosts go through too.
  void refreshLiveHosts() {
    final r = liveRoute;
    if (r != null && !r.everything) r.hosts.addAll(liveTvHosts());
  }
}
