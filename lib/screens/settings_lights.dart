import 'dart:async';

import 'package:flutter/material.dart';

import '../core/lights/lights.dart';
import '../core/lights/lights_hub.dart' show Light;
import '../core/sync/lumen_sync.dart' show LumenSync, LumenAlexa;
import '../core/sync/vesper_account.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show TvField;
import 'source_page.dart';

/// Settings → Lights: the room's lights go down with a film (the owner, 2026-12-27, first on the TV; ADR 0021).
class LightsSection extends StatefulWidget {
  const LightsSection({super.key});
  @override
  State<LightsSection> createState() => _LightsSectionState();
}

class _LightsSectionState extends State<LightsSection> {
  String _busy = '', _said = '';
  VoidCallback? _stop;

  @override
  void initState() {
    super.initState();
    unawaited(Lights.i.load().then((_) => _look()));
  }

  bool _away = false;
  Future<void> _look() async {
    final a = !await Lights.i.atHome();
    if (mounted && a != _away) setState(() => _away = a);
  }

  @override
  void dispose() {
    _stop?.call();
    _token.dispose();
    super.dispose();
  }

  Future<void> _do(String what, Future<String> Function() f) async {
    if (_busy.isNotEmpty) return;
    setState(() {
      _busy = what;
      _said = '';
    });
    var end = '';
    try {
      end = await f();
    } on Object {
      end = 'The lights did not answer. Are they on, and on the same network as this PC?';
    }
    _stop = null;
    if (mounted) {
      setState(() {
        _busy = '';
        _said = end;
      });
    }
  }

  Future<void> _use(Light x, bool on) async {
    await Lights.i.use(x, on);
    if (on && x.wifi) await Lights.i.tryIt(x);
  }

  /// A hub with a button, looked for and paired.
  Widget _hub(String title, String note, String press, Future<String?> Function(void Function(void Function() stop) ready) pair) => SettingLine(
    title,
    note: note,
    trailing: Action0(
      'Find it',
      onTap: () => _do('Looking for it…', () async {
        final bad = await pair((s) {
          if (!mounted) return s();
          setState(() {
            _stop = s;
            _busy = press;
          });
        });
        return bad ?? 'Connected. Pick your lights.';
      }),
    ),
  );

  final _token = TextEditingController();

