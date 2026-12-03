import 'package:flutter/material.dart';

import '../../core/data/subtitle_langs_data.dart';
import '../../core/store.dart';
import '../../ui/watch_look.dart';

/// Subtitle languages, from Movies & Shows' Playback settings: each one shown
/// or hidden with the eye, and put in order by arrows or by drag. The player's
/// Subtitles list follows it.
Future<void> arrangeSubLangs(BuildContext context, Store s) => showDialog<void>(context: context, builder: (_) => _SubLangsDialog(s));

class _SubLangsDialog extends StatefulWidget {
  const _SubLangsDialog(this.s);
  final Store s;
  @override
  State<_SubLangsDialog> createState() => _SubLangsDialogState();
}

class _SubLangsDialogState extends State<_SubLangsDialog> {
  late final List<String> _order;
  late final Set<String> _hidden;

  @override
  void initState() {
    super.initState();
    final now = widget.s.subLangs;
    // The person's order first, then every other language in the default order.
    _order = [...now.order, for (final n in subLangChoices) if (!now.order.contains(n)) n];
    _hidden = {...now.hidden};
  }

  void _keep() {
    setState(() {});
    widget.s.setSubLangs(_order, _hidden);
  }

  void _move(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _order.length) return;
    _order.insert(j, _order.removeAt(i));
    _keep();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: W0.raised,
    title: Text('Subtitle languages', style: wt(22, w: FontWeight.w800)),
    content: SizedBox(
      width: 480,
      height: 520,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('The first ones show at the top of Subtitles. The eye hides a language you never want listed. Clear hides them all, so you can show just the ones you want.', style: wt(13.5, c: W0.text2)),
          const SizedBox(height: 12),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _order.length,
              onReorderItem: (from, to) {
                _order.insert(to, _order.removeAt(from));
                _keep();
              },
              itemBuilder: (_, i) {
                final name = _order[i];
                final off = _hidden.contains(name);
                return Opacity(
                  key: ValueKey(name),
                  opacity: off ? 0.45 : 1,
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 4),
                    leading: IconButton(
                      tooltip: off ? 'Show' : 'Hide',
                      icon: Icon(off ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 20),
                      onPressed: () {
                        if (off) {
                          // shown again: it goes after the ones already shown, so the ones picked lead
                          _hidden.remove(name);
                          _order.remove(name);
                          final last = _order.lastIndexWhere((n) => !_hidden.contains(n));
                          _order.insert(last + 1, name);
                        } else {
                          _hidden.add(name);
                        }
                        _keep();
                      },
                    ),
                    title: Text(name, style: wt(15, w: FontWeight.w600)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(tooltip: 'Up', onPressed: i == 0 ? null : () => _move(i, -1), icon: const Icon(Icons.arrow_upward_rounded, size: 18)),
                        IconButton(tooltip: 'Down', onPressed: i == _order.length - 1 ? null : () => _move(i, 1), icon: const Icon(Icons.arrow_downward_rounded, size: 18)),
                        ReorderableDragStartListener(
                          index: i,
                          child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_indicator_rounded, size: 20))),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      // all hidden, to then show only the ones wanted (the owner, 2026-12-02)
      TextButton(
        onPressed: () {
          _hidden.addAll(_order);
          _keep();
        },
        child: const Text('Clear'),
      ),
      TextButton(
        onPressed: () {
          widget.s.setSubLangs(defaultSubOrder, {});
          Navigator.of(context).pop();
        },
        child: const Text('Reset'),
      ),
      FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
    ],
  );
}
