import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/data/guide_data.dart';
import '../core/data/home_data.dart';
import '../core/data/look_data.dart' show LookData, providerVodPaths;
import '../core/data/profile_data.dart';
import '../core/data/watch_data.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'continue_menu.dart';
import 'home_spotlight.dart';
import 'page_search.dart';
import 'player.dart';
import 'settings.dart';
import 'sports.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

const _actionIcons = {
  'guide': Icons.calendar_view_day_rounded,
  'live': Icons.live_tv_rounded,
  'movies': Icons.movie_rounded,
  'series': Icons.video_library_rounded,
  'sports': Icons.emoji_events_rounded,
  'multi': Icons.grid_view_rounded,
  'saved': Icons.bookmark_rounded,
  'clips': Icons.fiber_smart_record_rounded,
};

class _HomeScreenState extends State<HomeScreen> {
  String? _slide;
  final _find = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.storeOnce.freshenShelves();
  }

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  void _customize() => showDialog<void>(context: context, builder: (_) => const _Customize());

  Widget? _section(BuildContext context, Store s, String id, HomeShelves kept) => switch (id) {
    'spotlight' => kept.slides.isEmpty ? null : Spotlight(kept.slides, start: _slide, onShow: (k) => _slide = k),
    'continue' => _continue(context, s.continueWatching()),
    'sports' => _sports(context, s.sportsShelf()),
    'clips' => s.hasRecordings ? const _Recordings() : null,
    'guide' => kept.guide.isEmpty ? null : _NowNext(kept.guide),
    'starred' => _channels(context, 'Starred channels', s.starredChannels(), more: 'Saved', go: '/saved', width: 224),
    'now' => _channels(context, 'On now', s.onNow(limit: 24), more: 'All channels', go: '/live'),
    'movies' || 'series' when !s.showProviderVod => null,
    'movies' => _posters(context, 'Recently added movies', kept.movies, Icons.movie_rounded, 'All movies', '/movies'),
    'series' => _posters(context, 'Recently updated series', kept.series, Icons.video_library_rounded, 'All series', '/series'),
    _ => null,
  };

  Widget? _continue(BuildContext context, List<ContinueItem> items) => items.isEmpty
      ? null
      : Shelf(
          'Continue watching',
          count: items.length,
          itemWidth: 288,
          height: WideTile.heightFor(288),
          item: (c, i) {
            final t = items[i];
            final logo = (t.row['logo'] ?? t.row['show_logo']) as String?;
            return withContinueMenu(c, t, WideTile(
              title: t.title, subtitle: t.subtitle,
              progress: t.progress,
              live: t.kind == 'live',
              art: t.kind == 'live' ? LogoPlate(logo, '${t.row['title']}') : PosterPlate(logo, t.title),
              onTap: () => switch (t.kind) {
                'live' => playChannel(c, t.row['id'] as String),
                'movie' => playMovie(c, t.row['id'] as String),
                _ => playEpisode(c, t.row),
              },
            ));
          },
        );

  Widget? _sports(BuildContext context, List<Row0> games) => games.isEmpty
      ? null
      : Shelf(
          games.any((g) => g['state'] == 'in') ? 'Live sports' : 'Sports today',
          count: games.length,
          itemWidth: 340,
          height: GameCard.height,
          more: 'All games',
          onMore: () => context.go('/sports'),
          item: (_, i) => GameCard(games[i]),
        );

  Widget? _channels(BuildContext context, String title, List<Row0> list, {required String more, required String go, double width = 288}) => list.isEmpty
      ? null
      : Shelf(
          title,
          count: list.length,
          itemWidth: width,
          height: WideTile.heightFor(width),
          more: more,
          onMore: () => context.go(go),
          item: (c, i) {
            final r = list[i];
            final now = nowS();
            final start = r['now_start'] as int?;
            final end = r['now_end'] as int?;
            final on = start != null && end != null && end > start;
            return WideTile(
              width: width,
              title: '${r['now_title'] ?? r['title']}',
              subtitle: on ? '${r['title']} · ${left(end - now < 0 ? 0 : end - now)} left' : (r['now_title'] == null ? 'Nothing listed' : '${r['title']}'),
              progress: on ? (now - start) / (end - start) : null,
              art: LogoPlate(r['logo'] as String?, '${r['title']}', logo: width < 240 ? 56 : 72),
              onTap: () => playChannel(c, r['id'] as String),
            );
          },
        );

  Widget? _posters(BuildContext context, String title, List<Row0> list, IconData icon, String more, String go) => list.isEmpty
      ? null
      : Shelf(
          title,
          count: list.length,
          itemWidth: PosterTile.width,
          height: PosterTile.height,
          more: more,
          onMore: () => context.go(go),
          item: (c, i) {
            final m = list[i];
            return PosterTile('${m['title']}', m['logo'] as String?, caption: m['year'] == null ? null : '${m['year']}', icon: icon, onTap: () => openTitle(c, m['id'] as String));
          },
        );

  // Big and few, so a remote is one or two presses from anywhere.
  Widget _tvSections() => Padding(
    padding: const EdgeInsets.fromLTRB(Shelf.gutter, 14, Shelf.gutter, 6),
    child: Row(
      children: [
        for (final (i, (label, icon, go)) in _tvPlaces.where((p) => context.store.showProviderVod || !providerVodPaths.contains(p.$3)).indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: _Place(label, icon, () => context.go(go))),
        ],
        const SizedBox(width: 10),
        Expanded(child: _Place('Customize', Icons.tune_rounded, _customize)),
      ],
    ),
  );

  Widget _top(Store s) => Padding(
    padding: const EdgeInsets.fromLTRB(Shelf.gutter, 2, Shelf.gutter, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(greetingFor(DateTime.now()), maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle)),
            const SizedBox(width: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: SizedBox(width: 300, child: PageSearch(hint: 'Search everything', controller: _find, onSubmit: (t) => t.isEmpty ? context.go('/search') : searchEverything(context, t))),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in s.shownActions()) Action0(homeActions[id]!.$1, icon: _actionIcons[id], onTap: () => context.go(homeActions[id]!.$2)),
            Action0('Customize Home', icon: Icons.tune_rounded, onTap: _customize),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    if (!s.hasSource) return s.kidsMode ? const Blank('Nothing here yet', 'A grown-up can add a source from another profile.') : const WelcomeFlow();
    final kept = s.shelves();
    final rows = <Widget>[
      for (final sec in s.homeLayout())
        if (sec.on)
          if (_section(context, s, sec.id, kept) case final row?) KeyedSubtree(key: ValueKey(sec.id), child: row),
    ];
    // Right under the spotlight, so the way to everything is on the first screen.
    if (isTv) rows.insert(rows.isNotEmpty && s.homeLayout().firstWhere((x) => x.on, orElse: () => s.homeLayout().first).id == 'spotlight' && kept.slides.isNotEmpty ? 1 : 0, _tvSections());
    return ListView(
      clipBehavior: tvClip,
      padding: const EdgeInsets.only(top: 6, bottom: 28),
      children: [
        if (!isTv) _top(s),
        if (rows.isEmpty) Padding(padding: const EdgeInsets.only(top: 80), child: Blank('Nothing to show yet', s.stage != null ? 'Your source is still loading.' : 'Your rows fill in as guide data, movies and watch history arrive.')),
        ...rows,
      ],
    );
  }
}

