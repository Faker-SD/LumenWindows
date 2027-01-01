import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/brain/sagas.dart';
import '../../core/data/saga_data.dart';
import '../../core/data/look_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/strip.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';

const watchAllSagasPath = '/watch/sagas';
String watchSagaPath(Saga s) => '/watch/saga/${s.id}';

Widget _picture(String url, double width) {
  const none = ColoredBox(color: W0.card);
  final u = webArt(url);
  return u == null ? none : NetImage(u, failed: none, cacheWidth: (width * 2).clamp(200, 1600).round());
}

Color _ink(Color c) => c.computeLuminance() > 0.4 ? Colors.black : Colors.white;

/// Movies' row of sagas (the owner, 2027-01-01): each its picture, its name and how far along you are. Nothing when
/// switched off in Customize.
class WatchSagaRow extends StatefulWidget {
  const WatchSagaRow({super.key, required this.side});
  final double side;
  @override
  State<WatchSagaRow> createState() => _WatchSagaRowState();
}

class _WatchSagaRowState extends State<WatchSagaRow> {
  @override
  void initState() {
    super.initState();
    final store = context.storeOnce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && store.sagasShown) unawaited(WatchSagas.i.begun(store));
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: WatchSagas.i,
    builder: (context, _) {
      final store = context.store;
      if (WatchSagas.i.all.isEmpty || !store.sagasShown || store.moviesAddonsOff) return const SizedBox.shrink();
      final watched = store.sagaWatched();
      final l = rowSagas(WatchSagas.i.all, (s) => store.sagaCount(s, watched), 24);
      final w = isTv ? 220.0 : 320.0, h = w * 9 / 16;
      const lift = 10.0;
      return Padding(
        padding: EdgeInsets.only(bottom: isTv ? 18 : 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.side),
              child: Row(
                children: [
                  Expanded(child: Text('Sagas', style: wt(isTv ? 18 : 21, w: FontWeight.w700))),
                  WPill('See all', key: const ValueKey('sagas all'), onTap: () => context.push(watchAllSagasPath)),
                ],
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: h + lift * 2,
              child: Strip0.list(
                wheel: false,
                arrowsAt: lift + h / 2,
                builder: (c) => ListView.separated(
                  controller: c,
                  scrollDirection: Axis.horizontal,
                  clipBehavior: tvClip,
                  padding: EdgeInsets.symmetric(horizontal: widget.side, vertical: lift),
                  itemCount: l.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => WatchSagaCard(l[i], w, h, store.sagaCount(l[i], watched)),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class WatchSagaCard extends StatelessWidget {
  const WatchSagaCard(this.s, this.w, this.h, this.count, {super.key});
  final Saga s;
  final double w, h;

  /// (seen, all) of its titles.
  final (int, int) count;

  @override
  Widget build(BuildContext context) {
    final (seen, all) = count;
    final color = Color(s.color);
    return Semantics(
      button: true,
      label: '${s.name}, $seen of $all watched',
      excludeSemantics: true,
      child: WFocus(
        key: ValueKey('saga ${s.id}'),
        onTap: () => context.push(watchSagaPath(s)),
        radius: 14,
        grow: 1.03,
        builder: (_, _) => ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _picture(s.wide, w),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0.25, 1], colors: [Colors.transparent, Color.lerp(color, Colors.black, 0.72)!.withValues(alpha: 0.96)]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(isTv ? 14 : 18, w: FontWeight.w800)),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          Expanded(child: _Bar(all == 0 ? 0 : seen / all, color, 4)),
                          const SizedBox(width: 10),
                          Text(seen == 0 ? '$all titles' : '$seen of $all', style: wt(12.5, w: FontWeight.w600, c: const Color(0xCCFFFFFF))),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar(this.f, this.color, this.h);
  final double f, h;
  final Color color;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(h),
    child: LinearProgressIndicator(value: f, minHeight: h, color: color, backgroundColor: const Color(0x40FFFFFF)),
  );
}

/// A saga: its titles along one line, chapter by chapter, in the order they came out or the story's own, and the next
/// one to see. Lumen's own look.
class WatchSagaPage extends StatefulWidget {
  const WatchSagaPage({super.key, required this.id});
  final String id;
  @override
  State<WatchSagaPage> createState() => _WatchSagaPageState();
}

class _WatchSagaPageState extends State<WatchSagaPage> {
  int route = 0;

  @override
  void initState() {
    super.initState();
    final store = context.storeOnce;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await WatchSagas.i.load();
      final s = WatchSagas.i.of(widget.id);
      if (s != null && mounted) unawaited(WatchSagas.i.open(store, s));
    });
  }

  void _open(SagaTitle t) => context.push('/watch/title/${t.type}/${t.id}');

  Future<void> _menu(BuildContext at, SagaTitle t, bool seen) async {
    final store = context.storeOnce;
    final known = t.film || episodesOf(t, WatchSagas.i.seasons[t.id]).isNotEmpty;
    final to = await showMenuBelow<String>(at, [
      if (known) PopupMenuItem(value: 'mark', child: Text(seen ? 'Mark as not watched' : 'Mark as watched')),
      const PopupMenuItem(value: 'open', child: Text('Open its page')),
    ]);
    if (to == 'mark') store.markSaga(t, !seen);
    if (to == 'open') _open(t);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: WatchSagas.i,
    builder: (context, _) {
      final store = context.store, side = W0.side(context);
      final s = WatchSagas.i.of(widget.id);
      if (s == null) return const SizedBox.shrink();
      final r = s.routes[math.min(route, s.routes.length - 1)];
      final done = store.sagaDone(r.titles);
      final l = [for (final t in r.titles) if (done.containsKey(t.key)) t];
      final next = l.where((t) => done[t.key]! < 1).firstOrNull;
      return ListView(
        padding: const EdgeInsets.only(bottom: 56),
        children: [
          _head(s, l, done, next, side),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 20, side, 0),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (s.routes.length > 1)
                  for (final (i, x) in s.routes.indexed) WPill(x.name, key: ValueKey('saga route $i'), on: i == route, onTap: () => setState(() => route = i)),
                Text(isTv ? 'Hold OK on a title to mark it as watched' : 'Right-click a title to mark it as watched', style: wt(13, c: W0.text3)),
              ],
            ),
          ),
          for (final (i, c) in r.chapters.indexed)
            if (c.titles.any((t) => done.containsKey(t.key))) _chapter(s, i, c, done, next, l, side),
        ],
      );
    },
  );

