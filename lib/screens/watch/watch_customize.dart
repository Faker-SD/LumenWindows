import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/addons/watch_rows.dart';
import '../../ui/look.dart';

/// Customize, on the right of Movies & Shows' Home beside the page, as on our
/// Movies Home: whether Continue watching shows, and every row from the
/// addons, to show or hide, rename, and put in order by arrows or by drag.
/// [onChanged] tells Home to show the new rows.
class WatchCustomizePanel extends StatefulWidget {
  const WatchCustomizePanel({super.key, required this.onClose, required this.onChanged});
  final VoidCallback onClose;
  final VoidCallback onChanged;
  @override
  State<WatchCustomizePanel> createState() => _WatchCustomizePanelState();
}

class _WatchCustomizePanelState extends State<WatchCustomizePanel> {
  void _done() {
    setState(() {});
    widget.onChanged();
  }

  Widget _head(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
    child: Text(
      t.toUpperCase(),
      style: ts(12.5, w: FontWeight.w700, c: Ink0.dim).copyWith(letterSpacing: 1),
    ),
  );

  // On: bright. Off: crossed out and dim, so a hidden one shows at a glance.
  Widget _eye(bool shown, VoidCallback onTap) => IconButton(
    tooltip: shown ? 'Hide' : 'Show',
    onPressed: onTap,
    icon: Icon(shown ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 20, color: shown ? Ink0.text : Ink0.faint),
  );

  Future<void> _rename(HomeRowChoice r) async {
    final s = context.storeOnce;
    final box = TextEditingController(text: r.title);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: box,
          autofocus: true,
          decoration: const InputDecoration(helperText: 'Leave it empty for its own name.'),
          onSubmitted: (v) => Navigator.of(d).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(d).pop(box.text), child: const Text('Save')),
        ],
      ),
    );
    box.dispose();
    if (name == null) return;
    s.setHomeRowName(r.key, name);
    _done();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.storeOnce;
    final rows = s.homeRowChoices();
    void put(List<String> keys) {
      s.reorderHomeRows(keys);
      _done();
    }

    void move(int i, int by) {
      final keys = [for (final r in rows) r.key];
      final j = i + by;
      if (j < 0 || j >= keys.length) return;
      keys.insert(j, keys.removeAt(i));
      put(keys);
    }

    // See-through, with Home softly blurred behind it, so the rows show
    // changing while they are arranged (the owner's ask, 2026-11-10).
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Material(
          color: Ink0.solid.withValues(alpha: 0.62),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 12, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Customize Home', style: ts(24, w: FontWeight.w700)),
                    ),
                    IconButton(tooltip: 'Close', onPressed: widget.onClose, icon: const Icon(Icons.close_rounded)),
                  ],
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverList.list(
                        children: [
                          _head('Rows'),
                          Opacity(
                            opacity: s.continueShown ? 1 : 0.5,
                            child: ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                              leading: _eye(s.continueShown, () {
                                s.continueShown = !s.continueShown;
                                _done();
                              }),
                              title: Text('Continue Watching', style: ts(15.5, w: FontWeight.w600)),
                            ),
                          ),
                          _head('Lists'),
                          if (rows.isEmpty) Text('Your addons have no lists yet.', style: ts(14.5, c: Ink0.dim)),
                        ],
                      ),
                    ),
                    // Dragged by the handle at the right, or moved a place with the arrows.
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      sliver: SliverReorderableList(
                        itemCount: rows.length,
                        onReorderItem: (from, to) {
                          final keys = [for (final r in rows) r.key];
                          keys.insert(to, keys.removeAt(from));
                          put(keys);
                        },
                        itemBuilder: (_, i) {
                          final r = rows[i];
                          return Material(
                            key: ValueKey(r.key),
                            color: Ink0.solid,
                            child: Opacity(
                              opacity: r.hidden ? 0.5 : 1,
                              child: ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                                title: Text(r.title, style: ts(15.5, w: FontWeight.w600)),
                                subtitle: Text(r.addon, style: ts(12.5, c: Ink0.faint)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _eye(!r.hidden, () {
                                      s.setHomeRowHidden(r.key, !r.hidden);
                                      _done();
                                    }),
                                    IconButton(tooltip: 'Rename', onPressed: () => _rename(r), icon: const Icon(Icons.edit_rounded, size: 20)),
                                    IconButton(tooltip: 'Up', onPressed: i == 0 ? null : () => move(i, -1), icon: const Icon(Icons.arrow_upward_rounded, size: 20)),
                                    IconButton(tooltip: 'Down', onPressed: i == rows.length - 1 ? null : () => move(i, 1), icon: const Icon(Icons.arrow_downward_rounded, size: 20)),
                                    ReorderableDragStartListener(
                                      index: i,
                                      child: const MouseRegion(
                                        cursor: SystemMouseCursors.grab,
                                        child: Padding(
                                          padding: EdgeInsets.all(8),
                                          child: Icon(Icons.drag_indicator_rounded, size: 20, color: Ink0.dim),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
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
