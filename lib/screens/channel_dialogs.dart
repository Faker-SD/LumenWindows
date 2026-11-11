import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/channel_data.dart';
import '../core/data/channel_edit_data.dart';
import '../core/data/for_you_data.dart';
import '../core/data/my_group_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

void tellUndo(BuildContext context, String text, {VoidCallback? undo}) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(text, style: ts(14.5)),
      backgroundColor: Ink0.raised,
      behavior: SnackBarBehavior.floating,
      width: 460,
      // Gone after 3 s even with Undo on it (the owner's ask, 2026-11-11):
      // Flutter keeps a note with an action until it is pressed, unless told.
      duration: const Duration(seconds: 3),
      persist: false,
      action: undo == null ? null : SnackBarAction(label: 'Undo', onPressed: undo),
    ),
  );
}

InputDecoration channelField(String hint) => InputDecoration(
  isDense: true,
  hintText: hint,
  filled: true,
  fillColor: Ink0.raised,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
);

/// Gives a channel a number of your own. A number in use swaps, and the dialog
/// says so before anything changes.
Future<void> showSetNumber(BuildContext context, Row0 c) => showDialog<void>(context: context, builder: (_) => _SetNumber(context, c));

class _SetNumber extends StatefulWidget {
  const _SetNumber(this.outer, this.c);

  /// Stays mounted after this dialog closes, for the note about what happened.
  final BuildContext outer;
  final Row0 c;
  @override
  State<_SetNumber> createState() => _SetNumberState();
}

class _SetNumberState extends State<_SetNumber> {
  late final _row = context.storeOnce.channelRow(widget.c['id'] as String) ?? widget.c;
  late final _text = TextEditingController(text: '${_row['number'] ?? ''}');
  bool _bad = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  int? get _number => int.tryParse(_text.text);

  void _save() {
    final s = context.storeOnce;
    final n = _number;
    if (_text.text.isNotEmpty && (n == null || n < 1 || n > maxChannelNumber)) return setState(() => _bad = true);
    final swap = s.setChannelNumber(_row['id'] as String, n);
    Navigator.pop(context);
    if (swap != null && widget.outer.mounted) tellUndo(widget.outer, swap.number == null ? '${swap.name} gave up its number' : '${swap.name} is now ${swap.number}');
  }

  String get _note {
    if (_bad) return 'Use a number from 1 to $maxChannelNumber.';
    final n = _number;
    final holder = n == null ? null : context.storeOnce.numberHolder(_row['id'] as String, n);
    if (holder != null) return 'That is ${holder['label']} now. The two channels swap numbers.';
    final own = _row['provider_number'];
    return own == null ? 'Leave this empty to clear it.' : 'Leave this empty to go back to $own, the provider\'s number.';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Set number', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${_row['label']}', overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim)),
          const SizedBox(height: 10),
          TvField(
            child: TextField(
              controller: _text,
              autofocus: true,
              style: ts(15),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter('$maxChannelNumber'.length)],
              onChanged: (_) => setState(() => _bad = false),
              onSubmitted: (_) => _save(),
              decoration: channelField('Channel number'),
            ),
          ),
          const SizedBox(height: 10),
          Text(_note, style: ts(13, c: _bad ? Ink0.live : Ink0.faint)),
        ],
      ),
    ),
    actions: [
      Action0('Cancel', onTap: () => Navigator.pop(context)),
      Action0('Save', main: true, onTap: _save),
    ],
  );
}

/// New group, or a new name for one. Hands back its id, or null if dismissed.
Future<int?> showNameGroup(BuildContext context, {Row0? group}) => showDialog<int>(context: context, builder: (_) => _NameGroup(group));

class _NameGroup extends StatefulWidget {
  const _NameGroup(this.group);
  final Row0? group;
  @override
  State<_NameGroup> createState() => _NameGroupState();
}

