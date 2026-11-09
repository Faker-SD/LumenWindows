import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/data/channel_data.dart';
import '../core/data/for_you_data.dart';
import '../core/data/guide_data.dart';
import '../core/data/profile_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'add_to_sport.dart';
import 'channel_dialogs.dart';
import 'player.dart';

const _hiddenPage = 100;

/// Sends a channel to the review screen with its row open.
void fixMatch(BuildContext context, String id) => goOrPush(context, '/matches?focus=${Uri.encodeComponent(id)}');

Future<void> showChannelMenu(BuildContext context, Row0 c, Offset at) async {
  final s = context.storeOnce;
  final id = c['id'] as String;
  final group = c['category_id'] as int?;
  final starred = s.channelRow(id)?['starred'] == 1;
  final size = MediaQuery.sizeOf(context);
  PopupMenuItem<VoidCallback> item(String label, IconData icon, VoidCallback run) => PopupMenuItem(
    value: run,
    height: 42,
    child: Row(
      children: [
        Icon(icon, size: 18, color: Ink0.dim),
        const SizedBox(width: 12),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: ts(14.5))),
      ],
    ),
  );

  final run = await showMenu<VoidCallback>(
    context: context,
    useRootNavigator: true,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Ink0.line)),
    position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
    items: [
      item('Watch', Icons.play_arrow_rounded, () => playChannel(context, id)),
      item('Open in Multi', Icons.grid_view_rounded, () => context.go('/multiview?add=${Uri.encodeComponent(id)}')),
      item(starred ? 'Remove star' : 'Star', starred ? Icons.star_rounded : Icons.star_outline_rounded, () => s.toggleStar(id)),
      item('Rename', Icons.edit_rounded, () => showRename(context, c)),
      if (!s.kidsMode) item('Set number', Icons.pin_outlined, () => showSetNumber(context, c)),
      item('Add to group', Icons.folder_special_outlined, () => showAddToGroup(context, channel: id)),
      item('Add to sports', Icons.sports_soccer_rounded, () => showAddToSport(context, c)),
      if (s.hasForYou) s.inForYou(id) ? item('Remove from For You', Icons.near_me_disabled_rounded, () => s.removeFromForYou(id)) : item('Add to For You', Icons.near_me_rounded, () => s.addToForYou(id)),
      if (c['has_guide'] != 1) item('Fix guide match', Icons.link_rounded, () => fixMatch(context, id)),
      const PopupMenuDivider(height: 8),
      item('Hide channel', Icons.visibility_off_rounded, () {
        s.hideChannel(id);
        tellUndo(context, 'Hidden ${c['label']}', undo: () => s.restoreChannel(id));
      }),
      if (group != null)
        item('Hide group ${c['group_name']}', Icons.folder_off_rounded, () {
          s.hideGroups([group]);
          tellUndo(context, 'Hidden ${c['group_name']}', undo: () => s.restoreGroups([group]));
        }),
    ],
  );
  if (run != null && context.mounted) run();
}

Future<void> showRename(BuildContext context, Row0 c) => showDialog<void>(context: context, builder: (_) => _Rename(c));

class _Rename extends StatefulWidget {
  const _Rename(this.c);
  final Row0 c;
  @override
  State<_Rename> createState() => _RenameState();
}

class _RenameState extends State<_Rename> {
  late final _name = TextEditingController(text: '${widget.c['label']}');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    context.storeOnce.renameChannel(widget.c['id'] as String, _name.text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Rename channel', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TvField(child: TextField(controller: _name, autofocus: true, style: ts(15), onSubmitted: (_) => _save(), decoration: channelField('Channel name'))),
          const SizedBox(height: 10),
          Text('Provider name: ${widget.c['title']}. Leave this empty to go back to it.', style: ts(13, c: Ink0.faint)),
        ],
      ),
    ),
    actions: [
      Action0('Cancel', onTap: () => Navigator.pop(context)),
      Action0('Save', main: true, onTap: _save),
    ],
  );
}

/// Opens the channel menu on right click anywhere inside [child], or on a long
/// press of OK or the menu key when a remote is on it.
class ChannelMenuArea extends StatelessWidget {
  const ChannelMenuArea({super.key, required this.c, required this.child});
  final Row0 c;
  final Widget child;
  @override
  Widget build(BuildContext context) => TvMenu(
    onMenu: () => openChannelMenu(context, c),
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => showChannelMenu(context, c, d.globalPosition),
      child: child,
    ),
  );
}

/// Opens the menu under the widget at [context], for taps that carry no position.
void openChannelMenu(BuildContext context, Row0 c) {
  final box = context.findRenderObject()! as RenderBox;
  // The TV canvas is scaled, so a place on it is measured inside the overlay.
  final over = isTv ? Overlay.of(context, rootOverlay: true).context.findRenderObject() : null;
  showChannelMenu(context, c, box.localToGlobal(box.size.bottomLeft(Offset.zero), ancestor: over));
}

