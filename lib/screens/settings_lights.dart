import 'dart:async';

import 'package:flutter/material.dart';

import '../core/lights/lights.dart';
import '../core/lights/lights_hub.dart' show Light;
import '../ui/controls.dart';
import '../ui/look.dart';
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
    unawaited(Lights.i.load());
  }

  @override
  void dispose() {
    _stop?.call();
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
    if (on && x.govee) await Lights.i.tryIt(x);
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
          if (_busy.isNotEmpty || _said.isNotEmpty)
            Group0(children: [SettingLine(_busy.isNotEmpty ? _busy : _said, trailing: _stop == null ? null : Action0('Stop', onTap: () => _stop?.call()))]),
          if (all.isNotEmpty)
            Group0(
              children: [
                for (final x in all)
                  SettingLine(x.name, note: x.govee ? 'Changes for a moment when you pick it, so you see which one it is.' : null, trailing: Switch(value: l.uses(x), onChanged: (v) => unawaited(_use(x, v)))),
              ],
            ),
          Group0(
            children: [
              if (!l.paired)
                SettingLine(
                  'Find my Lutron box',
                  note: 'For Lutron lights with their Smart Hub, the small white box joined to your router.',
                  trailing: Action0(
                    'Find it',
                    onTap: () => _do('Looking for it…', () async {
                      final bad = await l.pair((s) {
                        if (!mounted) return s();
                        setState(() {
                          _stop = s;
                          _busy = 'Found it. Press the small button on the back of the box, once.';
                        });
                      });
                      return bad ?? 'Connected. Pick your lights.';
                    }),
                  ),
                ),
              SettingLine(
                'Find my Govee lights',
                note: 'First, in the Govee app, open each light\'s settings and switch on LAN Control. Not every Govee light has it.',
                trailing: Action0(
                  'Find them',
                  onTap: () => _do('Looking for them…', () async {
                    final n = await l.findGovee();
                    return n == 0 ? 'No Govee light answered. Is LAN Control on in the Govee app? If Windows asked about its firewall, allow Lumen.' : 'Govee lights found: $n. Pick them.';
                  }),
                ),
              ),
            ],
          ),
          if (all.isNotEmpty)
            Group0(
              children: [
                SettingLine('When it starts', trailing: Choose0<int>(items: lightsStart, value: l.start, onPick: (v) => unawaited(l.put('start', v)))),
                SettingLine('When paused', trailing: Choose0<int>(items: lightsPause, value: l.pause, onPick: (v) => unawaited(l.put('pause', v)))),
                SettingLine(
                  'From',
                  note: 'Films started before this time leave the lights alone.',
                  trailing: Choose0<int>(items: {-1: lightsHour(-1), for (var i = 0; i < 24; i++) (i + 12) % 24: lightsHour((i + 12) % 24)}, value: l.from, onPick: (v) => unawaited(l.put('from', v))),
                ),
                if (l.from >= 0) SettingLine('Until', trailing: Choose0<int>(items: {for (var i = 0; i < 24; i++) i: lightsHour(i)}, value: l.until, onPick: (v) => unawaited(l.put('until', v)))),
                SettingLine('Back as they were at the end', trailing: Switch(value: l.back, onChanged: (v) => unawaited(l.put('back', v)))),
                SettingLine('Games too', trailing: Switch(value: l.games, onChanged: (v) => unawaited(l.put('games', v)))),
                SettingLine(
                  'Try it',
                  note: 'The lights you picked change for a few seconds, then go back.',
                  trailing: Action0('Try', onTap: () {
                    if (!all.any(l.uses)) return setState(() => _said = 'Pick a light first.');
                    unawaited(_do('Trying…', () async => await l.tryIt() ? '' : 'The lights did not answer.'));
                  }),
                ),
              ],
            ),
          if (l.paired)
            Group0(
              children: [
                SettingLine('Read the lights again', trailing: Action0('Read', onTap: () => _do('Reading…', () async {
                  await l.read();
                  return '';
                }))),
                SettingLine('Forget this box', note: 'Lumen will not touch its lights until you pair it again.', trailing: Action0('Forget', onTap: () => unawaited(l.forget()))),
              ],
            ),
        ],
      );
    },
  );
}
