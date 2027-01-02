import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/addons/watch_collections.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/look_data.dart';
import '../../core/data/saga_data.dart';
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
    final name = await _askName(box);
    box.dispose();
    if (name == null) return;
    // empty: no name over the row, kept as an invisible mark (as the phone and the TV keep it); its own name back with the other key
    s.setHomeRowName(r.key, name == _own ? '' : (name.trim().isEmpty ? '\u200e' : name));
    _done();
  }

  static const _own = '\u0000';

  /// A name typed: empty leaves no name over the row (the owner, 2026-12-02); "Its own name" gives the first back.
  Future<String?> _askName(TextEditingController box) => showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Rename'),
      content: TextField(
        controller: box,
        autofocus: true,
        decoration: const InputDecoration(helperText: 'Leave it empty for no name over the row.'),
        onSubmitted: (v) => Navigator.of(d).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.of(d).pop(_own), child: const Text('Its own name')),
        FilledButton(onPressed: () => Navigator.of(d).pop(box.text), child: const Text('Save')),
      ],
    ),
  );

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
        // posters or wide cards, the row's own choice (the owner, 2026-12-21)
        PopupMenuItem(
          value: 'shape',
          child: Text(context.storeOnce.homeRowWide(r.key) ? 'Show as posters' : 'Show as wide cards', style: wt(14)),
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
      case 'shape':
        if (!mounted) return;
        final s = context.storeOnce;
        s.setHomeRowWide(r.key, !s.homeRowWide(r.key));
        _done();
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
    // Every row in one list: a hidden one only dims where it is, and moves
    // only when moved (the owner's ask, 2026-11-10).
    final shown = all;
    final hidden = [
      for (final r in all)
        if (r.hidden) r,
    ];
    // collections among the rows, in Home's one order (one never placed: before the rows)
    final cols = s.watchCollections;
    final order = s.homeOrder;
    final ranked = <(double, Object)>[
      for (final (i, c) in cols.indexed) (switch (order.indexOf(watchCollectionKey(c.id))) { -1 => -1000.0 + i, final at => at.toDouble() }, c),
      for (final (i, r) in shown.indexed) (switch (order.indexOf(r.key)) { -1 => 100000.0 + i, final at => at.toDouble() }, r),
    ];
    final idx = [for (var i = 0; i < ranked.length; i++) i]..sort((a, b) => ranked[a].$1 == ranked[b].$1 ? a - b : ranked[a].$1.compareTo(ranked[b].$1));
    // the ones on always above the ones off (the owner, 2026-12-21)
    bool isOn(Object e) => e is WatchCollection ? !e.hidden : !(e as HomeRowChoice).hidden;
    final sorted = [for (final i in idx) ranked[i].$2];
    final mixed = [...sorted.where(isOn), ...sorted.where((e) => !isOn(e))];
    void putAll(List<Object> list) {
      s.reorderHomeRows([for (final e in list) e is WatchCollection ? watchCollectionKey(e.id) : (e as HomeRowChoice).key]);
      _done();
    }

    // switched on: to the end of the ones on; off: to the very bottom
    void settle(Object e, bool on) {
      final rest = [...mixed]..remove(e);
      final ons = rest.where(isOn).toList(), offs = rest.where((x) => !isOn(x)).toList();
      final list = on ? [...ons, e, ...offs] : [...ons, ...offs, e];
      s.reorderHomeRows([for (final x in list) x is WatchCollection ? watchCollectionKey(x.id) : (x as HomeRowChoice).key]);
    }

    void putCols(List<WatchCollection> list) {
      s.setWatchCollections(list);
      _done();
    }

    // by the list as it shows, collections and rows together
    void move(int i, int by) {
      final order = [...mixed];
      final j = (i + by).clamp(0, order.length - 1);
      order.insert(j, order.removeAt(i));
      putAll(order);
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
                            watchArrangeCard(
                              lead: const Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(Icons.route_rounded, size: 20, color: W0.text2),
                              ),
                              title: 'Sagas as a row',
                              note: 'They have their own button at the top too',
                              on: s.sagasShown,
                              onChanged: (v) {
                                s.sagasShown = v;
                                _done();
                              },
                            ),
                            if (s.railMenu)
                              watchArrangeCard(
                                lead: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.view_sidebar_rounded, size: 20, color: W0.text2)),
                                title: 'Library, Calendar and Sagas on the left',
                                note: 'In the left menu, not at the top of Movies',
                                on: s.railMine.length == moviesOwnPages.length,
                                onChanged: (v) {
                                  s.setPref(railMinePref, v ? moviesOwnPages.join(',') : '');
                                  _done();
                                },
                              ),
                            // collections and lists in one order, dragged among each other (the owner, 2026-12-05)
                            watchArrangeSection(
                              'Collections and lists · ${all.length - hidden.length + cols.where((c) => !c.hidden).length} on Home',
                              end: hidden.isEmpty
                                  ? null
                                  : TextButton(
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
                            if (all.isEmpty) Text('Your addons have no lists yet.', style: wt(14, c: W0.text3)),
                          ],
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverReorderableList(
                          itemCount: mixed.length,
                          proxyDecorator: (child, _, a) => Material(
                            type: MaterialType.transparency,
                            child: ScaleTransition(scale: Tween(begin: 1.0, end: 1.03).animate(a), child: child),
                          ),
                          onReorderItem: (from, to) {
                            final order = [...mixed];
                            order.insert(to, order.removeAt(from));
                            putAll(order);
                          },
                          itemBuilder: (_, i) {
                            final e = mixed[i];
                            final grip = ReorderableDragStartListener(
                              index: i,
                              child: const MouseRegion(
                                cursor: SystemMouseCursors.grab,
                                child: Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Icon(Icons.drag_indicator_rounded, size: 20, color: W0.text3),
                                ),
                              ),
                            );
                            if (e is WatchCollection) {
                              return watchArrangeCard(
                                key: ValueKey('collection ${e.id}'),
                                lead: grip,
                                title: e.title,
                                note: 'Collection · ${e.folders.length} folders',
                                on: !e.hidden,
                                onChanged: (v) {
                                  settle(e, v);
                                  putCols([for (final x in cols) x.id == e.id ? x.copyWith(hidden: !v) : x]);
                                },
                                more: IconButton(
                                  tooltip: 'Rename ${e.title}',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.edit_rounded, size: 18, color: W0.text3),
                                  onPressed: () async {
                                    final box = TextEditingController(text: e.title.replaceAll('\u200e', ''));
                                    final name = await _askName(box);
                                    box.dispose();
                                    if (name == null || name == _own) return;
                                    putCols([for (final x in cols) x.id == e.id ? x.copyWith(title: name.trim().isEmpty ? '\u200e' : name.trim()) : x]);
                                  },
                                ),
                              );
                            }
                            final r = e as HomeRowChoice;
                            return watchArrangeCard(
                              key: ValueKey(r.key),
                              lead: grip,
                              title: r.title,
                              note: r.addon,
                              on: !r.hidden,
                              onChanged: (v) {
                                settle(r, v);
                                s.setHomeRowHidden(r.key, !v);
                                _done();
                              },
                              more: Builder(
                                builder: (at) => IconButton(
                                  tooltip: 'More for ${r.title}',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _more(at, r, i, mixed.length, move),
                                  icon: const Icon(Icons.more_horiz_rounded, size: 20, color: W0.text3),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 28)),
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

/// A small switch, orange when on.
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
            // orange when on (the owner, 2026-12-05)
            decoration: BoxDecoration(color: on ? accentNow : const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(999)),
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(shape: BoxShape.circle, color: on ? Colors.white : W0.text2),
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

/// The eye: open when the list shows, crossed out when it is hidden.
class WatchEye extends StatelessWidget {
  const WatchEye({super.key, required this.on, required this.label, required this.onChanged});
  final bool on;
  final String label;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: on ? 'Hide $label' : 'Show $label',
    visualDensity: VisualDensity.compact,
    onPressed: () => onChanged(!on),
    icon: Icon(on ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 21, color: on ? W0.text : W0.text3),
  );
}