const _tvPlaces = [
  ('Live TV', Icons.live_tv_rounded, '/live'),
  ('TV guide', Icons.calendar_view_day_rounded, '/guide'),
  ('Favorites', Icons.star_rounded, '/live?list=starred'),
  ('Sports', Icons.emoji_events_rounded, '/sports'),
  ('Movies', Icons.movie_rounded, '/movies'),
  ('Series', Icons.video_library_rounded, '/series'),
  ('Search', Icons.mic_rounded, '/search'),
];

/// One big section on a TV's Home.
class _Place extends StatelessWidget {
  const _Place(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 92,
    child: Card0(
      onTap: onTap,
      radius: 18,
      pad: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 28, color: Ink0.text),
          const SizedBox(height: 8),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w600)),
        ],
      ),
    ),
  );
}

/// Your usual channels at a glance: what is on, how far along, and what follows.
class _NowNext extends StatelessWidget {
  const _NowNext(this.list);
  final List<Row0> list;

  static const _shown = 8;
  static const _gap = 10.0;

  Widget _row(BuildContext context, Row0 r) {
    final now = nowS();
    final start = r['now_start'] as int?;
    final end = r['now_end'] as int?;
    final on = start != null && end != null && end > start;
    final next = r['next_title'] as String?;
    final at = r['next_start'] as int?;
    return Card0(
      onTap: () => playChannel(context, r['id'] as String),
      radius: 14,
      pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Logo0(r['logo'] as String?, '${r['title']}', size: 38),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text('${r['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.dim)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${r['now_title'] ?? 'Nothing listed'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                const SizedBox(height: 5),
                if (on) Bar0((now - start) / (end - start), height: 3) else const SizedBox(height: 3),
              ],
            ),
          ),
          if (next != null) ...[
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(next, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim)),
                  if (at != null) Text('Next at ${clock(at)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = list.take(_shown).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Shelf.gutter, 24, Shelf.gutter, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Your guide', style: ts(21, w: FontWeight.w600))),
              TextButton(onPressed: () => context.go('/guide'), child: Text('Full guide', style: ts(14, w: FontWeight.w500, c: Ink0.dim))),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, box) {
              final two = box.maxWidth >= 1000;
              final width = two ? (box.maxWidth - _gap) / 2 : box.maxWidth;
              return Wrap(
                spacing: _gap,
                runSpacing: _gap,
                children: [for (final r in rows) SizedBox(width: width, child: _row(context, r))],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Recordings on Home: what is running or coming first, then what is ready.
/// Reading the files is slow enough to wait for, so the row fills in by itself.
class _Recordings extends StatefulWidget {
  const _Recordings();
  @override
  State<_Recordings> createState() => _RecordingsState();
}

class _RecordingsState extends State<_Recordings> {
  List<Clip> _clips = const [];
  int _reads = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.store;
    _read();
  }

  Future<void> _read() async {
    final n = ++_reads;
    final got = await context.storeOnce.clips();
    if (mounted && n == _reads) setState(() => _clips = got.where((c) => c.state == ClipState.ready).toList());
  }

  @override
  Widget build(BuildContext context) {
    final soon = context.store.pendingCaptures();
    final total = soon.length + _clips.length;
    if (total == 0) return const SizedBox.shrink();
    return Shelf(
      'Recordings',
      count: total,
      itemWidth: 224,
      height: WideTile.heightFor(224),
      more: 'All clips',
      onMore: () => context.go('/recordings'),
      item: (c, i) {
        if (i < soon.length) {
          final r = soon[i];
          final on = r['state'] == 'recording';
          return WideTile(
            width: 224,
            title: '${r['title']}',
            subtitle: on ? 'Recording now' : '${dayName(r['start_at'] as int)}, ${clock(r['start_at'] as int)}',
            live: on,
            art: LogoPlate(null, '${r['title']}', logo: 56),
            onTap: () => c.go('/recordings'),
          );
        }
        final clip = _clips[i - soon.length];
        return WideTile(width: 224, title: clip.title, subtitle: '${dayName(clip.startAt)}, ${clock(clip.startAt)}', progress: clip.progress, art: LogoPlate(null, clip.title, logo: 56), onTap: () => playClip(c, clip.id));
      },
    );
  }
}

/// Show, hide and reorder Home's sections. Rows can be dragged, and the arrow
/// buttons do the same job for a keyboard or remote.
/// Opens Customize Home from anywhere, such as Settings.
Future<void> showCustomizeHome(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _Customize());

class _Customize extends StatefulWidget {
  const _Customize();
  @override
  State<_Customize> createState() => _CustomizeState();
}

class _CustomizeState extends State<_Customize> {
  late List<HomeSection> _list = context.storeOnce.homeLayout();

  void _save() {
    context.storeOnce.saveHomeLayout(_list);
    setState(() {});
  }

  void _move(int from, int to) {
    _list.insert(to, _list.removeAt(from));
    _save();
  }

  Widget _row(int i, {Key? key}) {
    final sec = _list[i];
    final fixed = i == 0;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: fixed ? null : ReorderableDragStartListener(index: i - 1, child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Icon(Icons.drag_indicator_rounded, size: 19, color: Ink0.faint))),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sec.label, style: ts(15, w: FontWeight.w500, c: sec.on ? Ink0.text : Ink0.faint)),
                Text(providerVodPaths.contains('/${sec.id}') && !context.store.showProviderVod ? 'Hidden while Movies and Series is off in Settings, Appearance.' : homeNotes[sec.id] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
              ],
            ),
          ),
          if (!fixed) ...[
            IconButton(tooltip: 'Move up', onPressed: i > 1 ? () => _move(i, i - 1) : null, icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20)),
            IconButton(tooltip: 'Move down', onPressed: i < _list.length - 1 ? () => _move(i, i + 1) : null, icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20)),
          ],
          const SizedBox(width: 6),
          Switch(
            value: sec.on,
            onChanged: (v) {
              sec.on = v;
              _save();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: SizedBox(
      width: 560,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Customize Home', style: ts(21, w: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Empty rows stay out of the way even when they are on.', style: ts(14, c: Ink0.dim)),
            const SizedBox(height: 16),
            Text('Shortcuts', style: ts(14, w: FontWeight.w600, c: Ink0.dim)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in homeActions.entries)
                  if (context.store.showProviderVod || !providerVodPaths.contains(e.value.$2))
                  Tag(e.value.$1, on: context.store.shownActions().contains(e.key), onTap: () => context.storeOnce.showAction(e.key, !context.storeOnce.shownActions().contains(e.key))),
              ],
            ),
            const SizedBox(height: 16),
            Text('Rows', style: ts(14, w: FontWeight.w600, c: Ink0.dim)),
            const SizedBox(height: 8),
            _row(0),
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                itemCount: _list.length - 1,
                onReorderItem: (a, b) => _move(a + 1, b + 1),
                itemBuilder: (_, i) => _row(i + 1, key: ValueKey(_list[i + 1].id)),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(
                  onPressed: () {
                    final s = context.storeOnce..resetHomeLayout();
                    setState(() => _list = s.homeLayout());
                  },
                  child: Text('Reset', style: ts(14.5, c: Ink0.dim)),
                ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Done', style: ts(14.5, w: FontWeight.w500, c: context.accent))),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