class _NameGroupState extends State<_NameGroup> {
  late final _name = TextEditingController(text: widget.group?['name'] as String?);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final s = context.storeOnce;
    final g = widget.group;
    final id = g == null ? s.newMyGroup(_name.text) : g['id'] as int;
    if (id == null) return;
    if (g != null) s.renameMyGroup(id, _name.text);
    Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.group == null ? 'New group' : 'Rename group', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 380,
      child: TvField(child: TextField(controller: _name, autofocus: true, style: ts(15), onSubmitted: (_) => _save(), decoration: channelField('Group name'))),
    ),
    actions: [
      Action0('Cancel', onTap: () => Navigator.pop(context)),
      Action0('Save', main: true, onTap: _save),
    ],
  );
}

/// Asks first, because a group can hold a lot of picking.
Future<void> showDeleteGroup(BuildContext context, Row0 group) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('Delete ${group['name']}?', style: ts(20, w: FontWeight.w600)),
      content: Text('The group goes. Its channels stay in your other lists.', style: ts(15, c: Ink0.dim)),
      actions: [
        Action0('Cancel', onTap: () => Navigator.pop(d)),
        Action0('Delete', main: true, onTap: () => Navigator.pop(d, true)),
      ],
    ),
  );
  if (yes == true && context.mounted) context.storeOnce.deleteMyGroup(group['id'] as int);
}

/// A menu for one of your groups, opened under [context].
Future<void> openGroupMenu(BuildContext context, Row0 group) async {
  final run = await showMenuBelow<VoidCallback>(context, [
    PopupMenuItem(value: () => showNameGroup(context, group: group), height: 42, child: Text('Rename', style: ts(14.5))),
    PopupMenuItem(value: () => showDeleteGroup(context, group), height: 42, child: Text('Delete', style: ts(14.5))),
  ]);
  if (run != null && context.mounted) run();
}

/// Puts channels in your groups. For one channel the ticks show where it is now
/// and can take it out. For several, or a [whole] list, they say where to add.
Future<void> showAddToGroup(BuildContext context, {String? channel, Set<String> ids = const {}, ChannelView? whole}) =>
    showDialog<void>(context: context, builder: (_) => _AddToGroup(channel: channel, ids: ids, whole: whole));

class _AddToGroup extends StatefulWidget {
  const _AddToGroup({this.channel, required this.ids, this.whole});
  final String? channel;
  final Set<String> ids;
  final ChannelView? whole;
  @override
  State<_AddToGroup> createState() => _AddToGroupState();
}

class _AddToGroupState extends State<_AddToGroup> {
  late var _groups = context.storeOnce.myGroups();
  late final _on = widget.channel == null ? <int>{} : context.storeOnce.groupsOf(widget.channel!);

  // For You comes first, on any profile that has it.
  late final _fy = context.storeOnce.hasForYou;
  late final _fyWas = widget.channel != null && context.storeOnce.inForYou(widget.channel!);
  late var _fyOn = _fyWas;

  Future<void> _new() async {
    final id = await showNameGroup(context);
    if (id == null || !mounted) return;
    setState(() {
      _groups = context.storeOnce.myGroups();
      _on.add(id);
    });
  }

