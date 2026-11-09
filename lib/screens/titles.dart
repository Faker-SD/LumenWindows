import 'dart:io';

import 'package:flutter/material.dart';

import '../core/data/profile_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/title_data.dart';
import '../core/data/version_data.dart';
import '../core/db.dart';
import '../core/sources/titles.dart' show keyYear;
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'page_search.dart';
import 'player.dart';
import 'settings.dart';
import 'source_page.dart' show SettingLine;
import 'versions.dart';

const _pageSize = 400;

/// Opens a link in the default browser. No package does this here, so it asks
/// the system directly. Links reach this only from `trailerLink`.
Future<void> _openInBrowser(String url) async {
  final (tool, args) = Platform.isWindows ? ('rundll32', ['url.dll,FileProtocolHandler', url]) : (Platform.isMacOS ? ('open', [url]) : ('xdg-open', [url]));
  await Process.run(tool, args);
}

class MediaScreen extends StatefulWidget {
  const MediaScreen({super.key, required this.kind});
  final String kind;
  @override
  State<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends State<MediaScreen> {
  int? _cat;
  List<Row0> _rows = const [];
  String? _read;
  bool _atEnd = false;
  final _scroll = ScrollController();
  final _find = TextEditingController();
  String _q = '';

  void _search(String text) => setState(() {
    _q = text;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_more);
  }

  // The list grows as it scrolls, so sorting by title reaches past the first page.
  // Rows already read stay, because the store rebuilds this screen every 30 seconds.
  void _more() {
    if (_atEnd || _scroll.position.extentAfter >= 900) return;
    final s = context.storeOnce;
    final next = s.mediaPage(widget.kind, category: _cat, sort: s.mediaSort(widget.kind), limit: _pageSize, offset: _rows.length);
    setState(() {
      _rows = [..._rows, ...next];
      _atEnd = next.length < _pageSize;
    });
  }

  void _pick(int? cat) => setState(() {
    _cat = cat;
    _read = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  // Reads again only when the catalog, the sort or the category moved.
  void _refresh(String sort) {
    final s = context.storeOnce;
    final mark = '$_cat|$sort|$_q|${s.shelfStamp()}';
    if (mark == _read) return;
    final keep = _read != null && _read!.startsWith('$_cat|$sort|$_q|');
    _read = mark;
    if (_q.isNotEmpty) {
      _rows = s.mediaFind(widget.kind, _q, category: _cat);
      _atEnd = true;
      return;
    }
    final want = keep ? _rows.length.clamp(_pageSize, 1 << 31) : _pageSize;
    _rows = s.mediaPage(widget.kind, category: _cat, sort: sort, limit: want);
    _atEnd = _rows.length < want;
  }

  void _sort(String sort) {
    context.storeOnce.setPref('${widget.kind}_sort', sort);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final movie = widget.kind == 'movie';
    final sort = s.mediaSort(widget.kind);
    _refresh(sort);
    final items = _rows;
    final counts = s.shelfCounts(widget.kind);
    final cats = counts?.groups ?? const <Row0>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(movie ? 'Movies' : 'Series', style: titleStyle),
              const SizedBox(width: 12),
              if (_q.isNotEmpty)
                Text('${items.length}${items.length == mediaFindMost ? '+' : ''}', style: ts(15, c: Ink0.faint))
              else if (counts != null)
                Text('${counts.of(_cat)}', style: ts(15, c: Ink0.faint)),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 270),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: PageSearch(hint: 'Find a title', controller: _find, onSearch: _search)),
                  ),
                ),
              ),
              for (final e in mediaSorts.entries) Padding(padding: const EdgeInsets.only(left: 6), child: Tag(e.value, on: e.key == sort, onTap: () => _sort(e.key))),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            // Tall enough that a lit pill and its rim are not cut off.
            height: 42 + tvListPad.vertical,
            child: Strip0.list(
              builder: (c) => ListView.separated(
                controller: c,
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                padding: tvListPad,
                itemCount: cats.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => i == 0 ? Tag('All', on: _cat == null, onTap: () => _pick(null)) : Tag('${cats[i - 1]['name']}', note: '${cats[i - 1]['n']}', on: _cat == cats[i - 1]['id'], onTap: () => _pick(cats[i - 1]['id'] as int)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: items.isEmpty && _q.isNotEmpty
                ? Blank(movie ? 'No movies match "$_q"' : 'No series match "$_q"', _cat == null ? 'Try other words, or look everywhere.' : 'Try All, or look everywhere.', action: SearchEverything(_q))
                : items.isEmpty
                ? Blank(
                    movie ? 'No movies here' : 'No series here',
                    s.stage != null ? 'Still loading from your source.' : 'Your sources do not include any. Many live-only accounts don\'t.',
                    action: s.hasSource || s.kidsMode ? null : Action0('Add a source', onTap: () => showAddSource(context)),
                  )
                : TvStart(
                    child: GridView.builder(
                      controller: _scroll,
                      clipBehavior: tvClip,
                      padding: tvListPad,
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190 * rowScale, childAspectRatio: 0.6, mainAxisSpacing: 12, crossAxisSpacing: 12),
                      itemCount: items.length,
                      itemBuilder: (_, i) => Poster(items[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class TitleScreen extends StatefulWidget {
  const TitleScreen({super.key, required this.id});
  final String id;
  @override
  State<TitleScreen> createState() => _TitleScreenState();
}

class _TitleScreenState extends State<TitleScreen> {
  Future<void>? _load;
  Object? _loadError;
  bool _asked = false;
  int? _likeAt;
  List<Row0> _like = const [];

  // The version the user pressed. Otherwise the page follows `openVersion`.
  String? _picked;
  String? _loaded;
  bool _allVersions = false;

  // Kept in state: the page rebuilds on every store change, and asking again
  // each time would flash a spinner and refetch from the provider.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.storeOnce;
    if (!_asked) {
      _asked = true;
      s.loadTitleInfo(widget.id);
    }
  }

  // Several searches, so once per fetch rather than on every rebuild.
  List<Row0> _likeThis(TitleInfo? info) {
    if (info == null || info.similar.isEmpty) return const [];
    if (_likeAt != info.fetchedAt) {
      _likeAt = info.fetchedAt;
      _like = context.storeOnce.moreLikeThis(widget.id, info);
    }
    return _like;
  }

  void _fetch(String show) {
    _loaded = show;
    _loadError = null;
    _load = context.storeOnce.episodes(show).then((_) {}, onError: (Object e) => _loadError = e);
  }

  void _startOver(String id, void Function() play) {
    context.storeOnce.clearResume(id);
    play();
  }

  List<Widget> _movieActions(String id, Progress? at) {
    void play() => playMovie(context, id);
    if (at != null && at.finished) return [Action0('Play again', main: true, start: true, icon: Icons.replay_rounded, onTap: () => _startOver(id, play))];
    if (at != null && at.started) {
      return [
        Action0('Resume', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: play),
        Action0('Start over', icon: Icons.replay_rounded, onTap: () => _startOver(id, play)),
      ];
    }
    return [Action0('Play', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: play)];
  }

  String _code(Row0 e) => 'S${e['season']} E${e['number']}';

  List<Widget> _seriesActions(NextUp? up) {
    if (up == null) return const [];
    final e = up.episode;
    void play() => playEpisode(context, e);
    return switch (up.kind) {
      NextKind.first => [Action0('Play ${_code(e)}', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: play)],
      NextKind.next => [Action0('Play ${_code(e)}', main: true, start: true, icon: Icons.skip_next_rounded, onTap: play)],
      NextKind.resume => [
        Action0('Resume ${_code(e)}', main: true, start: true, icon: Icons.play_arrow_rounded, onTap: play),
        Action0('Start over', icon: Icons.replay_rounded, onTap: () => _startOver(e['id'] as String, play)),
      ],
      NextKind.again => [Action0('Watch again from ${_code(e)}', main: true, start: true, icon: Icons.replay_rounded, onTap: () => _startOver(e['id'] as String, play))],
    };
  }

  Widget? _state(Progress? at, String? prefix) {
    if (at == null || !at.started) return null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text([?prefix, if (at.known) '${left(at.secondsLeft)} left'].join('  ·  '), style: ts(14.5, c: Ink0.dim)),
          if (at.known) ...[const SizedBox(height: 7), Bar0(at.fraction)],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final opened = s.item(widget.id);
    if (opened == null || !s.kidsAllows(widget.id)) return const Blank('Not found', 'This title has left your source.');
    final versions = s.versions(widget.id);
    final chosen = versions.where((v) => v['id'] == _picked).firstOrNull ?? s.openVersion(versions);
    final id = (chosen?['id'] as String?) ?? widget.id;
    final m = id == widget.id ? opened : (s.item(id) ?? opened);
    final series = m['kind'] == 'series';
    if (series && _loaded != id) _fetch(id);
    final info = s.titleInfo(id);
    final rating = info?.rating ?? (m['rating'] as num?);
    final plot = info?.overview ?? m['plot'] ?? versions.map((v) => v['plot']).nonNulls.firstOrNull;
    final year = m['year'] ?? keyYear('${m['title_key'] ?? ''}');
    final cast = info?.cast ?? const <String>[];
    final trailer = s.kidsMode ? null : info?.trailerUrl;
    final like = _likeThis(info);
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        final loaded = !series || snap.connectionState == ConnectionState.done;
        final rows = series && loaded ? s.episodeRows(id) : const <Row0>[];
        final up = pickNextUp(rows);
        final at = series ? up?.progress : s.progressOf(id);
        final state = _state(at, series && up != null && up.kind == NextKind.resume ? _code(up.episode) : null);
        return ListView(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 30),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: 220,
                    height: 330,
                    child: Art(m['logo'] as String?, cache: posterCache, fallback: TitleArt('${m['title']}')),
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${m['title']}', style: ts(34, w: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Text([?year, if (rating != null && rating != 0) '★ $rating'].join('  ·  '), style: ts(15, c: Ink0.dim)),
                      if (plot != null) ...[const SizedBox(height: 14), Text('$plot', style: ts(15.5, c: Ink0.dim))],
                      if (cast.isNotEmpty) ...[const SizedBox(height: 10), Text('With ${cast.join(', ')}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.faint))],
                      if (state != null) ...[const SizedBox(height: 18), state],
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          ...series ? _seriesActions(up) : _movieActions(id, at),
                          Action0(s.titleSaved(id) ? 'Saved' : 'Save', icon: Icons.bookmark_rounded, onTap: () => s.toggleTitleSaved(id)),
                          if (trailer != null && canOpenLinks) Action0('Trailer', icon: Icons.open_in_new_rounded, onTap: () => _openInBrowser(trailer)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (versions.length > 1)
              VersionList(
                versions: versions,
                chosen: id,
                last: s.lastVersion(versions),
                all: _allVersions,
                onAll: () => setState(() => _allVersions = true),
                onPick: (v) => setState(() => _picked = v),
              ),
            if (series) ...[
              const Section('Episodes'),
              if (!loaded)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
              else if (_loadError != null && rows.isEmpty) ...[
                Text(plainError(_loadError!), style: ts(15, c: Ink0.live)),
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: Action0('Try again', onTap: () => setState(() => _fetch(id)))),
              ] else if (rows.isEmpty)
                Text('This source lists no episodes.', style: ts(15, c: Ink0.dim))
              else
                for (final e in rows) _EpisodeRow(e, up: up?.episode['id'] == e['id']),
            ],
            if (like.isNotEmpty) ...[
              const Section('More like this'),
              SizedBox(
                height: 250,
                child: Strip0.list(
                  wheel: false,
                  builder: (c) => ListView.separated(
                    controller: c,
                    scrollDirection: Axis.horizontal,
                    itemCount: like.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => SizedBox(width: 150, child: Poster(like[i])),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Settings, Movie details: the owner's own TMDB key.
class MovieDetailsSection extends StatefulWidget {
  const MovieDetailsSection({super.key});
  @override
  State<MovieDetailsSection> createState() => _MovieDetailsSectionState();
}

class _MovieDetailsSectionState extends State<MovieDetailsSection> {
  final _key = TextEditingController();
  bool? _set;
  bool _busy = false;
  String? _note;
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final k = await context.storeOnce.tmdbKey();
    if (mounted) setState(() => _set = k != null && k.isNotEmpty);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    final problem = await context.storeOnce.saveTmdbKey(_key.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bad = problem != null;
      _note = problem ?? 'Key saved. Details appear as you open movies and series.';
      if (problem == null) {
        _set = true;
        _key.clear();
      }
    });
  }

  Future<void> _remove() async {
    await context.storeOnce.removeTmdbKey();
    if (mounted) {
      setState(() {
        _set = false;
        _bad = false;
        _note = 'Key removed, along with the details it fetched.';
      });
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Add your own free key from themoviedb.org and title pages gain an overview, rating, cast, a trailer and more like this. Without a key, Vesper sends nothing there and title pages stay as they are.', style: ts(14.5, c: Ink0.dim)),
      const SizedBox(height: 14),
      if (_set == true)
        SettingLine('TMDB key', note: 'Saved in your system keystore.', trailing: Action0('Remove', onTap: _remove))
      else if (_set == false) ...[
        TvField(
          child: TextField(
            controller: _key,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            onSubmitted: (_) => _busy ? null : _save(),
            style: ts(15),
            decoration: const InputDecoration(labelText: 'TMDB key'),
          ),
        ),
        const SizedBox(height: 12),
        Action0(_busy ? 'Checking' : 'Check and save', onTap: _busy ? null : _save),
      ],
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_note!, style: ts(14.5, c: _bad ? Ink0.live : Ink0.good))),
      const SizedBox(height: 22),
      Text('This product uses the TMDB API but is not endorsed or certified by TMDB.', style: ts(13.5, c: Ink0.faint)),
    ],
  );
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow(this.e, {required this.up});
  final Row0 e;
  final bool up;
  @override
  Widget build(BuildContext context) {
    final at = progressFrom(e);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Card0(
        onTap: () => playEpisode(context, e),
        color: up ? Ink0.hover : Ink0.panel,
        pad: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(width: 70, child: Text('S${e['season']} E${e['number']}', style: ts(13.5, c: Ink0.dim))),
                Expanded(child: Text('${e['title'] ?? ''}', overflow: TextOverflow.ellipsis, style: ts(15))),
                if (at != null && at.finished)
                  Text('Watched', style: ts(13, c: Ink0.faint))
                else if (at != null && at.started && at.known)
                  Text('${left(at.secondsLeft)} left', style: ts(13, c: Ink0.dim)),
                const SizedBox(width: 10),
                Icon(at != null && at.finished ? Icons.check_rounded : Icons.play_arrow_rounded, color: Ink0.dim),
              ],
            ),
            if (at != null && at.started && at.known) ...[const SizedBox(height: 8), Bar0(at.fraction, height: 3)],
          ],
        ),
      ),
    );
  }
}