/// The visible way into the channel menu, for keyboards and remotes too.
class MoreButton extends StatelessWidget {
  const MoreButton({super.key, required this.c});
  final Row0 c;
  @override
  Widget build(BuildContext context) => isTv ? const SizedBox.shrink() : Tooltip(
    message: 'Channel options',
    child: Builder(
      builder: (ctx) => Card0(
        onTap: () => openChannelMenu(ctx, c),
        radius: 10,
        color: Colors.transparent,
        pad: const EdgeInsets.all(5),
        child: const Icon(Icons.more_horiz_rounded, size: 19, color: Ink0.dim),
      ),
    ),
  );
}

/// A channel number, shrinking to fit rather than wrapping. Providers reach five
/// digits, and a number you set can reach six.
class ChannelNumber extends StatelessWidget {
  const ChannelNumber(this.number, {super.key, this.width = 44, this.right = false, this.size = 13});
  final int? number;
  final double width;
  final bool right;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
      child: Text('${number ?? ''}', maxLines: 1, style: ts(size, c: Ink0.faint)),
    ),
  );
}

/// Tells channels of different sources apart, once there is more than one.
class SourceBar extends StatelessWidget {
  const SourceBar(this.c, {super.key});
  final Row0 c;
  @override
  Widget build(BuildContext context) => Container(
    width: 3,
    height: 22,
    margin: const EdgeInsets.only(right: 7),
    decoration: ShapeDecoration(color: tintOf(context.accent, 'source ${c['source_id']}', lightness: 0.55), shape: const StadiumBorder()),
  );
}

/// A channel whose past programmes can be played.
class CatchupMark extends StatelessWidget {
  const CatchupMark(this.c, {super.key});
  final Row0 c;
  @override
  Widget build(BuildContext context) => ((c['catchup_days'] as int?) ?? 0) <= 0
      ? const SizedBox.shrink()
      : const Padding(
          padding: EdgeInsets.only(left: 6),
          child: Tooltip(message: 'Past programmes can be played', child: Icon(Icons.history_rounded, size: 14, color: Ink0.dim)),
        );
}

/// Three small bars for how sure the guide link is, with the reason on hover.
class GuideBars extends StatelessWidget {
  const GuideBars(this.c, {super.key});
  final Row0 c;
  @override
  Widget build(BuildContext context) {
    final link = guideLink(how: c['guide_how'] as String?, guideId: c['guide_id'] as String?, listed: c['has_guide'] == 1);
    final on = switch (link.bars) {
      3 => Ink0.good,
      2 => context.accent,
      _ => Ink0.dim,
    };
    return Tooltip(
      message: link.words,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 3,
              height: 5.0 + i * 3,
              margin: const EdgeInsets.only(right: 2),
              decoration: ShapeDecoration(color: i < link.bars ? on : Ink0.line, shape: squircle(1)),
            ),
        ],
      ),
    );
  }
}

/// Hidden channels and groups, each with a way back.
Future<void> showHidden(BuildContext context) => showDialog<void>(
  context: context,
  builder: (d) => Dialog(
    child: SizedBox(
      width: 560,
      height: 560,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Hidden channels', style: ts(24, w: FontWeight.w600)),
            const SizedBox(height: 12),
            Expanded(child: HiddenList(onRestored: () {})),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerRight, child: Action0('Done', onTap: () => Navigator.pop(d))),
          ],
        ),
      ),
    ),
  ),
);

/// One step: tick what you never watch, hide it all with one press. Everything can be restored.
Future<void> showCleanup(BuildContext context) async {
  final s = context.storeOnce;
  final picked = await showDialog<Set<int>>(context: context, builder: (_) => const _Cleanup());
  if (picked == null || picked.isEmpty) return;
  s.hideGroups(picked);
  if (context.mounted) tellUndo(context, picked.length == 1 ? 'Hidden 1 group' : 'Hidden ${picked.length} groups', undo: () => s.restoreGroups(picked));
}

class _Cleanup extends StatefulWidget {
  const _Cleanup();
  @override
  State<_Cleanup> createState() => _CleanupState();
}

class _CleanupState extends State<_Cleanup> {
  static const _tabs = ['Groups', 'Country or language', 'Kind', 'Hidden'];
  late var _groups = context.storeOnce.cleanupGroups();
  final _picked = <int>{};
  var _tab = 0;
  var _text = '';

  int get _channels => _groups.where((g) => _picked.contains(g['id'])).fold(0, (n, g) => n + (g['n'] as int));

  void _flip(Set<int> ids) => setState(() {
    final on = _picked.containsAll(ids);
    on ? _picked.removeAll(ids) : _picked.addAll(ids);
  });

