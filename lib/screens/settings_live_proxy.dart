import 'package:flutter/material.dart';

import '../core/data/live_proxy_data.dart';
import '../core/net/live_proxy.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'settings_look.dart' show SettingHead;
import 'source_page.dart' show SettingLine, tell;

/// Settings, VPN for Live TV: Live TV through a VPN's proxy, and Movies &
/// Shows on the person's own connection. One switch turns it off when the
/// provider stops taking the VPN's addresses.
class LiveProxySection extends StatefulWidget {
  const LiveProxySection({super.key});
  @override
  State<LiveProxySection> createState() => _LiveProxySectionState();
}

class _LiveProxySectionState extends State<LiveProxySection> {
  late final ProxySettings _saved = context.storeOnce.liveProxySaved;
  late ProxyKind _kind = _saved.kind;
  late final _host = TextEditingController(text: _saved.host);
  late final _port = TextEditingController(text: _saved.host.isEmpty ? '' : '${_saved.port}');
  late final _user = TextEditingController(text: _saved.user);
  final _password = TextEditingController();
  String? _note;
  bool _bad = false;
  bool _busy = false;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  ProxySettings get _draft => ProxySettings(
    kind: _kind,
    // A pasted "host:port" is read as both.
    host: _host.text.trim().split(':').first,
    port: int.tryParse(_port.text.trim()) ?? int.tryParse(_host.text.trim().split(':').elementAtOrNull(1) ?? '') ?? (_kind == ProxyKind.socks5 ? 1080 : 80),
    user: _user.text.trim(),
  );

  void _say(String t, {bool bad = false}) => setState(() {
    _note = t;
    _bad = bad;
  });

  Future<void> _save() async {
    final d = _draft;
    if (!d.valid) return _say('Fill in the proxy\'s address and port.', bad: true);
    final s = context.storeOnce;
    await s.saveLiveProxy(d, password: _password.text.isEmpty ? null : _password.text);
    _password.clear();
    _port.text = '${d.port}';
    _host.text = d.host;
    _say('Saved.${s.liveProxyOn ? ' Live TV uses it from the next channel.' : ' Switch it on above to use it.'}');
  }

  Future<void> _test() async {
    final d = _draft;
    if (!d.valid) return _say('Fill in the proxy\'s address and port.', bad: true);
    setState(() => _busy = true);
    try {
      final got = await context.storeOnce.testLiveProxy(s: d, password: _password.text.isEmpty ? null : _password.text);
      _say(got);
    } on ProxyFailure catch (e) {
      _say(e.message, bad: true);
    } on Object catch (e) {
      _say('The test failed (${e.runtimeType}).', bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String hint, {bool secret = false, double? width}) {
    final f = TvField(
      child: TextField(
        controller: c,
        obscureText: secret,
        style: ts(15),
        decoration: InputDecoration(isDense: true, hintText: hint),
      ),
    );
    return width == null ? Expanded(child: f) : SizedBox(width: width, child: f);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card0(
          color: Ink0.hover,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.vpn_lock_rounded, size: 20, color: context.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Only Live TV goes through the proxy: channels, the guide, recordings, and Live TV\'s own movies and series. '
                  'Movies & Shows and its add-ons keep your own connection. Leave your VPN app itself off, or it carries everything.',
                  style: ts(14.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Group0(
          children: [
            SettingLine(
              'Use a proxy for Live TV',
              note: 'Switch it off any time, for example if your provider stops working through the VPN. Your proxy stays saved.',
              trailing: Switch(
                key: const ValueKey('switch live proxy'),
                value: s.liveProxyOn,
                onChanged: (v) async {
                  await s.setLiveProxyOn(v);
                  if (context.mounted) tell(context, v ? 'Live TV goes through the proxy from the next channel.' : 'Live TV goes direct from the next channel.');
                },
              ),
            ),
            ValueListenableBuilder<String>(
              valueListenable: liveProxyState,
              builder: (_, state, _) => SettingLine('Now', note: state),
            ),
          ],
        ),
        const SettingHead('The proxy'),
        Group0(
          children: [
            SettingLine(
              'Kind',
              note: 'Most VPNs give SOCKS5. HTTPS is a proxy reached over a secure connection.',
              trailing: Choose0<ProxyKind>(items: {for (final k in ProxyKind.values) k: k.label}, value: _kind, onPick: (k) => setState(() => _kind = k)),
            ),
            SettingLine('Address and port', below: Row(children: [_field(_host, 'proxy.example.com'), const SizedBox(width: 8), _field(_port, _kind == ProxyKind.socks5 ? '1080' : '80', width: 110)])),
            SettingLine(
              'User name',
              note: 'From your VPN\'s manual setup. Leave empty if it needs none.',
              below: Row(children: [_field(_user, 'User name')]),
            ),
            SettingLine(
              'Password',
              note: 'Kept in this computer\'s secure store, never sent to other devices. Leave empty to keep the saved one.',
              below: Row(children: [_field(_password, 'Password', secret: true)]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Action0('Save', main: true, onTap: _busy ? null : _save),
                  const SizedBox(width: 8),
                  Action0(_busy ? 'Testing…' : 'Test', icon: Icons.network_check_rounded, onTap: _busy ? null : _test),
                  const SizedBox(width: 12),
                  if (_note != null)
                    Expanded(
                      child: Text(_note!, style: ts(14, c: _bad ? Ink0.live : Ink0.good)),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SettingHead('With NordVPN'),
        Group0(
          children: [
            SettingLine(
              'Service credentials',
              note:
                  'NordVPN\'s SOCKS5 servers take your service credentials, not your e-mail and password: Nord Account, NordVPN, Manual setup, Service credentials. '
                  'Pick SOCKS5, port 1080, and one of the SOCKS5 server addresses Nord lists in its help pages. Then press Test: it shows the address and country Live TV will appear from.',
            ),
          ],
        ),
      ],
    );
  }
}
