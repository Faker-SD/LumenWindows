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
import 'player.dart';
import 'source_page.dart' show SettingLine;
import 'versions.dart';

/// Opens a link in the default browser. No package does this here, so it asks
/// the system directly. Links reach this only from `trailerLink`.
Future<void> _openInBrowser(String url) async {
  final (tool, args) = Platform.isWindows ? ('rundll32', ['url.dll,FileProtocolHandler', url]) : (Platform.isMacOS ? ('open', [url]) : ('xdg-open', [url]));
  await Process.run(tool, args);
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
      Text('Add your own free key from themoviedb.org and title pages gain an overview, rating, cast, a trailer and more like this. Without a key, Lumen sends nothing there and title pages stay as they are.', style: ts(14.5, c: Ink0.dim)),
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
