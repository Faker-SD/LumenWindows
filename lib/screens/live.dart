import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/data/channel_data.dart';
import '../core/data/settings_data.dart' show SettingsData;
import '../core/data/sports_data.dart' show SportsData;
import '../core/data/explore_data.dart' show Country, ExploreData, foldGroups, foldWhere;
import '../core/data/for_you_data.dart';
import '../core/data/live_sections_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'for_you_list.dart';
import 'for_you_setup.dart' show offerForYouSetup;
import 'live_edit.dart';
import 'live_preview.dart';
import 'live_side.dart';
import 'live_tile.dart';
import 'live_top.dart';
import 'player.dart';
export 'live_side.dart' show pressedAgain;

const _pageSize = 200;
const _gap = 12.0;
double get _rowH => (isTv ? 56.0 : 70.0) * rowScale;
const _digitWait = Duration(milliseconds: 1300);
const _maxDigits = 6;

// Moving down a long list should not open a stream per row.
const _settle = Duration(milliseconds: 700);

const _tightBelow = 1100.0;

// Under this the groups give up width too.
const _narrowBelow = 880.0;

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, this.starred = false});

  /// Opens on Starred, for Home's Favorites section.
  final bool starred;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  final _scroll = ScrollController();
  final _filter = TextEditingController();
  // Searches every channel from inside any list; clearing it goes back to [_before].
  final _everywhere = TextEditingController();
  ChannelView? _before;
  final _pages = <int, List<Row0>>{};
  late ChannelView _view = ChannelView(starred: widget.starred);
  Row0? _sel;
  int? _total;
  // The parts of a group split by marking channels, and the ones folded away.
  (ChannelView, String?, LiveSections?)? _parts;
  // Folded parts, kept for next time by their marking channel.
  static const _shutPref = 'live.parts_shut';
  late final _shut = {...?context.storeOnce.pref(_shutPref)?.split('\n').where((k) => k.isNotEmpty)};
  void _keepShut() => context.storeOnce.keepQuiet(_shutPref, _shut.join('\n'));
  LiveSide? _side;
  String? _rankSeen;
  bool _editing = false;
  Timer? _typing;
  ModalRoute<Object?>? _page;
  ModalRoute<Object?>? _shell;

  // What the remote or keyboard has entered so far, or why it found nothing.
  String _digits = '';
  String? _note;
  Timer? _digitTimer;

  // On a remote, focus picks the channel, OK watches it, and a jump lands focus on it.
  final _landing = FocusNode(debugLabel: 'live jump');
  String? _landOn;
  Timer? _dwell;
  Future<void> Function(String id)? _preview;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    // A profile that has never seen the For You setup gets it here, once.
    offerForYouSetup(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? context.storeOnce.ensureForYou() : null);
    liveAgain.addListener(_allChannels);
    liveOpenCountry.addListener(_country);
    WidgetsBinding.instance.addPostFrameCallback((_) => _country());
  }

  /// Home's Browse by Country: that country's channels, as a press on its fold shows them (the owner, 2026-12-22).
  void _country() {
    final code = liveOpenCountry.value;
    if (!mounted || code == null) return;
    // let go a frame later: the top bar's own first pick (the first country) waits for it
    WidgetsBinding.instance.addPostFrameCallback((_) => liveOpenCountry.value = null);
    final s = context.storeOnce, groups = s.categories('live');
    s.rankGroups(groups);
    for (final (f, mine) in foldGroups(groups)) {
      if (f?.country?.code == code) return _show(ChannelView(where: foldWhere(f!, mine)));
    }
  }

  void _allChannels() {
    if (!mounted) return;
    _filter.clear();
    _everywhere.clear();
    _before = null;
    _typing?.cancel();
    _show(ChannelView());
  }

  void _searchAll(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 160), () {
      final t = text.trim();
      if (t.isEmpty) {
        final back = _before ?? const ChannelView();
        _before = null;
        return _show(back);
      }
      // Kept without its filter, since the field showing it is cleared here.
      _before ??= _view.withFilter('');
      _filter.clear();
      _show(ChannelView(filter: t));
    });
  }

  // Picking from the sidebar ends a search of every channel.
  void _pick(ChannelView v) {
    if (_before != null || _everywhere.text.isNotEmpty) {
      _everywhere.clear();
      _before = null;
      return _show(v);
    }
    // The filter goes along only as the field shows it, never one left behind unseen.
    _show(v.withFilter(_filter.text.trim()));
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    liveAgain.removeListener(_allChannels);
    liveOpenCountry.removeListener(_country);
    _typing?.cancel();
    _digitTimer?.cancel();
    _dwell?.cancel();
    _landing.dispose();
    _scroll.dispose();
    _filter.dispose();
    _everywhere.dispose();
    super.dispose();
  }

  // The store moved, so anything held here may be stale. Only what is on screen reloads.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.store;
    _page = ModalRoute.of(context);
    _shell = ModalRoute.of(Navigator.of(context).context);
    _pages.clear();
    _total = null;
    _parts = null;
    _side = null;
  }

  // Kept for the list and the order of groups, which moves the parts of All channels.
  LiveSections? get _sec {
    final s = context.storeOnce;
    final p = _parts;
    if (p != null && p.$1 == _view && p.$2 == s.rankedOrder) return p.$3;
    return (_parts = (_view, s.rankedOrder, s.sectionsOf(_view))).$3;
  }

  // The [i]th row that shows, past any folded part.
  Row0? _row(int i) => _rowAt(_sec?.at(i, _shut) ?? i);

  Row0? _rowAt(int i) {
    final page = i ~/ _pageSize;
    final rows = _pages[page] ??= context.storeOnce.channelPage(_view, limit: _pageSize, offset: page * _pageSize);
    final at = i % _pageSize;
    return at < rows.length ? rows[at] : null;
  }

  void _show(ChannelView v, {bool top = true}) {
    setState(() {
      _view = v;
      _pages.clear();
      _total = null;
    });
    if (top && _scroll.hasClients) _scroll.jumpTo(0);
  }

  void _setFilter(String text) {
    _typing?.cancel();
    // Filtering this list leaves the search of every channel.
    if (_before != null) {
      _everywhere.clear();
      _before = null;
    }
    _typing = Timer(const Duration(milliseconds: 160), () => _show(_view.withFilter(text.trim())));
  }

  // Nothing on this page may take digits while a dialog, the player or a text field has them.
  bool get _listening {
    if (!mounted || !(_page?.isCurrent ?? true) || !(_shell?.isCurrent ?? true)) return false;
    return FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  int? _digitOf(LogicalKeyboardKey k) {
    final top = k.keyId - LogicalKeyboardKey.digit0.keyId;
    if (top >= 0 && top <= 9) return top;
    final pad = k.keyId - LogicalKeyboardKey.numpad0.keyId;
    return pad >= 0 && pad <= 9 ? pad : null;
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !_listening) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) return false;
    final d = _digitOf(e.logicalKey);
    if (d != null) {
      _enter('$_digits$d');
      return true;
    }
    if (_digits.isEmpty) return false;
    if (isOk(e.logicalKey)) {
      _commit();
    } else if (isBack(e.logicalKey)) {
      _enter('', wait: false);
    } else if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _enter(_digits.substring(0, _digits.length - 1), wait: _digits.length > 1);
    } else {
      return false;
    }
    return true;
  }

  void _enter(String digits, {bool wait = true}) {
    _digitTimer?.cancel();
    setState(() {
      _digits = digits;
      _note = null;
    });
    if (digits.length >= _maxDigits) {
      _commit();
    } else if (wait) {
      _digitTimer = Timer(_digitWait, _commit);
    }
  }

  void _commit() {
    _digitTimer?.cancel();
    if (!mounted || _digits.isEmpty) return;
    final number = int.parse(_digits);
    final s = context.storeOnce;
    var view = _view;
    var hit = s.channelJump(number, view);
    if (hit == null) {
      view = const ChannelView();
      hit = s.channelJump(number, view);
      if (hit != null) _filter.clear();
    }
    if (hit == null) {
      setState(() {
        _digits = '';
        _note = 'No channel $number';
      });
      _digitTimer = Timer(_digitWait, () {
        if (mounted) setState(() => _note = null);
      });
      return;
    }
    _sel = s.channelRow(hit.id);
    _digits = '';
    _show(view, top: false);
    // A number in a folded part opens that part, so its row is there to land on.
    final sec = _editing ? null : _sec;
    if (sec != null && sec.shown(hit.index, _shut) == null) {
      _shut.remove(sec.partOf(hit.index)?.id);
      _keepShut();
    }
    final index = sec?.shown(hit.index, _shut) ?? hit.index;
    _landOn = isTv && !_editing ? hit.id : null;
    final rowH = _editing ? editRowH : _rowH;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      _scroll.jumpTo(((index - 2) * rowH).clamp(0.0, p.maxScrollExtent));
      if (!isTv || _editing) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _landing.requestFocus();
      });
    });
  }

  void _focused(Row0 c, bool on) {
    _dwell?.cancel();
    if (!on) return;
    _dwell = Timer(_settle, () {
      if (mounted) setState(() => _sel = c);
    });
  }

  void _press(Row0 c) {
    if (!isTv) return setState(() => _sel = c);
    _dwell?.cancel();
    final id = c['id'] as String;
    final go = _preview;
    go == null ? playChannel(context, id, within: _view) : go(id);
  }

  // A channel whose preview does not play moves the pick to the next one in
  // the list, so a run of dead channels passes by itself. The list stays where
  // it is, so you can keep looking further down while it tries.
  void _skip() {
    final id = _sel?['id'];
    final total = _sec?.count(_shut) ?? _total ?? 0;
    for (var i = 0; i + 1 < total; i++) {
      if (_row(i)?['id'] != id) continue;
      // Past a block's heading to the next channel.
      for (var j = i + 1; j < total && j < i + 3; j++) {
        final next = _row(j);
        if (next == null) continue;
        if (mounted) setState(() => _sel = next);
        return;
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (_sel != null && !s.isVisible(_sel!['id'] as String)) _sel = null;
    final side = _side ??= LiveSide(s);
    // Groups moved: the pages read in the old order go.
    if (s.rankedOrder != _rankSeen) {
      _rankSeen = s.rankedOrder;
      _pages.clear();
    }
    // Hiding the group on screen would otherwise leave an empty list with nothing selected.
    final forYou = _view.myGroup == forYouGroup && side.forYou != null;
    if ((_view.group != null && !side.groups.any((g) => g['id'] == _view.group)) || (_view.myGroup != null && !forYou && !side.mine.any((g) => g['id'] == _view.myGroup))) {
      _view = ChannelView(filter: _filter.text.trim());
      _pages.clear();
      _total = null;
    }
    final all = _total ??= s.channelTotal(_view);
    final sec = _editing ? null : _sec;
    final total = sec?.count(_shut) ?? all;
    // Too narrow for a preview beside the list, so a press opens the channel.
    final tight = MediaQuery.sizeOf(context).width < _tightBelow;
    final topBar = !isTv && s.pref(livePrefTop) != 'side';
    Widget tile(Row0 c, {bool guess = false, Country? country}) => LiveChannelTile(c, country: country, selected: _sel?['id'] == c['id'], sourceBar: side.sources > 1, onTap: () => tight ? playChannel(context, c['id'] as String, within: _view) : _press(c), onFocus: isTv && !guess ? (on) => _focused(c, on) : null, focusNode: _landOn == c['id'] ? _landing : null);
    return Padding(
      padding: EdgeInsets.fromLTRB(28, isTv ? 0 : 8, 28, isTv ? 6 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // On a TV the bar already says where you are.
          if (!isTv) ...[
            Row(
              children: [
                Text('Live', style: titleStyle),
                const Spacer(),
                if (!tight) Text('Type a number to jump', style: ts(13, c: Ink0.faint)),
                const SizedBox(width: 14),
                // Live TV's own Multi: channels side by side, each found by name or by a game on now (the owner, 2026-12-21)
                Tag('Multi', icon: Icons.grid_view_rounded, onTap: () => context.go('/multiview')),
                const SizedBox(width: 8),
                // the phone's layout at the top, or the column at the left (the owner, 2026-12-21)
                Tag(topBar ? 'Countries at the left' : 'Countries at the top', icon: topBar ? Icons.view_sidebar_rounded : Icons.view_day_rounded,
                    onTap: () => setState(() => s.setPref(livePrefTop, topBar ? 'side' : 'top'))),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (topBar) LiveTopBar(side: side, view: _view, onPick: _pick, onCustomized: () => setState(() => _side = null)),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!topBar) ...[
                  LiveSidebar(width: isTv ? 224 : (MediaQuery.sizeOf(context).width < _narrowBelow ? 176 : 232), side: side, view: _view, onPick: _pick),
                  const SizedBox(width: _gap),
                ],
                Expanded(
                  flex: isTv ? 6 : 5,
                  child: Pane0(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                          child: Row(
                            children: [
                              Expanded(flex: 2, child: Text('$total channels', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w600))),
                              // Beside the list it changes, and it stays while editing so a remote keeps its place. A Kids profile can't edit.
                              if (!side.kids) ...[
                                const SizedBox(width: 12),
                                Tag(_editing ? 'Done editing' : 'Edit channels', on: _editing, icon: _editing ? Icons.check_rounded : Icons.edit_rounded, onTap: () => setState(() => _editing = !_editing)),
                              ],
                              const SizedBox(width: 12),
                              // Gives up width before the row would spill over.
                              for (final (field, hint, on) in [(_filter, 'Filter this list', _setFilter), (_everywhere, 'Filter all channels', _searchAll)]) ...[
                                if (field == _everywhere) const SizedBox(width: 8),
                                Flexible(
                                  flex: 3,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: tight ? 140 : 190),
                                    child: TvField(
                                      child: TextField(
                                        controller: field,
                                        onChanged: on,
                                        style: ts(14),
                                        decoration: InputDecoration(isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 8), prefixIcon: Icon(field == _everywhere ? Icons.travel_explore_rounded : Icons.search_rounded, size: 17), prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 32), hintText: hint),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              if (_editing)
                                ChannelEditor(view: _view, total: all, rowAt: _rowAt, scroll: _scroll, onDone: () => setState(() => _editing = false))
                              else if (forYou && _view.filter.isEmpty)
                                TvStart(child: ForYouList(total: total, rowAt: _row, tile: (c, {guess = false}) => SizedBox(height: _rowH, child: tile(c, guess: guess)), scroll: _scroll))
                              else if (total == 0)
                                // no list at all, or switched off: what to do, not "Nothing here" (the owner, 2026-12-21)
                                context.store.sourceList().isEmpty
                                    ? const Blank('No TV list yet', 'Add one in Settings, Sources: an M3U link or your provider\'s login.')
                                    : context.store.listsOff
                                    ? const Blank('Your lists are switched off', 'Turn on Use my lists in Settings, Sources.')
                                    : const Blank('Nothing here', 'Try another group, or clear the filter.')
                              else
                                TvStart(
                                  child: ListView.builder(
                                    controller: _scroll,
                                    padding: tvListPad.add(const EdgeInsets.symmetric(horizontal: 8)),
                                    itemExtent: _rowH,
                                    itemCount: total,
                                    itemBuilder: (_, i) {
                                      final at = sec?.at(i, _shut) ?? i;
                                      final c = _rowAt(at);
                                      if (c == null) return const SizedBox.shrink();
                                      if (sec?.markAt(at) case final part?) {
                                        final open = !_shut.contains(part.id);
                                        return LiveSectionRow(c, part, open: open, onTap: () {
                                          setState(() => open ? _shut.add(part.id) : _shut.remove(part.id));
                                          _keepShut();
                                        });
                                      }
                                      return tile(c, country: sec?.partOf(at)?.country);
                                    },
                                  ),
                                ),
                              if (_digits.isNotEmpty || _note != null) Positioned(top: 10, right: 16, child: LiveDigitBadge(_digits, _note)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!tight) const SizedBox(width: _gap),
                if (!tight)
                  Expanded(
                    flex: isTv ? 3 : 5,
                    child: Align(
                      alignment: Alignment.topCenter,
                      // As tall as what it holds on a TV, rather than a tall empty panel.
                      child: Pane0(pad: const EdgeInsets.all(12), child: _sel == null ? (isTv ? const SizedBox(height: 180, child: Blank('Pick a channel', 'Its details show here.')) : const SizedBox(height: double.infinity, child: Blank('Pick a channel', 'A silent preview plays here before you commit.'))) : LivePreview(key: ValueKey(_sel!['id']), c: _sel!, within: _view, onReady: (go) => _preview = go, onFailed: _skip, onReturn: (id) => setState(() => _sel = context.storeOnce.channelRow(id) ?? _sel))),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
