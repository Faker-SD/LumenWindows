import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../core/data/channel_data.dart';
import '../core/data/guide_data.dart';
import '../core/data/key_data.dart';
import '../core/db.dart';
import '../ui/controls.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'channel_dialogs.dart';
import 'channel_menu.dart';
import 'guide_grid.dart';
import 'guide_list.dart';
import 'guide_preview.dart';
import 'guide_tools.dart';
import 'player.dart';

export 'guide_tools.dart' show GuideShiftKeys;

const _perHour = 280.0;
const _headH = 32.0;
const _nameW = 262.0;
const _pageSize = 100;
const guideSizes = {'Compact': 42.0, 'Standard': 54.0, 'Large': 70.0};
const _sizes = guideSizes;

/// Holds the now line a third of the way into the grid while the schedule moves under it.
const guideAnchorPref = 'guide.anchor';
const _anchorEvery = Duration(seconds: 15);

/// Where the grid sits with the now line [nowX] pixels in, a third of the way across.
double anchorOffset(double nowX, double viewport, double most) => (nowX - viewport / 3).clamp(0.0, most);

class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});
  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  final _names = ScrollController();
  final _rows = ScrollController();
  final _keys = FocusNode(debugLabel: 'guide');
  final _bar = FocusNode(debugLabel: 'guide toolbar', canRequestFocus: false, skipTraversal: true);
  final _preview = GlobalKey<GuidePreviewState>();
  late final _across = ScrollController(initialScrollOffset: _nowOffset);
  final _pages = <int, List<Row0>>{};
  final _lanes = <String, List<Row0>>{};
  late int _day = dayStart(nowS());
  int? _shift;
  late ChannelList? _chosen = keptGuideList(context.storeOnce);
  bool _stars = false;
  bool _syncing = false;
  int? _total;
  GuidePick? _pick;
  int _pickRow = 0;
  String _find = '';
  Timer? _typing;
  Timer? _anchor;

  // Scrolling away lets go, and the Now key takes hold again.
  bool _held = true;
  bool get _anchored => _held && context.storeOnce.pref(guideAnchorPref) == '1';

  ChannelView get _view {
    final s = context.storeOnce;
    final v = _chosen?.view ?? const ChannelView();
    return ChannelView(
      group: v.group,
      myGroup: v.myGroup,
      recent: v.recent,
      starred: v.starred || _stars,
      guidedOnly: s.pref(guideNoEmptyPref) == '1',
      starsFirst: !keepsOwnOrder(v) && s.pref(guideStarsFirstPref) == '1',
      filter: _find,
    );
  }

  bool get _list => context.storeOnce.pref('guide.view') == 'list';
  int get _end => dayAfter(_day);
  double _x(int t) => (t - _day) / 3600 * _perHour;

  // Half an hour of what just started stays in view, wherever the day has got to.
  double get _nowOffset => (_x(nowS() - 1800)).clamp(0.0, double.infinity);

  bool get _showPreview => context.storeOnce.pref('guide.preview') != '0';
  String get _size => _sizes.containsKey(context.storeOnce.pref('guide.size')) ? context.storeOnce.pref('guide.size')! : 'Standard';
  double get _rowH => _sizes[_size]!;

  @override
  void initState() {
    super.initState();
    void link(ScrollController a, ScrollController b) => a.addListener(() {
      if (_syncing || !b.hasClients) return;
      _syncing = true;
      b.jumpTo(a.offset);
      _syncing = false;
    });
    link(_names, _rows);
    link(_rows, _names);
    // A remote lands in the grid, on whatever is on now on the first channel.
    if (isTv) WidgetsBinding.instance.addPostFrameCallback((_) => _startOnNow());
    _across.addListener(_letGo);
    _anchor = Timer.periodic(_anchorEvery, (_) => _keepAnchored());
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepAnchored());
  }

  void _letGo() {
    if (_across.hasClients && _across.position.userScrollDirection != ScrollDirection.idle) _held = false;
  }

  void _keepAnchored() {
    if (!mounted || !_anchored || !_across.hasClients) return;
    final now = nowS();
    if (now >= _end) return _goDay(dayStart(now));
    final p = _across.position;
    if (now >= _day) _across.jumpTo(anchorOffset(_x(now), p.viewportDimension, p.maxScrollExtent));
  }

  void _startOnNow() {
    if (!mounted || _pick != null || (_total ?? 0) == 0) return;
    final c = _row(0);
    if (c == null) return;
    final at = _showAt(c, nowS())?['start_at'] as int?;
    _select(0, c, at);
    _keepInView(0, at);
  }

  @override
  void dispose() {
    _names.dispose();
    _rows.dispose();
    _across.dispose();
    _keys.dispose();
    _bar.dispose();
    _typing?.cancel();
    _anchor?.cancel();
    super.dispose();
  }

  // Keeps the now line and listings fresh. Only rows on screen query again.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shift = context.store.guideShift;
    // The chosen programme moved with the rest of the guide, so it stays chosen.
    final pick = _pick;
    if (_shift != null && _shift != shift && pick?.start != null) _pick = GuidePick(pick!.c, pick.start! + (shift - _shift!) * 60);
    _shift = shift;
    // So does one channel's own, and its row has to catch up with it.
    final held = _pick;
    final fresh = held == null ? null : context.storeOnce.channelRow(held.id);
    if (held != null && fresh != null && fresh['shift_s'] != held.c['shift_s']) {
      final by = ((fresh['shift_s'] as int?) ?? 0) - ((held.c['shift_s'] as int?) ?? 0);
      _pick = GuidePick(fresh, held.start == null ? null : held.start! + by);
    }
    _pages.clear();
    _lanes.clear();
    _total = null;
  }

  Row0? _row(int i) {
    final page = i ~/ _pageSize;
    final rows = _pages[page] ??= context.storeOnce.channelPage(_view, limit: _pageSize, offset: page * _pageSize);
    final at = i % _pageSize;
    return at < rows.length ? rows[at] : null;
  }

  List<Row0> _lane(Row0 c) {
    final guide = c['guide_id'] as String?;
    if (guide == null) return const [];
    // Two channels can share listings and still run at different times.
    final shift = (c['shift_s'] as int?) ?? 0;
    return _lanes['$guide|$shift'] ??= context.storeOnce.listings(guide, _day, _end, shiftS: shift);
  }

  void _filter(VoidCallback f) {
    setState(() {
      f();
      _pages.clear();
      _total = null;
      _pickRow = 0;
    });
    if (_names.hasClients) _names.jumpTo(0);
  }

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 160), () => _filter(() => _find = text.trim()));
  }

  void _goDay(int day) => setState(() {
    _day = day;
    _lanes.clear();
  });

  void _goTo(int t) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_across.hasClients) _across.animateTo(_x(t).clamp(0.0, _across.position.maxScrollExtent), duration: const Duration(milliseconds: 300), curve: ease);
    });
  }

  void _goNow() {
    _held = true;
    _goDay(dayStart(nowS()));
    if (context.storeOnce.pref(guideAnchorPref) == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _keepAnchored());
    } else {
      _goTo(nowS() - 1800);
    }
  }

  void _stepDay(int by) {
    final days = context.storeOnce.guideDays(nowS());
    final at = days.indexOf(_day) + by;
    if (at >= 0 && at < days.length) _goDay(days[at]);
  }

  Future<void> _chooseList() async {
    final list = await pickList(context, current: _chosen?.view ?? const ChannelView());
    if (list == null || !mounted) return;
    _filter(() {
      _chosen = keepGuideList(context.storeOnce, list.view.isAll ? null : list);
      _stars = false;
    });
  }

  Row0? _showAt(Row0 c, int t) => _lane(c).where((p) => (p['start_at'] as int) <= t && (p['end_at'] as int) > t).firstOrNull;

  void _select(int row, Row0 c, int? start) {
    _keys.requestFocus();
    setState(() {
      _pick = GuidePick(c, start);
      _pickRow = row;
    });
  }

  void _watch(String id) => (_preview.currentState?.watch(id, within: _chosen?.view) ?? playChannel(context, id, within: _chosen?.view));

  /// Live, unless this programme is over and the provider still keeps it.
  void _watchShow(Row0 c, Row0 p) {
    final start = p['start_at'] as int;
    final end = p['end_at'] as int;
    if (end > nowS() || !context.storeOnce.canCatchUp(c, start)) return _watch(c['id'] as String);
    final go = CatchUp(c['id'] as String, start, end, '${p['title']}');
    _preview.currentState?.fromStart(go) ?? playFromStart(context, go);
  }

  void _watchPick(GuidePick pick) {
    final show = pick.start == null ? null : _lane(pick.c).where((p) => p['start_at'] == pick.start).firstOrNull;
    show == null ? _watch(pick.id) : _watchShow(pick.c, show);
  }

  // A pick from the Up next list stays on the same channel, at a later programme.
  void _selectStart(int start) {
    final p = _pick;
    if (p == null) return;
    final to = dayStart(start);
    if (to != _day) _goDay(to);
    _select(_pickRow, p.c, start);
    _keepInView(_pickRow, start);
  }

  // Clicking a channel name means whatever is on it now.
  void _selectChannel(int row, Row0 c) => _select(row, c, _showAt(c, nowS())?['start_at'] as int?);

  void _keepInView(int row, int? start) {
    if (_rows.hasClients) {
      final p = _rows.position;
      final top = row * _rowH;
      if (top < p.pixels) {
        _rows.jumpTo(top);
      } else if (top + _rowH > p.pixels + p.viewportDimension) {
        _rows.jumpTo((top + _rowH - p.viewportDimension).clamp(0.0, p.maxScrollExtent));
      }
    }
    if (start != null && _across.hasClients) {
      final p = _across.position;
      final x = _x(start);
      if (x < p.pixels || x > p.pixels + p.viewportDimension - 120) _across.animateTo((x - 80).clamp(0.0, p.maxScrollExtent), duration: quick, curve: ease);
    }
  }

  // The grid is one stop for a remote, with a cursor inside it. These are its edges.
  void _toBar() {
    final hit = tvBottomIn(_bar);
    if (hit != null) tvReveal(hit);
  }

  // Past programmes can't be played, so a remote stops at the one on now, and
  // the next press to the left reaches the sidebar without a long walk back.
  bool _atLeftEdge(GuidePick pick) {
    if (_list || pick.start == null) return true;
    final lane = _lane(pick.c);
    final i = lane.indexWhere((p) => p['start_at'] == pick.start);
    if (i <= 0) return true;
    // Unless the provider keeps them. Then they can be played, and are worth reaching.
    if (context.storeOnce.canCatchUp(pick.c, lane[i - 1]['start_at'] as int)) return false;
    final now = nowS();
    return (lane[i]['start_at'] as int) <= now;
  }

  KeyEventResult _onRemote(int across, int down) {
    final pick = _pick;
    if (pick != null && down < 0 && _pickRow == 0) {
      _toBar();
      return KeyEventResult.handled;
    }
    // What has aired can't be played, so Left stops at what is on now.
    if (pick != null && across < 0 && _atLeftEdge(pick)) return KeyEventResult.handled;
    return _list && across > 0 ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _moveBar(DirectionalFocusIntent i) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || tvMove(node, i.direction)) return;
    if (i.direction == TraversalDirection.down) {
      _keys.requestFocus();
      if (_pick == null) _startOnNow();
    } else if (i.direction == TraversalDirection.up) {
      tvNav.toBar?.call();
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    // On a remote the toolbar and details move on their own.
    if (isTv && !_keys.hasPrimaryFocus) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final across = k == LogicalKeyboardKey.arrowLeft ? -1 : (k == LogicalKeyboardKey.arrowRight ? 1 : 0);
    final down = k == LogicalKeyboardKey.arrowUp ? -1 : (k == LogicalKeyboardKey.arrowDown ? 1 : 0);
    if (isTv && (across != 0 || down != 0)) {
      final done = _onRemote(across, down);
      if (done == KeyEventResult.handled) return done;
    }
    if (!isTv && (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter)) {
      final p = _pick;
      if (p == null) return KeyEventResult.ignored;
      _watchPick(p);
      return KeyEventResult.handled;
    }
    if (across == 0 && down == 0) return KeyEventResult.ignored;
    final total = _total ?? 0;
    if (total == 0) return KeyEventResult.ignored;
    final pick = _pick;
    final t = pick?.start ?? nowS();
    if (pick == null || down != 0) {
      final row = pick == null ? 0 : (_pickRow + down).clamp(0, total - 1);
      final c = _row(row);
      if (c == null) return KeyEventResult.handled;
      final at = _showAt(c, t)?['start_at'] as int?;
      _select(row, c, at);
      _keepInView(row, at);
    } else {
      final lane = _lane(pick.c);
      final i = lane.indexWhere((p) => p['start_at'] == pick.start);
      final next = i < 0 ? -1 : i + across;
      if (next >= 0 && next < lane.length) {
        final at = lane[next]['start_at'] as int;
        _select(_pickRow, pick.c, at);
        _keepInView(_pickRow, at);
      }
    }
    return KeyEventResult.handled;
  }

  List<PopupMenuEntry<int>> _jumpItems() => [
    GuideHourGrid(day: _day, today: dayStart(nowS())),
    const PopupMenuDivider(),
    const GuideShiftEntry(),
  ];

  // Only a guide that has been moved says so.
  String get _timeLabel => _shift == null || _shift == 0 ? 'Time' : 'Time ${guideShiftLabel(_shift!)}';

  Widget _jumpMenu() => isTv
      ? Builder(
          builder: (c) => Tag(_timeLabel, icon: Icons.schedule_rounded, onTap: () async {
            final t = await showMenuBelow(c, _jumpItems());
            if (t != null) _goTo(t);
          }),
        )
      : PopupMenuButton<int>(
          tooltip: 'Jump to a time',
          onSelected: _goTo,
          position: PopupMenuPosition.under,
          itemBuilder: (_) => _jumpItems(),
          child: IgnorePointer(child: Tag(_timeLabel, icon: Icons.schedule_rounded)),
        );

  Widget _stepper() {
    final names = _sizes.keys.toList();
    final at = names.indexOf(_size);
    void step(int by) => context.storeOnce.setPref('guide.size', names[(at + by).clamp(0, names.length - 1)]);
    return Container(
      decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: 'Smaller rows', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: at == 0 ? null : () => step(-1), icon: const Icon(Icons.remove_rounded)),
          SizedBox(width: 62, child: Text(_size, textAlign: TextAlign.center, style: ts(13, c: Ink0.dim))),
          IconButton(tooltip: 'Larger rows', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: at == names.length - 1 ? null : () => step(1), icon: const Icon(Icons.add_rounded)),
        ],
      ),
    );
  }

  /// A panel under its button. It stays open, so its switches can all be set.
  Widget _popover(String label, IconData icon, String tip, PopupMenuEntry<void> Function() body) {
    if (isTv) return Builder(builder: (c) => Tag(label, icon: icon, onTap: () => showMenuBelow<void>(c, [body()])));
    return PopupMenuButton<void>(
      tooltip: tip,
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [body()],
      child: IgnorePointer(child: Tag(label, icon: icon)),
    );
  }

  // One line that scrolls with focus, so the channels keep the screen.
  Widget _tvToolbar(int total, List<int> days, int today) {
    final s = context.storeOnce;
    const gap = SizedBox(width: 6);
    return Glass0(
      radius: 16,
      blur: 18,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: OnPlate(
          child: Strip0(
            child: Row(
              children: [
                Picker0<int>(items: {for (final d in days) d: dayLabel(d, today)}, value: _day, onPick: _goDay),
                const SizedBox(width: 12),
                Tag(_chosen?.label ?? 'All channels', icon: Icons.folder_outlined, on: _chosen != null, onTap: _chooseList),
                gap,
                Tag('Starred', icon: Icons.star_outline_rounded, on: _stars, onTap: () => _filter(() => _stars = !_stars)),
                gap,
                Tag('Now', icon: Icons.my_location_rounded, onTap: _goNow),
                gap,
                _jumpMenu(),
                gap,
                _popover('Options', Icons.tune_rounded, 'What the guide lists', () => const GuideOptions()),
                gap,
                Picker0<bool>(items: const {false: 'Grid', true: 'List'}, value: _list, onPick: (v) => s.setPref('guide.view', v ? 'list' : 'grid')),
                gap,
                _stepper(),
                gap,
                _popover('Style', Icons.palette_outlined, 'How the guide looks', () => const GuideLook()),
                gap,
                Tag(_showPreview ? 'Hide preview' : 'Show preview', onTap: () => s.setPref('guide.preview', _showPreview ? '0' : '1')),
                gap,
                SizedBox(
                  width: 190,
                  child: TvField(child: TextField(onChanged: _typed, style: ts(13.5), decoration: const InputDecoration(isDense: true, hintText: 'Find a channel', prefixIcon: Icon(Icons.search_rounded, size: 16), prefixIconConstraints: BoxConstraints(minWidth: 32), contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolbar(int total, List<int> days, int today) {
    final s = context.storeOnce;
    return Glass0(
      radius: 16,
      blur: 18,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: OnPlate(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Strip0(child: Picker0<int>(items: {for (final d in days) d: dayLabel(d, today)}, value: _day, onPick: _goDay)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 190,
                    child: TvField(child: TextField(onChanged: _typed, style: ts(13.5), decoration: const InputDecoration(isDense: true, hintText: 'Find a channel', prefixIcon: Icon(Icons.search_rounded, size: 16), prefixIconConstraints: BoxConstraints(minWidth: 32), contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)))),
                  ),
                  const SizedBox(width: 8),
                  Tag('Now', icon: Icons.my_location_rounded, onTap: _goNow),
                  const SizedBox(width: 6),
                  _jumpMenu(),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Strip0(
                      child: Row(
                        children: [
                          Tag(_chosen?.label ?? 'All channels', icon: Icons.folder_outlined, on: _chosen != null, onTap: _chooseList),
                          const SizedBox(width: 6),
                          Tag('Starred', icon: Icons.star_outline_rounded, on: _stars, onTap: () => _filter(() => _stars = !_stars)),
                          const SizedBox(width: 6),
                          _popover('Options', Icons.tune_rounded, 'What the guide lists', () => const GuideOptions()),
                          const SizedBox(width: 12),
                          Text('$total channels', style: ts(13, c: Ink0.dim)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Picker0<bool>(items: const {false: 'Grid', true: 'List'}, value: _list, onPick: (v) => s.setPref('guide.view', v ? 'list' : 'grid')),
                  const SizedBox(width: 6),
                  _stepper(),
                  const SizedBox(width: 6),
                  _popover('Style', Icons.palette_outlined, 'How the guide looks', () => const GuideLook()),
                  const SizedBox(width: 6),
                  Tag(_showPreview ? 'Hide preview' : 'Show preview', onTap: () => s.setPref('guide.preview', _showPreview ? '0' : '1')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    // A group that was deleted or hidden leaves nothing to show.
    final v = _chosen?.view;
    if (v != null && !guideListThere(s, v)) _chosen = null;
    final total = _total ??= s.channelTotal(_view);
    if (total == 0 && _chosen == null && !_stars && s.pref(guideNoEmptyPref) != '1' && _find.isEmpty) return const Blank('No channels yet', 'Add a source in Settings and the guide fills in here.');
    final now = nowS();
    final days = s.guideDays(now);
    final today = dayStart(now);
    final bar = isTv ? _tvToolbar(total, days, today) : _toolbar(total, days, today);
    final guide = Focus(
      focusNode: _keys,
      onKeyEvent: _onKey,
      skipTraversal: isTv,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_showPreview) ...[GuidePreview(key: _preview, pick: _pick, onStart: _selectStart), const SizedBox(height: 10)],
            if (isTv)
              Actions(
                actions: {DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: (i) {
                  _moveBar(i);
                  return null;
                })},
                child: Focus(focusNode: _bar, child: bar),
              )
            else
              bar,
            const SizedBox(height: 10),
            Expanded(
              child: Glass0(
                radius: 18,
                blur: 18,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                  // A remote has one stop here, and the cursor does the rest.
                  child: ExcludeFocus(
                    excluding: isTv,
                    child: total == 0 ? const Blank('No channels match', 'Change the filters above to see more of the guide.') : (_list ? _listView(total) : _grid(total, now)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!isTv) return CallbackShortcuts(bindings: keyBindings(s.keys, {Cmd.dayBack: () => _stepDay(-1), Cmd.dayNext: () => _stepDay(1), Cmd.guideNow: _goNow}), child: guide);
    final p = _pick;
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          if (_keys.hasPrimaryFocus && p != null) _watchPick(p);
          return null;
        }),
      },
      child: TvMenu(
        onMenu: () {
          if (_keys.hasPrimaryFocus && p != null) openChannelMenu(context, p.c);
        },
        child: guide,
      ),
    );
  }

  GuideStyle get _look {
    final s = context.storeOnce;
    return GuideStyle(s, sources: s.sql('SELECT count(*) n FROM source').first['n'] as int);
  }

  Widget _listView(int total) {
    final look = _look;
    final pick = _pick;
    return ListView.builder(
      controller: _rows,
      itemExtent: 58,
      itemCount: total,
      itemBuilder: (_, i) {
        final c = _row(i);
        if (c == null) return const SizedBox.shrink();
        return GuideListRow(c, look: look, on: pick?.id == c['id'], onTap: () => _selectChannel(i, c), onWatch: () => _watch(c['id'] as String));
      },
    );
  }

  Widget _grid(int total, int now) {
    final width = _x(_end);
    final rowH = _rowH;
    final calm = ScrollConfiguration.of(context).copyWith(scrollbars: false);
    final pick = _pick;
    final look = _look;
    return Row(
      children: [
        SizedBox(
          width: _nameW,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: _headH,
                child: Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 8), child: GuideClock(_day))),
              ),
              const Divider(),
              Expanded(
                child: Scrollbar(
                  controller: _names,
                  child: ScrollConfiguration(
                    behavior: calm,
                    child: ListView.builder(
                      controller: _names,
                      itemExtent: rowH,
                      itemCount: total,
                      itemBuilder: (_, i) {
                        final c = _row(i);
                        return c == null ? const SizedBox.shrink() : GuideName(c, look: look, on: pick?.id == c['id'], onTap: () => _selectChannel(i, c), large: rowH > 50);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Scrollbar(
            controller: _across,
            thumbVisibility: true,
            child: ScrollConfiguration(
              behavior: calm,
              child: SingleChildScrollView(
                controller: _across,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          SizedBox(height: _headH, child: GuideHours(from: _day, to: _end, now: now, x: _x)),
                          const Divider(),
                          Expanded(
                            child: ListView.builder(
                              controller: _rows,
                              itemExtent: rowH,
                              itemCount: total,
                              itemBuilder: (_, i) {
                                final c = _row(i);
                                if (c == null) return const SizedBox.shrink();
                                return GuideLane(c: c, shows: _lane(c), look: look, end: _end, x: _x, across: _across, picked: pick?.id == c['id'] ? pick?.start : null, onPick: (st) => _select(i, c, st), onWatch: (p) => _watchShow(c, p), large: rowH > 60);
                              },
                            ),
                          ),
                        ],
                      ),
                      if (now >= _day && now < _end) ...[
                        Positioned(left: _x(now), top: _headH - 4, bottom: 0, child: const IgnorePointer(child: GuideNowLine())),
                        Positioned(left: _x(now) - GuideNowPill.width / 2, top: 5, child: IgnorePointer(child: GuideNowPill(now))),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