  void _save() {
    final s = context.storeOnce;
    final one = widget.channel;
    if (one != null) {
      s.setChannelGroups(one, _on);
      if (_fyOn != _fyWas) _fyOn ? s.addToForYou(one) : s.removeFromForYou(one);
    } else if (widget.whole != null) {
      s.addViewToGroups(widget.whole!, _on);
      if (_fyOn) s.addViewToForYou(widget.whole!);
    } else {
      s.addToGroups(widget.ids, _on);
      if (_fyOn) s.addManyToForYou(widget.ids);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Add to group', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 380,
      height: ((_groups.length + (_fy ? 1 : 0)) * 46.0 + 50).clamp(96.0, 340.0),
      child: TvStart(
        child: ListView.builder(
          padding: tvListPad,
          itemExtent: 46,
          itemCount: _groups.length + 1 + (_fy ? 1 : 0),
          itemBuilder: (_, k) {
            if (_fy && k == 0) {
              return Card0(
                onTap: () => setState(() => _fyOn = !_fyOn),
                radius: 10,
                color: Colors.transparent,
                pad: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(children: [
                  Icon(_fyOn ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: _fyOn ? context.accent : Ink0.faint),
                  const SizedBox(width: 10),
                  Icon(Icons.near_me_rounded, size: 16, color: context.accent),
                  const SizedBox(width: 6),
                  Text('For You', style: ts(14.5)),
                ]),
              );
            }
            final i = k - (_fy ? 1 : 0);
            if (i == _groups.length) {
              return Card0(
                onTap: _new,
                radius: 10,
                color: Colors.transparent,
                pad: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(children: [const Icon(Icons.add_rounded, size: 20, color: Ink0.dim), const SizedBox(width: 10), Text('New group', style: ts(14.5))]),
              );
            }
            final g = _groups[i];
            final id = g['id'] as int;
            final on = _on.contains(id);
            return Card0(
              onTap: () => setState(() => on ? _on.remove(id) : _on.add(id)),
              radius: 10,
              color: Colors.transparent,
              pad: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: on ? context.accent : Ink0.faint),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${g['name']}', overflow: TextOverflow.ellipsis, style: ts(14.5))),
                  Text('${g['n']}', style: ts(13, c: Ink0.faint)),
                ],
              ),
            );
          },
        ),
      ),
    ),
    actions: [
      Action0('Cancel', onTap: () => Navigator.pop(context)),
      Action0('Save', main: true, onTap: _save),
    ],
  );
}

/// Top, Up and Down on every row, so a remote does what a mouse does. Your own
/// groups keep to the top and move among themselves.
Future<void> showGroupOrder(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _GroupOrder());

class _GroupOrder extends StatefulWidget {
  const _GroupOrder();
  @override
  State<_GroupOrder> createState() => _GroupOrderState();
}

class _GroupOrderState extends State<_GroupOrder> {
  late final _mine = context.storeOnce.myGroups().toList();
  late final _groups = context.storeOnce.categories('live').toList();

  void _move(List<Row0> list, int at, int to) => setState(() => list.insert(to.clamp(0, list.length - 1), list.removeAt(at)));

  void _reset() {
    context.storeOnce.setGroupOrder(null);
    setState(() {
      _groups
        ..clear()
        ..addAll(context.storeOnce.categories('live'));
    });
  }

  void _done() {
    final s = context.storeOnce;
    if (_mine.isNotEmpty) s.setMyGroupOrder([for (final g in _mine) g['id'] as int]);
    s.setGroupOrder([for (final g in _groups) g['id'] as int]);
    Navigator.pop(context);
  }