  /// The rest of the house, through the person's own Alexa routines (Voice Monkey).
  Widget _alexa(Lights l) {
    final account = LumenSync.running;
    if (!l.alexa) {
      return Group0(
        children: [
          if (account != null && account.s.accountNow != null)
            SettingLine(
              'Use the Alexa from my account',
              note: 'Already connected on another device with this Lumen account? It comes here with its buttons, nothing to paste.',
              trailing: Action0('Use it', onTap: () => _do('Asking your account…', () async => await account.alexaTake() ?? 'Alexa connected.')),
            ),
          SettingLine(
            'Connect Alexa',
            note: 'For any light you have in Alexa, of any brand, through Voice Monkey, a free service that starts your Alexa routines.\n'
                '1. Make a free account at voicemonkey.io/start, with the same Amazon account as your Alexa.\n'
                '2. At app.voicemonkey.io/routines make two Routine Triggers: Movie starts and Movie ends. A third, Movie paused, only if you want some light in a pause.\n'
                '3. In the Alexa app make a routine for each. When this happens: the device Alexa Voice Monkey v3, then the one with that name. Then your lights: off when it starts, on when it ends.\n'
                '4. Make a token at app.voicemonkey.io/tokens and paste it here. It is like a password: do not share it.',
            below: Row(
              children: [
                Expanded(child: TvField(child: TextField(controller: _token, obscureText: true, style: ts(15), decoration: const InputDecoration(isDense: true, hintText: 'Your token')))),
                const SizedBox(width: 10),
                Action0(
                  'Connect',
                  onTap: () {
                    final t = _token.text.trim();
                    if (t.isEmpty) return;
                    unawaited(_do('Asking Voice Monkey…', () async {
                      final bad = await l.connectAlexa(t);
                      if (bad == null) {
                        _token.clear();
                        await account?.alexaKeep();
                      }
                      return bad ?? 'Alexa connected.';
                    }));
                  },
                ),
              ],
            ),
          ),
        ],
      );
    }
    final names = {'': 'Nothing', for (final b in l.buttons) b.$1: b.$2};
    const says = ['Alexa, when it starts', 'Alexa, when paused', 'Alexa, at the end'];
    return Group0(
      children: [
        for (var k = 0; k < 3; k++)
          SettingLine(
            says[k],
            note: l.buttons.isEmpty ? 'Voice Monkey has no buttons yet: make them there, then read them again.' : null,
            trailing: Choose0<String>(items: names, value: names.containsKey(l.button(k)) ? l.button(k) : '', onPick: (v) => unawaited(l.put(Lights.moments[k], v).then((_) => account?.alexaKeep()))),
          ),
        SettingLine(
          'Try Alexa',
          note: 'The start\'s routine, and the end\'s a few seconds after.',
          trailing: Action0('Try', onTap: () => _do('Trying…', () async {
            await l.tryAlexa();
            return '';
          })),
        ),
        SettingLine('Read the buttons again', trailing: Action0('Read', onTap: () => _do('Reading…', () async {
          await l.readAlexa();
          await account?.alexaKeep();
          return '';
        }))),
        SettingLine('Disconnect Alexa', trailing: Action0('Disconnect', onTap: () => unawaited(l.forgetAlexa()))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Lights.i,
    builder: (context, _) {
      final l = Lights.i;
      final all = l.all;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (all.isNotEmpty || l.alexa)
            Group0(
              children: [
                SettingLine(
                  'Lights with films',
                  note: 'Off, Lumen leaves your lights alone. Everything below stays as you set it up.',
                  trailing: Switch(value: l.on, onChanged: (v) => unawaited(l.put('on', v))),
                ),
              ],
            ),
          if (_busy.isNotEmpty || _said.isNotEmpty)
            Group0(children: [SettingLine(_busy.isNotEmpty ? _busy : _said, trailing: _stop == null ? null : Action0('Stop', onTap: () => _stop?.call()))]),
          if (_away && (all.isNotEmpty || l.alexa))
            Group0(
              children: [
                SettingLine(
                  'Not on this network yet',
                  note: 'Lights was set up on another one, so films here leave them alone.',
                  trailing: Action0('This is home too', onTap: () => unawaited(l.hereToo().then((_) => _look()))),
                ),
              ],
            ),
          if (all.isNotEmpty)
            Group0(
              children: [
                for (final x in all)
                  SettingLine(x.name, note: x.wifi ? 'Changes for a moment when you pick it, so you see which one it is.' : null, trailing: Switch(value: l.uses(x), onChanged: (v) => unawaited(_use(x, v)))),
              ],
            ),
          Group0(
            children: [
              if (!l.paired) _hub('Find my Lutron box', 'For Lutron lights with their Smart Hub, the small white box joined to your router.', 'Found it. Press the small button on the back of the box, once.', l.pair),
              if (!l.hue) _hub('Find my Philips Hue bridge', 'For Hue lights with their bridge, the white box joined to your router.', 'Found it. Press the big round button on the bridge, once.', l.pairHue),
              SettingLine(
                'Find my Wi-Fi lights',
                note: 'Govee, WiZ and LIFX lights, with no box. For Govee, first switch on LAN Control in each light\'s settings in the Govee app.',
                trailing: Action0(
                  'Find them',
                  onTap: () => _do('Looking for them…', () async {
                    final n = await l.findWifi();
                    return n == 0 ? 'No light answered. For Govee, is LAN Control on in its app? If Windows asked about its firewall, allow Lumen.' : 'Lights found: $n. Pick them.';
                  }),
                ),
              ),
            ],
          ),
          _alexa(l),
          if (all.isNotEmpty || l.alexa)
            Group0(
              children: [
                if (all.isNotEmpty) SettingLine('When it starts', trailing: Choose0<int>(items: lightsStart, value: l.start, onPick: (v) => unawaited(l.put('start', v)))),
                if (all.isNotEmpty) SettingLine('When paused', trailing: Choose0<int>(items: lightsPause, value: l.pause, onPick: (v) => unawaited(l.put('pause', v)))),
                SettingLine(
                  'From',
                  note: 'Films started before this time leave the lights alone.',
                  trailing: Choose0<int>(items: {-1: lightsHour(-1), for (var i = 0; i < 24; i++) (i + 12) % 24: lightsHour((i + 12) % 24)}, value: l.from, onPick: (v) => unawaited(l.put('from', v))),
                ),
                if (l.from >= 0) SettingLine('Until', trailing: Choose0<int>(items: {for (var i = 0; i < 24; i++) i: lightsHour(i)}, value: l.until, onPick: (v) => unawaited(l.put('until', v)))),
                if (all.isNotEmpty) SettingLine('Back as they were at the end', trailing: Switch(value: l.back, onChanged: (v) => unawaited(l.put('back', v)))),
                SettingLine(
                  'Only at home',
                  note: 'Only on the network where you set it up, so a film somewhere else leaves your house alone.',
                  trailing: Switch(
                    value: l.homeOnly,
                    onChanged: (v) async {
                      await l.put('home_only', v);
                      if (v) await l.hereToo();
                      await _look();
                    },
                  ),
                ),
                SettingLine('Games too', trailing: Switch(value: l.games, onChanged: (v) => unawaited(l.put('games', v)))),
                if (all.isNotEmpty) SettingLine(
                  'Try it',
                  note: 'The lights you picked change for a few seconds, then go back.',
                  trailing: Action0('Try', onTap: () {
                    if (!all.any(l.uses)) return setState(() => _said = 'Pick a light first.');
                    unawaited(_do('Trying…', () async => await l.tryIt() ? '' : 'The lights did not answer.'));
                  }),
                ),
              ],
            ),
          if (l.paired || l.hue)
            Group0(
              children: [
                SettingLine('Read the lights again', trailing: Action0('Read', onTap: () => _do('Reading…', () async {
                  await l.read();
                  return '';
                }))),
                if (l.hue) SettingLine('Forget the Hue bridge', note: 'Lumen will not touch its lights until you pair it again.', trailing: Action0('Forget', onTap: () => unawaited(l.forgetHue()))),
                if (l.paired) SettingLine('Forget the Lutron box', note: 'Lumen will not touch its lights until you pair it again.', trailing: Action0('Forget', onTap: () => unawaited(l.forget()))),
              ],
            ),
        ],
      );
    },
  );
}