  Widget _groupList() {
    final t = _text.toLowerCase();
    final list = _groups.where((g) => '${g['name']}'.toLowerCase().contains(t)).toList();
    final unseen = {for (final g in _groups) if (g['watched'] == 0) g['id'] as int};
    final seenAny = unseen.length < _groups.length;
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: TvField(child: TextField(style: ts(14.5), decoration: channelField('Find a group'), onChanged: (v) => setState(() => _text = v.trim())))),
            if (seenAny) ...[const SizedBox(width: 10), Tag('Tick all you never watch', icon: Icons.done_all_rounded, onTap: () => setState(() => _picked.addAll(unseen)))],
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemExtent: 56,
            itemCount: list.length,
            itemBuilder: (_, i) {
              final g = list[i];
              final watched = g['watched'] as int;
              return _Pick(
                label: '${g['name']}',
                note: watched > 0 ? 'You watched $watched here' : 'Never watched',
                count: g['n'] as int,
                on: _picked.contains(g['id']),
                onTap: () => _flip({g['id'] as int}),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _bucketList(List<GroupBucket> list, String empty) {
    if (list.isEmpty) return Blank('Nothing to sort', empty);
    return ListView.builder(
      itemExtent: 56,
      itemCount: list.length,
      itemBuilder: (_, i) {
        final b = list[i];
        final names = b.groups.take(3).map((g) => g['name']).join(', ');
        return _Pick(
          label: b.label,
          note: '${b.groups.length} ${b.groups.length == 1 ? 'group' : 'groups'}: $names',
          count: b.channels,
          on: _picked.containsAll(b.ids),
          onTap: () => _flip(b.ids),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_tab) {
      0 => _groupList(),
      1 => _bucketList(bucketGroups(_groups, groupPrefix, minGroups: 2), 'No group names here start with a country or language.'),
      2 => _bucketList(bucketGroups(_groups, groupKind), 'No group names here say what they carry.'),
      _ => HiddenList(onRestored: () => setState(() => _groups = context.storeOnce.cleanupGroups())),
    };
    return Dialog(
      child: SizedBox(
        width: 680,
        height: 640,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Clean up', style: ts(24, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Tick what you never watch and hide it in one go. Everything stays restorable.', style: ts(14.5, c: Ink0.dim)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _tabs.length; i++) Tag(_tabs[i], on: _tab == i, onTap: () => setState(() => _tab = i)),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(child: body),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: Text(_picked.isEmpty ? 'Nothing ticked yet' : '${_picked.length} ${_picked.length == 1 ? 'group' : 'groups'}, $_channels channels', style: ts(14.5, c: Ink0.dim))),
                  Action0('Close', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 10),
                  Action0('Hide', main: true, icon: Icons.visibility_off_rounded, onTap: _picked.isEmpty ? null : () => Navigator.pop(context, _picked)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({required this.label, required this.note, required this.count, required this.on, required this.onTap});
  final String label;
  final String note;
  final int count;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Card0(
      onTap: onTap,
      radius: 12,
      color: on ? Ink0.hover : Ink0.raised,
      pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Row(
        children: [
          Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 21, color: on ? context.accent : Ink0.faint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                Text(note, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
              ],
            ),
          ),
          Text('$count', style: ts(13.5, c: Ink0.dim)),
        ],
      ),
    ),
  );
}

/// Hidden groups first, then hidden channels, which load a page at a time.
class HiddenList extends StatefulWidget {
  const HiddenList({super.key, required this.onRestored});
  final VoidCallback onRestored;
  @override
  State<HiddenList> createState() => _HiddenListState();
}

class _HiddenListState extends State<HiddenList> {
  final _pages = <int, List<Row0>>{};

  Row0? _channel(int i) {
    final page = i ~/ _hiddenPage;
    final rows = _pages[page] ??= context.storeOnce.hiddenChannels(limit: _hiddenPage, offset: page * _hiddenPage);
    final at = i % _hiddenPage;
    return at < rows.length ? rows[at] : null;
  }

  void _did(VoidCallback f) {
    f();
    _pages.clear();
    setState(() {});
    widget.onRestored();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.storeOnce;
    final groups = s.hiddenGroups();
    final count = s.hiddenChannelCount();
    if (groups.isEmpty && count == 0) return const Blank('Nothing hidden', 'Channels and groups you hide land here, ready to restore.');
    return ListView.builder(
      itemExtent: 52,
      itemCount: groups.length + count,
      itemBuilder: (_, i) {
        if (i < groups.length) {
          final g = groups[i];
          return _Restore('${g['name']}', 'Group, ${g['n']} channels', () => _did(() => s.restoreGroups([g['id'] as int])));
        }
        final c = _channel(i - groups.length);
        return c == null ? const SizedBox.shrink() : _Restore('${c['label']}', 'Channel ${c['number'] ?? ''}'.trim(), () => _did(() => s.restoreChannel(c['id'] as String)));
      },
    );
  }
}

class _Restore extends StatelessWidget {
  const _Restore(this.label, this.note, this.onTap);
  final String label;
  final String note;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
            Text(note, style: ts(12.5, c: Ink0.faint)),
          ],
        ),
      ),
      Tag('Restore', onTap: onTap),
    ],
  );
}
