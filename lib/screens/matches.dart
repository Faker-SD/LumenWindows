import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/brain/guide_match.dart' show channelCountry, guideSure;
import '../core/data/channel_data.dart';
import '../core/data/guide_data.dart';
import '../core/data/guide_review.dart';
import '../core/data/source_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'channel_menu.dart';
import 'guide_picker.dart';
import 'source_guide.dart' show SourceShiftKeys;
import 'source_page.dart' show askFirst;

const _pageSize = 40;
const _rowH = 46.0;
const _tabs = {
  MatchFilter.unmatched: 'Unmatched',
  MatchFilter.suggestions: 'Suggestions',
  MatchFilter.low: 'Low confidence',
  MatchFilter.hand: 'Set by hand',
  MatchFilter.noGuide: 'No guide needed',
  MatchFilter.all: 'All',
};

/// Where a wrong or missing guide link gets fixed. Each row says what the link
/// is, what would fix it and what is on, and nothing changes until you press a
/// button. Counts and pages are read on another isolate, so a big library keeps
/// the screen smooth while they land.
class MatchesScreen extends StatefulWidget {
  const MatchesScreen({super.key});
  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

// Suggestions worked out before this way of scoring are worked out again.
const _hintsPref = 'guide.hints';
const _hintsMade = '2';

class _MatchesScreenState extends State<MatchesScreen> {
  final _pages = <int, List<Row0>>{};
  final _waiting = <int>{};
  var _filter = MatchFilter.unmatched;
  var _text = '';
  int? _source;
  String? _focusId;
  MatchCounts? _counts;
  int? _found;
  int _run = 0;
  int _minScore = acceptScores[1];
  bool _hinting = false;
  bool _accepting = false;
  bool _matching = false;
  Future<GuideIndex>? _index;
  ({String words, VoidCallback undo})? _done;
  Timer? _typing;
  Timer? _settle;

  ChannelView get _view => ChannelView(where: '${matchClause(_filter)}${_source == null ? '' : ' AND i.source_id = $_source'}', filter: _text, caredFirst: true);

  @override
  void initState() {
    super.initState();
    final query = GoRouter.maybeOf(context)?.routeInformationProvider.value.uri.queryParameters;
    _focusId = query?['focus'];
    _source = int.tryParse(query?['source'] ?? '');
    final s = context.storeOnce;
    if ((!s.hasGuideHints || s.pref(_hintsPref) != _hintsMade) && s.hasGuideNames) {
      // Nothing has worked these out yet, or they came from an older way of scoring.
      _hinting = true;
      rebuildGuideHintsAway(s.dbPath).catchError((Object _) {}).whenComplete(() {
        if (!mounted) return;
        s.setPref(_hintsPref, _hintsMade);
        setState(() => _hinting = false);
        _reload();
      });
    }
    _reload();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _settle?.cancel();
    super.dispose();
  }

