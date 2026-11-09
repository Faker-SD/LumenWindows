import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/data/key_data.dart';
import '../core/data/settings_data.dart';
import '../ui/controls.dart';
import '../ui/look.dart';

/// Asks Settings to open a section, from anywhere. Settings clears it when it arrives.
final settingsJump = ValueNotifier<String?>(null);

bool _open = false;

/// The keys as they stand now, on one sheet. Opens once however often F1 is pressed.
Future<void> showShortcutSheet(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    await showDialog<void>(context: context, builder: (_) => const ShortcutSheet());
  } finally {
    _open = false;
  }
}

class ShortcutSheet extends StatelessWidget {
  const ShortcutSheet({super.key});

  Widget _group(KeyMap keys, String title, List<KeyHelp> rows) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: ts(13, w: FontWeight.w600, c: Ink0.dim))),
        for (final k in rows)
          if (k.cmd == null || keys.of(k.cmd!).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(child: Text(k.does, style: ts(14))),
                  const SizedBox(width: 12),
                  Wrap(spacing: 4, children: [for (final t in k.cmd == null ? [k.keys] : keys.labels(k.cmd!)) KeyCap(t)]),
                ],
              ),
            ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final keys = context.store.keys;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Keyboard shortcuts', style: ts(23, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Keys you change in Settings show here.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final half = (box.maxWidth - 28) / 2;
                      return Wrap(
                        spacing: 28,
                        children: [for (final (title, rows) in shortcutGroups) SizedBox(width: half, child: _group(keys, title, rows))],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  children: [
                    Action0('Change keys', onTap: () {
                      Navigator.of(context).pop();
                      settingsJump.value = 'Keyboard and input';
                      context.go('/settings');
                    }),
                    Action0('Close', main: true, onTap: () => Navigator.of(context).pop()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
