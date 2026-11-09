import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/source_data.dart';
import '../core/brain/finder.dart';
import '../core/brain/scores.dart';
import '../core/data/sports_data.dart';
import '../core/data/title_data.dart';
import '../core/db.dart';
import '../core/sources/failure.dart' show notHeardText;
import '../core/sources/normalize.dart';
import '../core/store.dart';
import '../core/voice.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'page_search.dart';
import 'player.dart';

export 'clips.dart' show CapturesScreen;
export 'titles.dart' show MediaScreen, TitleScreen;

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initial = '', this.listen = false});
  final String initial;

  /// Starts listening as soon as it opens, for the remote's search key.
  final bool listen;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _shown = 8;
  static const _step = 100;
  static const _pause = Duration(milliseconds: 160);

  // Results follow the words once typing pauses, so every key stays instant.
  late String _q = widget.initial;
  Timer? _typing;
  Answer? _answer;
  String? _answered;
  int _asks = 0;
  final _more = <String, int>{};
  int? _only;

  late final _field = TextEditingController(text: widget.initial);
  bool _listening = false;
  String? _voiceNote;

  @override
  void initState() {
    super.initState();
    _ask();
    if (widget.listen) WidgetsBinding.instance.addPostFrameCallback((_) => _speak());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _field.dispose();
    super.dispose();
  }

  Future<void> _speak() async {
    if (_listening) return;
    setState(() {
      _listening = true;
      _voiceNote = null;
    });
    try {
      final said = await voice.listen();
      if (!mounted) return;
      setState(() => _voiceNote = said == null ? notHeardText : null);
      if (said != null) {
        _field.text = said;
        _typed(said);
      }
    } on VoiceFailure catch (e) {
      if (mounted) setState(() => _voiceNote = e.message);
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  void _typed(String v) {
    _typing?.cancel();
    _typing = Timer(_pause, () {
      if (!mounted) return;
      setState(() {
        _q = v;
        _more.clear();
        _only = null;
      });
      _ask();
    });
  }

  Future<void> _ask() async {
    final asked = _q;
    final ask = ++_asks;
    Answer? a;
    try {
      if (asked.trim().length >= 2) a = await askAway(context.storeOnce.dbPath, asked);
    } catch (_) {
      // Channels, movies and series still answer without the games.
    }
    if (!mounted || ask != _asks) return;
    setState(() {
      _answer = a;
      _answered = asked;
    });
  }

  int _limit(String kind) => _more[kind] ?? _shown;

  Widget _group(String kind, String title, List<Row0> rows, Widget Function(Row0) row, {int? total, Widget? above}) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final left = (total ?? rows.length) - rows.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _GroupHead(total == null ? title : '$title  $total'),
        ?above,
        for (final r in rows) row(r),
        if (left > 0)
          TextButton(
            onPressed: () => setState(() => _more[kind] = rows.length + _step),
            child: Text(left > _step ? 'Show $_step more of $left' : 'Show the other $left', style: ts(13.5, w: FontWeight.w500, c: context.accent)),
          ),
      ],
    );
  }

  // A list this long reads better one group at a time.
  Widget _groupPicks(List<Row0> groups) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Strip0(
      wheel: false,
      child: Row(
        children: [
          for (final g in groups.where((g) => g['id'] != null).take(16))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tag('${plainLabel('${g['name']}')}  ${g['n']}', on: _only == g['id'], onTap: () => setState(() {
                _only = _only == g['id'] ? null : g['id'] as int;
                _more.remove('live');
              })),
            ),
        ],
      ),
    ),
  );

  // Names are left whole here: cleaned, a country's worth of channels all read FOX.
  Widget _channelRow(Row0 c) {
    final group = c['group_name'];
    return _Hit(
      logo: c['logo'] as String?,
      name: '${c['title']}',
      title: '${c['custom_name'] ?? plainLabel('${c['name']}')}',
      note: [if (c['now_title'] != null) '${c['now_title']}', if (group != null) plainLabel('$group')].join(' · '),
      onTap: () => playChannel(context, c['id'] as String),
    );
  }

  Widget _titleRow(Row0 r) => _Hit(
    logo: r['logo'] as String?,
    title: '${r['title']}',
    trailing: r['year'] == null ? null : '${r['year']}',
    onTap: () => goOrPush(context, '/title/${Uri.encodeComponent(r['id'] as String)}'),
  );

  Widget _showRow(Row0 s) {
    final on = (s['start_at'] as int) <= nowS();
    return _Hit(
      logo: s['logo'] as String?,
      name: s['channel'] as String,
      title: '${s['title']}',
      trailing: on ? '${s['channel']}' : '${clock(s['start_at'] as int)} · ${s['channel']}',
      onTap: () => playChannel(context, s['id'] as String),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final asked = _q.trim().length >= 2;
    final answer = asked ? _answer : null;
    // One letter matches half the catalog and helps nobody.
    final groups = asked ? store.searchGroups(_q) : const <Row0>[];
    final only = groups.any((g) => g['id'] == _only) ? _only : null;
    final allChannels = groups.fold(0, (n, g) => n + (g['n'] as int));
    final channels = asked ? store.searchChannels(_q, limit: _limit('live'), group: only) : const <Row0>[];
    final movies = asked ? store.searchKind(_q, 'movie', limit: _limit('movie')) : const <Row0>[];
    final series = asked ? store.searchKind(_q, 'series', limit: _limit('series')) : const <Row0>[];
    final now = nowS();
    final shows = answer?.shows ?? const <Row0>[];
    final onNow = shows.where((x) => (x['start_at'] as int) <= now).toList();
    final later = shows.where((x) => (x['start_at'] as int) > now).toList();
    final nothing = asked && _answered == _q && (answer?.isEmpty ?? true) && (answer?.teams.isEmpty ?? true) && channels.isEmpty && movies.isEmpty && series.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
      child: Column(
        children: [
          Row(
            children: [
              // Speaking comes first on a TV, where typing is the slow way.
              if (isTv && voice.able.value) ...[
                TvStart(child: Action0(_listening ? 'Listening' : 'Speak', main: true, start: true, icon: Icons.mic_rounded, onTap: _speak)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: TvField(
                  child: TextFormField(
                    controller: _field,
                    autofocus: !isTv,
                    onChanged: _typed,
                    style: ts(20),
                    decoration: InputDecoration(
                      hintText: 'Teams, players, tournaments, channels, movies and series',
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_voiceNote != null) Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: Text(_voiceNote!, style: ts(14, c: Ink0.dim)))),
          const SizedBox(height: 14),
          Expanded(
            child: nothing
                ? Blank('Nothing found', 'No game, channel, movie or series matches "${_q.trim()}".')
                : ListView(
                    padding: EdgeInsets.fromLTRB(tvListPad.left, tvListPad.top, tvListPad.right, 24),
                    children: [
                      if (answer != null) _GamesView(answer),
                      _group('now', 'On now', onNow, _showRow),
                      _group('later', 'Coming up', later, _showRow),
                      _group(
                        'live',
                        'Channels',
                        channels,
                        _channelRow,
                        total: only == null ? allChannels : groups.firstWhere((g) => g['id'] == only)['n'] as int,
                        above: allChannels > _shown && groups.length > 1 ? _groupPicks(groups) : null,
                      ),
                      _group('movie', 'Movies', movies, _titleRow, total: store.searchCount(_q, 'movie')),
                      _group('series', 'Series', series, _titleRow, total: store.searchCount(_q, 'series')),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(title, style: ts(16, w: FontWeight.w600, c: Ink0.dim)),
  );
}

class _Hit extends StatelessWidget {
  const _Hit({required this.logo, required this.title, required this.onTap, this.name, this.note, this.trailing});
  final String? logo;
  final String title;
  final String? name;
  final String? note;
  final String? trailing;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Card0(
      onTap: onTap,
      pad: const EdgeInsets.all(10),
      child: Row(
        children: [
          Logo0(logo, name ?? title, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500)),
                if (note?.isNotEmpty ?? false) Text(note!, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), Text(trailing!, style: ts(13.5, c: Ink0.dim))],
        ],
      ),
    ),
  );
}

/// The brain's answer: the games it found and what it says about them.
class _GamesView extends StatelessWidget {
  const _GamesView(this.a);
  final Answer a;

  @override
  Widget build(BuildContext context) {
    final blank = a.games.isEmpty && a.teams.isNotEmpty;
    if (a.games.isEmpty && !blank) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (a.corrected && a.teams.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Showing results for the ${a.teams.first.name}', style: ts(13.5, c: Ink0.dim))),
        if (a.spelled.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Showing results for ${a.spelled}', style: ts(13.5, c: Ink0.dim))),
        const _GroupHead('Games'),
        for (final g in a.games) _GameAnswerCard(g),
        if (blank) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('No game found for the ${a.teams.first.name} in the next week.', style: ts(15, c: Ink0.dim))),
      ],
    );
  }
}

class _GameAnswerCard extends StatelessWidget {
  const _GameAnswerCard(this.a);
  final GameAnswer a;

  String _status() {
    final g = a.game;
    if (a.live) return 'Live · ${g['clock'] ?? ''}';
    if (g['state'] == 'post') return 'Final';
    final start = g['start_at'] as int;
    final hours = (start - nowS()) ~/ 3600;
    return hours < 20 ? 'Today at ${clock(start)}' : 'In ${(hours / 24).ceil()} days, ${clock(start)}';
  }

  @override
  Widget build(BuildContext context) {
    final g = a.game;
    final store = context.storeOnce;
    final top = a.feeds.isEmpty ? null : a.feeds.first;
    final started = g['state'] != 'pre' && !store.hideScores;
    final sets = setLine(g);
    final title = !started || g['kind'] == 'field' ? gameTitle(g) : (g['kind'] == 'duel' ? '${gameTitle(g)}${sets.isEmpty ? '' : '  $sets'}' : '${g['away']} ${g['away_score'] ?? ''}  ·  ${g['home']} ${g['home_score'] ?? ''}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(colors: [context.accent.withValues(alpha: a.live ? 0.28 : 0.12), Ink0.panel], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (a.live) Container(width: 9, height: 9, margin: const EdgeInsets.only(right: 8), decoration: const BoxDecoration(color: Ink0.live, shape: BoxShape.circle)),
                Text('${g['league']}  ·  ${_status()}', style: ts(13.5, w: FontWeight.w500, c: Ink0.dim)),
              ],
            ),
            const SizedBox(height: 8),
            Text(title, style: ts(23, w: FontWeight.w600)),
            const SizedBox(height: 14),
            if (top == null)
              Text(g['networks'] == null || '${g['networks']}'.isEmpty ? 'No channel on your account matches this game yet.' : 'Broadcast on ${g['networks']}, but no channel on your account matches.', style: ts(14.5, c: Ink0.dim))
            else ...[
              Row(
                children: [
                  Action0(a.live ? 'Watch on ${top.title}' : 'Go to ${top.title}', main: true, icon: Icons.play_arrow_rounded, onTap: () {
                    store.voteFeed(a.teamKeys, top.id, 1);
                    playChannel(context, top.id);
                  }),
                  const SizedBox(width: 12),
                  Expanded(child: Text('${top.certainty}. ${top.why}.', overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.dim))),
                  if (a.teamKeys.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        store.voteFeed(a.teamKeys, top.id, Score.votedWrong);
                      },
                      child: Text('Wrong channel', style: ts(13.5, c: Ink0.faint)),
                    ),
                ],
              ),
              if (a.feeds.length > 1) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in a.feeds.skip(1))
                      Tooltip(
                        message: '${f.certainty}. ${f.why}.',
                        child: Tag(f.quality == null ? f.title : '${f.title} ${f.quality!.toUpperCase()}', onTap: () {
                          store.voteFeed(a.teamKeys, f.id, 1);
                          playChannel(context, f.id);
                        }),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  final _find = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  List<Widget> _block(BuildContext context, Store s, String title, String kind) {
    final rows = [for (final r in s.starred(kind)) if (hasWords(_q, ['${r['title']}'])) r];
    return [
      SliverToBoxAdapter(child: Section(title)),
      if (rows.isEmpty) SliverToBoxAdapter(child: Text(_q.isEmpty ? 'Nothing saved yet.' : 'Nothing saved here matches.', style: ts(15, c: Ink0.dim))),
      SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 300, mainAxisExtent: 60, mainAxisSpacing: 10, crossAxisSpacing: 10),
        delegate: SliverChildBuilderDelegate(
          (c, i) {
            final r = rows[i];
            return Card0(
              onTap: () => kind == 'live' ? playChannel(c, r['id'] as String) : goOrPush(c, '/title/${Uri.encodeComponent(r['id'] as String)}'),
              pad: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Logo0(r['logo'] as String?, r['title'] as String, size: 38),
                  const SizedBox(width: 12),
                  SourceDot.of(c, sourceOfItem(r['id'] as String)),
                  Expanded(child: Text('${r['title']}', overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500))),
                ],
              ),
            );
          },
          childCount: rows.length,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return CustomScrollView(
      clipBehavior: tvClip,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 30),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Row(
                  children: [
                    if (!isTv) Text('Saved', style: titleStyle),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 270),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: PageSearch(hint: 'Find something saved', controller: _find, onSearch: (t) => setState(() => _q = t))),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ..._block(context, s, 'Channels', 'live'),
              ..._block(context, s, 'Movies', 'movie'),
              ..._block(context, s, 'Series', 'series'),
              if (_q.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(top: 18), child: Align(alignment: Alignment.centerLeft, child: SearchEverything(_q)))),
            ],
          ),
        ),
      ],
    );
  }
}
