import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/key_data.dart';
import 'look.dart';
import 'tv.dart';

/// Minus, a value and plus, for a setting that moves in steps. A remote reaches
/// both keys with Left and Right, so nothing here needs a mouse.
class Stepper0 extends StatelessWidget {
  const Stepper0({super.key, required this.label, this.onDown, this.onUp, this.width = 92, this.downTip = 'Less', this.upTip = 'More'});
  final String label;
  final VoidCallback? onDown;
  final VoidCallback? onUp;
  final double width;
  final String downTip;
  final String upTip;

  @override
  Widget build(BuildContext context) => Container(
    decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(10)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(tooltip: downTip, iconSize: 15, visualDensity: VisualDensity.compact, onPressed: onDown, icon: const Icon(Icons.remove_rounded)),
        SizedBox(width: width, child: Text(label, textAlign: TextAlign.center, style: ts(13.5).copyWith(fontFeatures: tabular))),
        IconButton(tooltip: upTip, iconSize: 15, visualDensity: VisualDensity.compact, onPressed: onUp, icon: const Icon(Icons.add_rounded)),
      ],
    ),
  );
}

/// One value out of a list, with the stepper's keys walking along it.
class ListStepper<T> extends StatelessWidget {
  const ListStepper({super.key, required this.values, required this.value, required this.label, required this.onPick, this.width = 92});
  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onPick;
  final double width;

  @override
  Widget build(BuildContext context) {
    final at = values.indexOf(value);
    return Stepper0(label: label(value), width: width, onDown: at <= 0 ? null : () => onPick(values[at - 1]), onUp: at < 0 || at == values.length - 1 ? null : () => onPick(values[at + 1]));
  }
}

/// Picks one of many: a tag that opens a menu under itself. The TV-safe
/// `showMenuBelow` places it, so it lands right on the scaled canvas too.
class Choose0<T> extends StatelessWidget {
  const Choose0({super.key, required this.items, required this.value, required this.onPick});
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (c) => Tag(
      items[value] ?? '',
      icon: Icons.expand_more_rounded,
      onTap: () async {
        final picked = await showMenuBelow<T>(c, [
          for (final e in items.entries) CheckedPopupMenuItem<T>(value: e.key, checked: e.key == value, height: 38, child: Text(e.value, style: ts(14))),
        ]);
        if (picked != null) onPick(picked);
      },
    ),
  );
}

/// A key's name on a small plate.
class KeyCap extends StatelessWidget {
  const KeyCap(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(color: Ink0.raised, borderRadius: BorderRadius.circular(7), border: Border.all(color: Ink0.line)),
    child: Text(text, style: ts(13, w: FontWeight.w500)),
  );
}

/// What a press means to a `CallbackShortcuts`, from the saved keys. [once] lists
/// commands a held key must not repeat, like changing channel.
Map<ShortcutActivator, VoidCallback> keyBindings(KeyMap keys, Map<Cmd, VoidCallback> acts, {Set<Cmd> once = const {}}) => {
  for (final e in acts.entries)
    for (final b in keys.of(e.key)) SingleActivator(b.key, control: b.ctrl, shift: b.shift, alt: b.alt, includeRepeats: !once.contains(e.key)): e.value,
};

/// The press in a key event, or null for a key with nothing of its own to give,
/// like Ctrl alone. Modifier keys are the only ones with synonyms.
Bind? pressOf(KeyEvent e) {
  if (e.logicalKey.synonyms.isNotEmpty) return null;
  final k = HardwareKeyboard.instance;
  return Bind(e.logicalKey, ctrl: k.isControlPressed, shift: k.isShiftPressed, alt: k.isAltPressed);
}