  Widget _row(List<Row0> list, int at) {
    final g = list[at];
    final n = g['n'] as int;
    return Container(
      key: ValueKey(g),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Ink0.line, width: 0.5))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${g['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                Text(n == 1 ? '1 channel' : '$n channels', style: ts(12.5, c: Ink0.faint)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Tag('Top', onTap: () => _move(list, at, 0)),
          const SizedBox(width: 6),
          Tag('Up', onTap: () => _move(list, at, at - 1)),
          const SizedBox(width: 6),
          Tag('Down', onTap: () => _move(list, at, at + 1)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine.length;
    final heads = mine > 0 ? 2 : 0;
    return Dialog(
      child: SizedBox(
        width: 600,
        height: 600,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Group order', style: ts(24, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Live and the Guide list groups in this order.', style: ts(14.5, c: Ink0.dim)),
              const SizedBox(height: 10),
              Expanded(
                child: _groups.isEmpty && mine == 0
                    ? const Blank('No groups yet', 'Groups arrive with your source.')
                    : TvStart(
                        child: ListView.builder(
                          padding: tvListPad,
                          itemCount: _groups.length + mine + heads,
                          itemExtent: 60,
                          itemBuilder: (_, i) {
                            if (heads > 0 && (i == 0 || i == mine + 1)) {
                              return Align(alignment: Alignment.bottomLeft, child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(i == 0 ? 'My groups' : 'Channel groups', style: ts(12.5, w: FontWeight.w500, c: Ink0.faint))));
                            }
                            if (heads > 0 && i <= mine) return _row(_mine, i - 1);
                            return _row(_groups, i - (heads > 0 ? mine + 2 : 0));
                          },
                        ),
                      ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Action0('Reset order', onTap: _reset),
                  const SizedBox(width: 10),
                  Action0('Done', main: true, onTap: _done),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One thing the Guide can list.
class ChannelList {
  const ChannelList(this.view, this.label);
  final ChannelView view;
  final String label;
}

/// Everything you can browse, with counts. Providers can have hundreds of
/// groups, too many for a menu, so it is searchable.
Future<ChannelList?> pickList(BuildContext context, {ChannelView? current}) => showDialog<ChannelList>(context: context, builder: (_) => _ListPicker(current));

class _ListPicker extends StatefulWidget {
  const _ListPicker(this.current);
  final ChannelView? current;
  @override
  State<_ListPicker> createState() => _ListPickerState();
}

class _ListPickerState extends State<_ListPicker> {
  // Each count is a query, and a dialog can afford them once.
  late final _lists = () {
    final s = context.storeOnce;
    Object entry(ChannelView v, String label) => (ChannelList(v, label), s.channelTotal(v));
    return <Object>[
      'Lists',
      entry(const ChannelView(), 'All channels'),
      if (s.hasForYou) entry(const ChannelView(myGroup: forYouGroup), 'For You'),
      entry(const ChannelView(starred: true), 'Starred'),
      entry(const ChannelView(recent: true), 'Recently watched'),
      if (s.myGroups().isNotEmpty) 'My groups',
      for (final g in s.myGroups()) (ChannelList(ChannelView(myGroup: g['id'] as int), '${g['name']}'), g['n'] as int),
      'Channel groups',
      for (final g in s.categories('live')) (ChannelList(ChannelView(group: g['id'] as int), '${g['name']}'), g['n'] as int),
    ];
  }();
  String _text = '';

  List<Object> get _shown {
    final t = _text.toLowerCase();
    if (t.isEmpty) return _lists;
    return [
      for (final e in _lists)
        if (e is (ChannelList, int) && e.$1.label.toLowerCase().contains(t)) e,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final list = _shown;
    final at = widget.current?.key;
    return Dialog(
      child: SizedBox(
        width: 420,
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              TvField(child: TextField(autofocus: !isTv, style: ts(15), decoration: channelField('Find a group'), onChanged: (v) => setState(() => _text = v.trim()))),
              const SizedBox(height: 10),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text('Nothing matches.', style: ts(14.5, c: Ink0.dim)))
                    : TvStart(
                        child: ListView.builder(
                          padding: tvListPad,
                          itemExtent: 44,
                          itemCount: list.length,
                          itemBuilder: (_, i) {
                            final e = list[i];
                            if (e is! (ChannelList, int)) return Align(alignment: Alignment.bottomLeft, child: Padding(padding: const EdgeInsets.only(left: 12, bottom: 6), child: Text('$e', style: ts(12.5, w: FontWeight.w500, c: Ink0.faint))));
                            final on = at == e.$1.view.key;
                            return Card0(
                              onTap: () => Navigator.pop(context, e.$1),
                              radius: 10,
                              color: on ? Ink0.raised : Colors.transparent,
                              pad: const EdgeInsets.symmetric(horizontal: 12),
                              child: Row(
                                children: [
                                  Expanded(child: Text(e.$1.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: on ? FontWeight.w500 : FontWeight.w400))),
                                  Text('${e.$2}', style: ts(13, c: Ink0.faint)),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
