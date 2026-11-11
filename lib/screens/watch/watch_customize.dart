import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/addons/watch_rows.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

/// Customize, on the right of Movies & Shows' Home beside the page: whether
/// Continue watching shows, and every row from the addons as a card to drag
/// into order, switch off, rename or move from its menu. Hidden rows wait in
/// their own group below (redrawn at the owner's ask, 2026-11-10).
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

  Future<void> _more(BuildContext at, HomeRowChoice r, int i, int count, void Function(int, int) move) async {
    final box = at.findRenderObject() as RenderBox?;
    if (box == null) return;
    final o = box.localToGlobal(Offset.zero);
    final pick = await showMenu<String>(
      context: context,
      color: W0.card,
      position: RelativeRect.fromLTRB(o.dx - 120, o.dy + box.size.height, o.dx + box.size.width, 0),
      items: [
        PopupMenuItem(
          value: 'rename',
          child: Text('Rename', style: wt(14)),
        ),
        if (i > 0)
          PopupMenuItem(
            value: 'top',
            child: Text('Move to the top', style: wt(14)),
          ),
        if (i > 0)
          PopupMenuItem(
            value: 'up',
            child: Text('Move up', style: wt(14)),
          ),
        if (i < count - 1)
          PopupMenuItem(
            value: 'down',
            child: Text('Move down', style: wt(14)),
          ),
      ],
    );
    switch (pick) {
      case 'rename':
        await _rename(r);
      case 'top':
        move(i, -i);
      case 'up':
        move(i, -1);
      case 'down':
        move(i, 1);
    }
  }

  // A row as a soft card: the handle, its name and addon, a menu and a switch.
  @override
  Widget build(BuildContext context) {
    final s = context.storeOnce;
    final all = s.homeRowChoices();
    final shown = [
      for (final r in all)
        if (!r.hidden) r,
    ];
    final hidden = [
      for (final r in all)
        if (r.hidden) r,
    ];
    // Only the rows on Home are put in order; hidden ones wait below.
    void put(List<HomeRowChoice> order) {
      s.reorderHomeRows([for (final r in order) r.key, for (final r in hidden) r.key]);
      _done();
    }

    void move(int i, int by) {
      final order = [...shown];
      final j = (i + by).clamp(0, order.length - 1);
      order.insert(j, order.removeAt(i));
      put(order);
    }

    // See-through, with Home softly blurred behind it, so the rows show
    // changing while they are arranged (the owner's ask, 2026-11-10).
    return ClipRRect(
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3121212), Color(0xCC0D0D0D)]),
            border: Border(left: BorderSide(color: Color(0x1AFFFFFF))),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 22, 14, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Customize Home', style: wt(24, w: FontWeight.w800, spacing: -0.4)),
                            const SizedBox(height: 4),
                            Text('Drag to put rows in order. Switch off the ones you never watch.', style: wt(13, c: W0.text2)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.close_rounded, color: W0.text),
                      ),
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
                            watchArrangeSection('Always first'),
                            watchArrangeCard(
                              lead: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(Icons.history_rounded, size: 20, color: W0.text2),
                              ),
                              title: 'Continue Watching',
                              note: 'Where you left off',
                              on: s.continueShown,
                              onChanged: (v) {
                                s.continueShown = v;
                                _done();
                              },
                            ),
                            watchArrangeSection('On Home · ${shown.length}'),
                            if (all.isEmpty) Text('Your addons have no lists yet.', style: wt(14, c: W0.text3)),
                          ],
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverReorderableList(
                          itemCount: shown.length,
                          proxyDecorator: (child, _, a) => Material(
                            type: MaterialType.transparency,
                            child: ScaleTransition(scale: Tween(begin: 1.0, end: 1.03).animate(a), child: child),
                          ),
                          onReorderItem: (from, to) {
                            final order = [...shown];
                            order.insert(to, order.removeAt(from));
                            put(order);
                          },
                          itemBuilder: (_, i) {
                            final r = shown[i];
                            return watchArrangeCard(
                              key: ValueKey(r.key),
                              lead: ReorderableDragStartListener(
                                index: i,
                                child: const MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.drag_indicator_rounded, size: 20, color: W0.text3),
                                  ),
                                ),
                              ),
                              title: r.title,
                              note: r.addon,
                              on: true,
                              onChanged: (_) {
                                s.setHomeRowHidden(r.key, true);
                                _done();
                              },
                              more: Builder(
                                builder: (at) => IconButton(
                                  tooltip: 'More for ${r.title}',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _more(at, r, i, shown.length, move),
                                  icon: const Icon(Icons.more_horiz_rounded, size: 20, color: W0.text3),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (hidden.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                          sliver: SliverList.list(
                            children: [
                              watchArrangeSection(
                                'Hidden · ${hidden.length}',
                                end: TextButton(
                                  onPressed: () {
                                    for (final r in hidden) {
                                      s.setHomeRowHidden(r.key, false);
                                    }
                                    _done();
                                  },
                                  child: Text(
                                    'Show all',
                                    style: wt(13, w: FontWeight.w700, c: W0.text2),
                                  ),
                                ),
                              ),
                              for (final r in hidden)
                                watchArrangeCard(
                                  key: ValueKey('hidden ${r.key}'),
                                  lead: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.visibility_off_rounded, size: 18, color: W0.text3),
                                  ),
                                  title: r.title,
                                  note: r.addon,
                                  on: false,
                                  onChanged: (_) {
                                    s.setHomeRowHidden(r.key, false);
                                    _done();
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small switch, white when on.
class WatchToggle extends StatelessWidget {
  const WatchToggle({super.key, required this.on, required this.label, required this.onChanged});
  final bool on;
  final String label;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    label: on ? 'Hide $label' : 'Show $label',
    child: Tooltip(
      message: on ? 'Hide' : 'Show',
      child: GestureDetector(
        onTap: () => onChanged(!on),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: motion(context, W0.focus),
            width: 42,
            height: 24,
            padding: const EdgeInsets.all(3),
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(color: on ? W0.text : const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(999)),
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(shape: BoxShape.circle, color: on ? W0.onAccent : W0.text2),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A row as a soft card: a handle, its name and note, a menu and a switch.
Widget watchArrangeCard({required Widget lead, required String title, String? note, required bool on, required ValueChanged<bool> onChanged, Widget? more, Key? key}) => Padding(
  key: key,
  padding: const EdgeInsets.only(bottom: 6),
  child: Material(
    type: MaterialType.transparency,
    child: Container(
      padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
      decoration: BoxDecoration(
        color: on ? const Color(0x14FFFFFF) : const Color(0x08FFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x0FFFFFFF)),
      ),
      child: Row(
        children: [
          lead,
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(15, w: FontWeight.w600, c: on ? W0.text : W0.text3),
                ),
                if (note != null)
                  Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: wt(12, c: W0.text3),
                  ),
              ],
            ),
          ),
          ?more,
          const SizedBox(width: 6),
          WatchToggle(key: ValueKey('toggle $title'), on: on, label: title, onChanged: onChanged),
        ],
      ),
    ),
  ),
);

/// A heading over a group of cards.
Widget watchArrangeSection(String t, {Widget? end}) => Padding(
  padding: const EdgeInsets.fromLTRB(2, 22, 0, 10),
  child: Row(
    children: [
      Expanded(
        child: Text(
          t.toUpperCase(),
          style: wt(12, w: FontWeight.w800, c: W0.text3).copyWith(letterSpacing: 1.3),
        ),
      ),
      ?end,
    ],
  ),
);