  Widget _head(Saga s, List<SagaTitle> l, Map<String, double> done, SagaTitle? next, double side) {
    final color = Color(s.color);
    final seen = done.values.where((d) => d >= 1).length;
    return LayoutBuilder(
      builder: (context, box) {
        final h = isTv ? 300.0 : (box.maxWidth * 0.36).clamp(300.0, 520.0);
        return SizedBox(
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _picture(s.wide, box.maxWidth),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.35, 1], colors: [const Color(0x66000000), const Color(0x22000000), Theme.of(context).scaffoldBackgroundColor]),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(box.maxWidth > 700 ? 46 : 32, w: FontWeight.w900, height: 1.08)),
                    const SizedBox(height: 14),
                    if (next != null)
                      TvStart(
                        child: WFocus(
                          key: const ValueKey('saga continue'),
                          onTap: () => _open(next),
                          radius: 999,
                          grow: 1.03,
                          builder: (_, _) => Container(
                            padding: const EdgeInsets.fromLTRB(16, 11, 22, 11),
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_arrow_rounded, color: _ink(color)),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    '${seen == 0 && done[next.key] == 0 ? 'Start' : 'Continue'} · ${next.name}${next.season == null ? '' : ' S${next.season}'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: wt(15, w: FontWeight.w800, c: _ink(color)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (l.isNotEmpty)
                      Text("You've seen it all", style: wt(18, w: FontWeight.w700, c: color)),
                    const SizedBox(height: 16),
                    // a mark for each title, in order
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Row(
                        children: [
                          for (final (i, t) in l.indexed) ...[
                            if (i > 0) SizedBox(width: l.length > 25 ? 3 : 5),
                            Expanded(child: _Bar(done[t.key]!, color, 6)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('$seen of ${l.length} watched', style: wt(14, w: FontWeight.w600, c: W0.text2)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _chapter(Saga s, int i, SagaChapter c, Map<String, double> done, SagaTitle? next, List<SagaTitle> all, double side) {
    final l = [for (final t in c.titles) if (done.containsKey(t.key)) t];
    final seen = l.where((t) => done[t.key]! >= 1).length;
    final w = isTv ? 112.0 : 154.0;
    const gap = 18.0, lift = 8.0;
    final h = 30 + w * 1.5 + 66 + lift * 2;
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CHAPTER ${i + 1}', style: wt(12, w: FontWeight.w800, spacing: 1.2, c: Color.lerp(Color(s.color), Colors.white, 0.35)!)),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(isTv ? 20 : 24, w: FontWeight.w800))),
                    const SizedBox(width: 14),
                    Text('${c.years}   $seen/${l.length}', style: wt(14, w: FontWeight.w600, c: W0.text3)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: h,
            child: Strip0.list(
              key: ValueKey('saga line $route $i'),
              wheel: false,
              arrowsAt: lift + 30 + w * 0.75,
              builder: (sc) => ListView.builder(
                controller: sc,
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                padding: EdgeInsets.symmetric(horizontal: side, vertical: lift),
                itemCount: l.length,
                itemBuilder: (_, k) => _stop(s, l[k], all.indexOf(l[k]) + 1, w, gap, done[l[k].key]!, last: k == l.length - 1, next: l[k] == next),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A title on the line: its number in a dot, the line filled up to where you are, its poster under it.
  Widget _stop(Saga s, SagaTitle t, int n, double w, double gap, double d, {required bool last, required bool next}) {
    final color = Color(s.color), full = d >= 1;
    const off = Color(0x33FFFFFF);
    final r = wlook(context).posterRadius;
    return SizedBox(
      width: w + gap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: full ? color : W0.card,
                    shape: BoxShape.circle,
                    border: Border.all(color: full || next ? color : off, width: 2),
                  ),
                  child: full ? Icon(Icons.check_rounded, size: 14, color: _ink(color)) : Text('$n', style: wt(10.5, w: FontWeight.w800)),
                ),
                Expanded(child: last ? const SizedBox.shrink() : Container(height: 3, color: full ? color : off)),
              ],
            ),
          ),
          Builder(
            builder: (at) => TvMenu(
              onMenu: () => _menu(at, t, full),
              child: GestureDetector(
                onSecondaryTap: () => _menu(at, t, full),
                child: Semantics(
                  button: true,
                  label: '${t.name}, ${t.line}${full ? ', watched' : next ? ', up next' : ''}',
                  excludeSemantics: true,
                  child: WFocus(
                    key: ValueKey('saga stop ${t.key}'),
                    onTap: () => _open(t),
                    radius: r,
                    grow: isTv ? 1 : 1.04,
                    builder: (_, _) => Container(
                      width: w,
                      height: w * 1.5,
                      foregroundDecoration: next ? BoxDecoration(borderRadius: BorderRadius.circular(r), border: Border.all(color: color, width: 3)) : null,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(r),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _poster(t, w),
                            if (t.season != null)
                              Positioned(
                                right: 7,
                                top: 7,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(8)),
                                  child: Text('S${t.season}', style: wt(12.5, w: FontWeight.w800)),
                                ),
                              ),
                            if (next)
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  width: double.infinity,
                                  color: color,
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: Text(d > 0 ? 'KEEP WATCHING' : 'UP NEXT', textAlign: TextAlign.center, maxLines: 1, style: wt(11, w: FontWeight.w800, spacing: 0.6, c: _ink(color))),
                                ),
                              )
                            else if (d > 0 && !full)
                              Align(alignment: Alignment.bottomCenter, child: _Bar(d, color, 4)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: w,
            child: Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(13, w: FontWeight.w600, height: 1.2, c: full ? W0.text2 : W0.text)),
          ),
          SizedBox(width: w, child: Text(t.line, maxLines: 1, style: wt(12, c: W0.text3))),
        ],
      ),
    );
  }

  Widget _poster(SagaTitle t, double w) {
    final gap = WArtGap(t.name), u = webArt(t.poster);
    return u == null ? gap : NetImage(u, failed: gap, cacheWidth: (w * 2).round());
  }
}
