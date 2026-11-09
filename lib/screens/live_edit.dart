import 'package:flutter/material.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'channel_dialogs.dart';
import 'channel_menu.dart';

const editRowH = 62.0;

/// The channel list while it is being edited: tick rows, then move them with the
/// buttons or by dragging. It is handed rows a page at a time, like the list it
/// stands in for, and remembers only ids, so its length never matters.
class ChannelEditor extends StatefulWidget {
  const ChannelEditor({super.key, required this.view, required this.total, required this.rowAt, required this.scroll, required this.onDone});
  final ChannelView view;
  final int total;
  final Row0? Function(int index) rowAt;
  final ScrollController scroll;
  final VoidCallback onDone;
  @override
  State<ChannelEditor> createState() => _ChannelEditorState();
}

class _ChannelEditorState extends State<ChannelEditor> {
  final _ticked = <String>{};

  // Every channel in the list, which is a promise and not a set of ids.
  bool _all = false;

  ChannelView get _v => widget.view;
  bool get _some => _ticked.isNotEmpty;
  bool get _moves => _v.canMove && _some && !_all;

  @override
  void didUpdateWidget(ChannelEditor old) {
    super.didUpdateWidget(old);
    if (old.view.key != _v.key) {
      _ticked.clear();
      _all = false;
    }
  }

  void _flip(String id) => setState(() {
    _all = false;
    _ticked.contains(id) ? _ticked.remove(id) : _ticked.add(id);
  });

  void _flipAll() => setState(() {
    _all = !_all;
    _ticked.clear();
  });

  // The one channel being moved stays on screen, however far a press takes it.
  void _follow() {
    if (_ticked.length != 1 || !widget.scroll.hasClients) return;
    final id = _ticked.first;
    final s = context.storeOnce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.scroll.hasClients) return;
      final p = widget.scroll.position;
      final top = s.channelIndex(id, _v) * editRowH;
      if (top < p.pixels) {
        p.jumpTo(top);
      } else if (top + editRowH > p.pixels + p.viewportDimension) {
        p.jumpTo((top + editRowH - p.viewportDimension).clamp(0.0, p.maxScrollExtent));
      }
    });
  }

  void _top() {
    context.storeOnce.moveChannelsToTop(_ticked, _v);
    _follow();
  }

  void _step(int by) {
    context.storeOnce.moveChannels(_ticked, _v, by);
    _follow();
  }

  void _number() {
    final c = context.storeOnce.channelRow(_ticked.first);
    if (c != null) showSetNumber(context, c);
  }

  void _addTo() => _all ? showAddToGroup(context, whole: _v) : showAddToGroup(context, ids: _ticked.toSet());

  Future<void> _reset() async {
    final v = _v;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Reset order?', style: ts(20, w: FontWeight.w600)),
        content: Text(v.myGroup != null ? 'This group goes back to channel order. Your other lists stay as they are.' : (v.isAll ? 'Every channel goes back to the provider\'s order and numbers.' : 'The channels in this list go back to the provider\'s order and numbers.'), style: ts(15, c: Ink0.dim)),
        actions: [
          Action0('Cancel', onTap: () => Navigator.pop(d)),
          Action0('Reset order', main: true, onTap: () => Navigator.pop(d, true)),
        ],
      ),
    );
    if (yes == true && mounted) context.storeOnce.resetOrder(v);
  }

  // [to] is where it lands once it has left the list. Rows are read by their
  // place in the list as it stands, which is one further along past [from].
  void _drop(int from, int to) {
    final moved = widget.rowAt(from)?['id'] as String?;
    if (moved == null || to == from) return;
    final next = to > from ? to + 1 : to;
    final after = next == 0 ? null : widget.rowAt(next - 1)?['id'] as String?;
    final before = next >= widget.total ? null : widget.rowAt(next)?['id'] as String?;
    final done = context.storeOnce.dropChannel(moved, _v, after: after, before: before);
    if (!done) tellUndo(context, 'A channel stays with its source.');
  }

  String get _head {
    if (_all) return '${widget.total} ticked';
    if (_some) return '${_ticked.length} ticked';
    return 'Edit channels';
  }

  String get _hint {
    if (!_v.canMove) return 'This list follows what you watched, so its order cannot change. You can still add to a group.';
    return isTv ? 'Press OK to tick a channel, then move it with the buttons.' : 'Tick channels, then move them with the buttons, or drag a row by its handle.';
  }

  Widget _row(BuildContext context, int i) {
    final c = widget.rowAt(i);
    if (c == null) return SizedBox.shrink(key: ValueKey('gap$i'));
    final id = c['id'] as String;
    final on = _all || _ticked.contains(id);
    return KeyedSubtree(
      key: ValueKey(id),
      child: DecoratedBox(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Ink0.line, width: 0.5))),
        child: Card0(
          onTap: () => _flip(id),
          radius: 10,
          color: on ? Ink0.raised : Colors.transparent,
          hoverColor: on ? Ink0.raised : Ink0.panel,
          pad: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 21, color: on ? context.accent : Ink0.faint),
              if (!isTv && _v.canMove) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Move this channel',
                  child: ReorderableDragStartListener(
                    index: i,
                    child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Icon(Icons.drag_indicator_rounded, size: 20, color: Ink0.faint)),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              ChannelNumber(c['number'] as int?, width: 44),
              const SizedBox(width: 6),
              Logo0(c['logo'] as String?, c['label'] as String, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${c['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                    if (c['now_title'] != null) Text('${c['now_title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list() {
    if (widget.total == 0) return const Blank('Nothing here', 'Try another group, or clear the filter.');
    // A remote has no way to drag, so it gets a plain list and the buttons.
    if (isTv || !_v.canMove) {
      return TvStart(child: ListView.builder(controller: widget.scroll, padding: tvListPad, itemExtent: editRowH, itemCount: widget.total, itemBuilder: _row));
    }
    return ReorderableListView.builder(
      scrollController: widget.scroll,
      itemExtent: editRowH,
      itemCount: widget.total,
      buildDefaultDragHandles: false,
      onReorderItem: _drop,
      proxyDecorator: (child, _, _) => Material(color: Ink0.solidRaised, borderRadius: BorderRadius.circular(10), child: child),
      itemBuilder: _row,
    );
  }

  @override
  Widget build(BuildContext context) => TvBackScope(
    onBack: widget.onDone,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Tooltip(
              message: 'Tick everything in this list',
              child: Card0(
                onTap: _flipAll,
                radius: 8,
                color: Colors.transparent,
                pad: const EdgeInsets.all(4),
                child: Icon(_all ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 21, color: _all ? context.accent : Ink0.faint),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(_head, style: ts(15, w: FontWeight.w600))),
            Action0('Done', onTap: widget.onDone),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Action0('Top', onTap: _moves ? _top : null),
            Action0('Up', onTap: _moves ? () => _step(-1) : null),
            Action0('Down', onTap: _moves ? () => _step(1) : null),
            Action0('Number', onTap: _moves && _ticked.length == 1 ? _number : null),
            Action0('Add to group', onTap: _some || _all ? _addTo : null),
            Action0('Reset order', onTap: _v.canMove ? _reset : null),
          ],
        ),
        const SizedBox(height: 8),
        Text(_hint, style: ts(13, c: Ink0.faint)),
        const SizedBox(height: 8),
        Expanded(child: _list()),
      ],
    ),
  );
}