  // The store speaks up often, so a burst of changes reads once.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.store;
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 60), _reload);
  }

  /// Reads the counts and whatever pages are in view. What is on screen stays
  /// until the new numbers land, so nothing flickers.
  void _reload() {
    if (!mounted) return;
    final run = ++_run;
    final s = context.storeOnce;
    matchCountsAway(s.dbPath, sourceId: _source).then((c) {
      if (mounted && run == _run) setState(() => _counts = c);
    }).catchError((Object _) {});
    if (_text.isNotEmpty) {
      channelTotalAway(s.dbPath, _view).then((n) {
        if (mounted && run == _run) setState(() => _found = n);
      }).catchError((Object _) {});
    }
    _waiting.clear();
    for (final page in _pages.keys.toList()) {
      _load(page, run);
    }
    if (_pages.isEmpty) _load(0, run);
  }

  void _load(int page, int run) {
    if (!_waiting.add(page)) return;
    final s = context.storeOnce;
    channelIdsAway(s.dbPath, _view, limit: _pageSize, offset: page * _pageSize).then((ids) {
      if (!mounted || run != _run) return;
      _waiting.remove(page);
      final rows = s.channelRows(ids);
      final hints = s.hintsFor(rows);
      setState(() => _pages[page] = [for (final r in rows) {...r, 'hint': hints[r['id']]}]);
    }).catchError((Object _) {
      _waiting.remove(page);
    });
  }

  Row0? _row(int i) {
    final page = i ~/ _pageSize;
    final rows = _pages[page];
    if (rows == null) {
      // Not during the build: the answer calls setState.
      final run = _run;
      Future.microtask(() {
        if (mounted && run == _run) _load(page, run);
      });
      return null;
    }
    final at = i % _pageSize;
    return at < rows.length ? rows[at] : null;
  }

  void _show(VoidCallback f) {
    setState(() {
      f();
      _pages.clear();
      _found = null;
    });
    _reload();
  }

  void _find(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 160), () => _show(() => _text = text.trim()));
  }

  void _offer(String words, VoidCallback undo) => setState(() => _done = (words: words, undo: undo));

  /// A cleared link can be put back, because a misclick shouldn't cost a working guide.
  void _clear(Row0 c) {
    final s = context.storeOnce;
    final (id, guide, how) = (c['id'] as String, c['guide_id'] as String?, c['guide_how'] as String?);
    s.clearGuideLink(id);
    _offer('Cleared the guide link for ${c['label']}.', () => s.setGuideLink(id, guide, how));
  }

  Future<void> _pick(Row0 c) async {
    final s = context.storeOnce;
    final index = await (_index ??= loadGuideIndex(s.dbPath)).catchError((Object _) => GuideIndex(const []));
    if (!mounted) return;
    final hits = index.suggest((c['feed'] as String?) ?? '', except: c['guide_id'] as String?, country: channelCountry(s.sql('SELECT name FROM category WHERE id = ?', [c['category_id']]).firstOrNull?['name'] as String?, c['name'] as String?), plus: '${c['title'] ?? ''}'.contains('+'));
    final guide = await showDialog<String>(context: context, builder: (_) => GuidePicker(c: c, hits: hits));
    if (guide != null) s.linkGuideTo(c['id'] as String, guide);
  }

  // Every link Vesper is sure of, in one press. Undo puts all of it back.
  Future<void> _matchAll() async {
    final s = context.storeOnce;
    setState(() => _matching = true);
    final done = await s.matchAllGuides(sourceId: _source).catchError((Object _) => <AcceptedLink>[]);
    if (!mounted) return;
    setState(() => _matching = false);
    final linked = done.where((d) => d.next != null).length;
    final off = done.length - linked;
    final words = done.isEmpty
        ? 'Everything Vesper is sure of is already matched.'
        : 'Matched ${manyText(linked)} ${linked == 1 ? 'channel' : 'channels'}${off == 0 ? '' : ', and took ${manyText(off)} wrong ${off == 1 ? 'guess' : 'guesses'} off'}.';
    _offer(words, () => s.undoSuggestions(done));
  }

  Future<void> _acceptAll(int n) async {
    final s = context.storeOnce;
    final min = _minScore;
    final ok = await askFirst(
      context,
      'Accept ${manyText(n)} ${n == 1 ? 'suggestion' : 'suggestions'}?',
      'Each channel at $min or higher links to its suggested guide, as if you had pressed Accept on it. You can undo this right after.',
      'Accept all',
    );
    if (!ok || !mounted) return;
    setState(() => _accepting = true);
    final done = await s.acceptSuggestions(min, sourceId: _source);
    if (!mounted) return;
    setState(() => _accepting = false);
    _offer('Accepted ${manyText(done.length)} ${done.length == 1 ? 'suggestion' : 'suggestions'}.', () => s.undoSuggestions(done));
  }

  Widget _accepted(MatchCounts c) {
    final n = c.atScore[_minScore] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Accept everything scoring at least', style: ts(14, c: Ink0.dim)),
          for (final score in acceptScores) Tag('$score', on: _minScore == score, onTap: () => setState(() => _minScore = score)),
          Action0(_accepting ? 'Accepting' : 'Accept ${manyText(n)}', onTap: n == 0 || _accepting ? null : () => _acceptAll(n)),
        ],
      ),
    );
  }

  Widget _note() {
    final done = _done!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card0(
        radius: 12,
        pad: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(
          children: [
            Expanded(child: Text(done.words, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
            Action0('Undo', onTap: () {
              setState(() => _done = null);
              done.undo();
            }),
            const SizedBox(width: 4),
            IconButton(tooltip: 'Dismiss', iconSize: 17, onPressed: () => setState(() => _done = null), icon: const Icon(Icons.close_rounded)),
          ],
        ),
      ),
    );
  }

  Widget _header(List<Row0> sources) {
    final only = sources.length == 1 ? sources.first['id'] as int : null;
    final shown = _source ?? only;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Text('Review matches', maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle)),
        Tooltip(
          message: 'Links every channel whose name matches a guide in its own country, and takes off guesses that turned out wrong. Undo puts it all back.',
          child: Action0(_matching ? 'Matching' : 'Match all${(_counts?.atScore[guideSure] ?? 0) == 0 ? '' : '  ${manyText(_counts!.atScore[guideSure]!)}'}', main: true, icon: Icons.auto_fix_high_rounded, onTap: _matching ? null : _matchAll),
        ),
        const SizedBox(width: 14),
        if (sources.length > 1) ...[
          Flexible(
            child: Strip0(
              child: Picker0<int>(
                items: {0: 'All sources', for (final r in sources) r['id'] as int: '${r['name']}'},
                value: _source ?? 0,
                onPick: (id) => _show(() => _source = id == 0 ? null : id),
              ),
            ),
          ),
          const SizedBox(width: 14),
        ],
        if (shown != null) ...[Text('Guide time for this source', style: ts(14, c: Ink0.dim)), const SizedBox(width: 10), SourceShiftKeys(shown)],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final c = _counts;
    final sources = s.sourceNames();
    if (sources.isEmpty || c?.total == 0 && _source == null) return const Blank('No channels yet', 'Add a source in Settings and match review fills in here.');
    final total = _text.isEmpty ? c?.of(_filter) : _found;
    final focused = _focusId == null ? null : s.channelRow(_focusId!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(sources),
          const SizedBox(height: 8),
          if (c != null) _Headline(c, hinting: _hinting),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in _tabs.entries) Tag('${e.value} ${c == null ? '' : manyText(c.of(e.key))}'.trim(), on: _filter == e.key, onTap: () => _show(() => _filter = e.key)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 220,
                child: TvField(
                  child: TextField(
                    onChanged: _find,
                    style: ts(14.5),
                    decoration: InputDecoration(isDense: true, hintText: 'Find a channel', filled: true, fillColor: Ink0.panel, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_done != null) _note(),
          if (_filter == MatchFilter.suggestions && c != null && c.suggestions > 0) _accepted(c),
          if (focused != null) ...[SizedBox(height: _rowH, child: _line(focused)), const Divider(height: 10)],
          Expanded(
            child: total == null
                ? const SizedBox.shrink()
                : total == 0
                ? Blank(_filter == MatchFilter.all ? 'Nothing here' : 'All clear', 'No channels in this list. Starred and recently watched channels always come first here.')
                : ListView.builder(
                    itemExtent: _rowH,
                    itemCount: total,
                    padding: tvListPad,
                    itemBuilder: (_, i) {
                      final r = _row(i);
                      return r == null ? const SizedBox.shrink() : _line(r);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _line(Row0 c) => _Line(c: c, onPick: () => _pick(c), onClear: () => _clear(c));
}

class _Headline extends StatelessWidget {
  const _Headline(this.c, {required this.hinting});
  final MatchCounts c;
  final bool hinting;
  @override
  Widget build(BuildContext context) {
    final extra = hinting ? 'Looking for suggestions.' : '${manyText(c.suggestions)} with a suggestion.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(manyText(c.matched), style: ts(26, w: FontWeight.w600)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'of ${manyText(c.needing)} channels that need a guide are matched. ${manyText(c.noGuide)} events, 24/7 and radio channels need none.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ts(14, c: Ink0.dim),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Bar0(c.needing == 0 ? 0 : c.matched / c.needing, color: Ink0.good),
        const SizedBox(height: 6),
        Text('$extra ${manyText(c.hand)} set by hand. A match you set or lock here stays through every refresh.', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.faint)),
      ],
    );
  }
}

/// One channel on one line. The buttons sit in fixed columns, so a remote moving
/// down the list stays on the same action.
class _Line extends StatelessWidget {
  const _Line({required this.c, required this.onPick, required this.onClear});
  final Row0 c;
  final VoidCallback onPick;
  final VoidCallback onClear;

  static const _numberW = 46.0;
  static const _statusW = 112.0;
  static const _acceptW = 74.0;
  static const _pickW = 58.0;
  static const _clearW = 60.0;
  static const _lockW = 68.0;

  @override
  Widget build(BuildContext context) {
    final s = context.storeOnce;
    final id = c['id'] as String;
    final guide = c['guide_id'] as String?;
    final how = c['guide_how'] as String?;
    final listed = c['has_guide'] == 1;
    final noGuide = c['no_guide'] == 1;
    final link = guideLink(how: how, guideId: guide, listed: listed);
    final hint = how == 'manual' || link.bars >= 2 || (noGuide && guide == null) ? null : c['hint'] as Row0?;
    final hintGuide = hint?['guide_id'] as String?;
    final showing = hintGuide == null ? null : s.onNowTitle(hintGuide);
    final current = guide == null ? null : '$guide${c['now_title'] == null ? '' : ', on now: ${c['now_title']}'}';
    return ChannelMenuArea(
      c: c,
      child: DecoratedBox(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Ink0.line, width: 0.5))),
        child: Row(
          children: [
            SizedBox(width: _numberW, child: Text(c['number'] == null ? '' : '${c['number']}', style: ts(13, c: Ink0.faint))),
            SourceDot.of(context, c['source_id'] as int?),
            Expanded(flex: 5, child: Text('${c['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500))),
            const SizedBox(width: 10),
            Expanded(
              flex: 7,
              child: Row(
                children: [
                  GuideBars(c),
                  const SizedBox(width: 6),
                  if (current != null) Flexible(child: Text(current, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5))),
                  if (current != null && hint != null) const SizedBox(width: 10),
                  if (hint != null)
                    Flexible(
                      child: Text(
                        'Suggested: ${guideName('${hint['name']}')} · ${hint['score']}${showing == null ? '' : ', on now: $showing'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(13.5, c: context.accent),
                      ),
                    ),
                  if (current == null && hint == null) Flexible(child: Text('No guide', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim))),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: _statusW,
              child: Tooltip(message: link.words, child: Text(matchStatus(how: how, guideId: guide, listed: listed, noGuide: noGuide), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim))),
            ),
            SizedBox(width: _acceptW, child: hintGuide == null ? null : _Mini('Accept', on: true, onTap: () => s.linkGuideTo(id, hintGuide))),
            SizedBox(width: _pickW, child: _Mini('Pick', onTap: onPick)),
            SizedBox(width: _clearW, child: _Mini('Clear', onTap: guide == null ? null : onClear)),
            SizedBox(
              width: _lockW,
              child: how == 'manual' ? _Mini('Unlock', onTap: () => s.unlockGuideLink(id)) : _Mini('Lock', onTap: guide != null && listed ? () => s.lockGuideLink(id) : null),
            ),
          ],
        ),
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.label, {required this.onTap, this.on = false});
  final String label;
  final VoidCallback? onTap;
  final bool on;
  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
      child: Card0(
        onTap: onTap,
        radius: 9,
        color: off ? Colors.transparent : (on ? Ink0.hover : Ink0.raised),
        pad: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(child: Text(label, maxLines: 1, style: ts(13, w: FontWeight.w500, c: off ? Ink0.faint : (on ? context.accent : Ink0.text)))),
      ),
    );
  }
}
