import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/key_data.dart';
import '../core/data/settings_data.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'shortcuts_sheet.dart';
import 'source_page.dart' show SettingLine, askFirst, tell;

/// Waits for one press. Esc leaves things as they are, and a press already taken
/// is named rather than stolen, so no command quietly loses its key.
class KeyCatch extends StatefulWidget {
  const KeyCatch(this.cmd, {super.key});
  final Cmd cmd;
  @override
  State<KeyCatch> createState() => _KeyCatchState();
}

class _KeyCatchState extends State<KeyCatch> {
  String? _taken;

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.handled;
    final press = pressOf(e);
    if (press == null) return KeyEventResult.handled;
    if (press.same(const Bind(LogicalKeyboardKey.escape))) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    final s = context.storeOnce;
    final holder = s.keys.holder(widget.cmd, press);
    if (holder != null) {
      setState(() => _taken = '${press.label} is already ${holder.does}. Press another key.');
      return KeyEventResult.handled;
    }
    s.saveKeys(s.keys.withKey(widget.cmd, press));
    Navigator.of(context).pop();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.cmd.does, style: ts(21, w: FontWeight.w600)),
    content: Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Press the new key. Esc cancels.', style: ts(15)),
            if (_taken != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_taken!, style: ts(14, c: Ink0.live))),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () {
          final s = context.storeOnce;
          s.saveKeys(s.keys.withKey(widget.cmd, null));
          Navigator.of(context).pop();
        },
        child: const Text('No key'),
      ),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
    ],
  );
}

class KeyboardSection extends StatelessWidget {
  const KeyboardSection({super.key});

  Widget _caps(List<String> names) => Wrap(spacing: 4, runSpacing: 4, children: [if (names.isEmpty) Text('No key', style: ts(13.5, c: Ink0.faint)), for (final n in names) KeyCap(n)]);

  Widget _row(BuildContext context, KeyMap keys, KeyHelp k) {
    final c = k.cmd;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Card0(
        // Keys that are not commands, like typing a channel number, are not for changing.
        onTap: c == null ? null : () => showDialog<void>(context: context, builder: (_) => KeyCatch(c)),
        radius: 9,
        color: Colors.transparent,
        pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(k.does, style: ts(14.5))),
            const SizedBox(width: 12),
            _caps(c == null ? [k.keys] : keys.labels(c)),
          ],
        ),
      ),
    );
  }

  Widget _remote() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (group, keys) in remoteGroups) ...[
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 10), child: Text(group, style: ts(16, w: FontWeight.w600, c: Ink0.dim))),
        for (final k in keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                SizedBox(width: 130, child: Align(alignment: Alignment.centerLeft, child: KeyCap(k.keys))),
                Expanded(child: Text(k.does, style: ts(15))),
              ],
            ),
          ),
        const SizedBox(height: 14),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (isTv) return _remote();
    final s = context.store;
    final keys = s.keys;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Group0(
          children: [
            SettingLine('Shortcuts', note: 'F1 or ? shows the list anywhere.', trailing: Action0('Show shortcuts', onTap: () => showShortcutSheet(context))),
            const SettingLine('Change a key', note: 'Click any command below and press its new key. Vesper says when a key is taken.'),
            SettingLine('Reset all keys', note: 'Puts every key back the way it came.', trailing: Action0('Reset all', onTap: keys.isDefault ? null : () async {
              if (!await askFirst(context, 'Reset all keys?', 'Every key goes back the way it came.', 'Reset all')) return;
              s.resetKeys();
              if (context.mounted) tell(context, 'Every key is back the way it came.');
            })),
          ],
        ),
        for (final (group, rows) in shortcutGroups) ...[
          Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: Text(group, style: ts(15, w: FontWeight.w600, c: Ink0.dim))),
          for (final k in rows) _row(context, keys, k),
        ],
      ],
    );
  }
}
