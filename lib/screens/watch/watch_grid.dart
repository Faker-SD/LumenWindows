import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/addon_client.dart' show AddonFailure;
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_filter.dart';
import '../../core/data/addon_data.dart';
import '../../core/sources/failure.dart';
import '../../core/store.dart';
import '../../ui/look.dart' show Ctx;
import '../../ui/watch_look.dart';
import 'watch_home_rows.dart';

// Room under each poster for its name and year.
const _nameRoom = 52.0;

class _Source {
  _Source(this.of);
  final WatchGridSource of;
  int got = 0;
  bool done = false;
}

/// The titles of one or more addon lists, a page at a time, for a grid of
/// posters. Several lists take turns, a title from each, and a title is shown
/// once. See all reads one list; the filter menus read one or more a kind.
class WatchGridFeed extends ChangeNotifier {
  WatchGridFeed(this._store, List<WatchGridSource> sources) : _sources = [for (final s in sources) _Source(s)], key = sources.map((s) => s.key).join(' ');
  final Store _store;
  final List<_Source> _sources;

  /// Names what it reads, so a page knows when its lists changed.
  final String key;

  final items = <MetaPreview>[];
  final _seen = <String>{};
  bool _busy = false;
  bool _gone = false;
  AddonProblem? _failed;

  bool get done => _sources.every((s) => s.done);
  bool get loading => items.isEmpty && !done && _failed == null;

  /// A page is being asked for now.
  bool get asking => _busy;

  /// Why the last page didn't come, in plain words, or null. With nothing
  /// shown yet it says the whole reason; under titles, one quiet line.
  String? get problem => _failed == null ? null : (items.isEmpty ? addonFailure(_failed!) : addonMoreFailure(_failed!));

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  /// Asks again after a page failed.
  Future<void> again() {
    _failed = null;
    _tell();
    return more();
  }

  /// Asks every list that has more for its next page. After a failure it
  /// waits for [again], so a grid never keeps asking on its own.
  Future<void> more() async {
    if (_busy || _gone || done || _failed != null) return;
    _busy = true;
    // The circle under the grid shows while a further page comes. Told after
    // this frame, since a grid may ask while it is being laid out.
    if (items.isNotEmpty) scheduleMicrotask(_tell);
    final asking = [for (final s in _sources) if (!s.done) s];
    Object? failed;
    final pages = await Future.wait([
      for (final s in asking)
        _page(s).then<List<MetaPreview>?>((v) => v, onError: (Object e) {
          failed ??= e;
          return null;
        }),
    ]);
    _busy = false;
    if (_gone) return;
    for (final (i, s) in asking.indexed) {
      final p = pages[i];
      // A failed list is asked again with Try again. An empty page, or one of
      // titles already shown, is the end.
      if (p == null) continue;
      s.done = !s.of.paged || p.every((m) => _seen.contains(m.id));
      s.got += p.length;
    }
    for (var at = 0;; at++) {
      var any = false;
      for (final p in pages) {
        if (p == null || at >= p.length) continue;
        any = true;
        if (_seen.add(p[at].id)) items.add(p[at]);
      }
      if (!any) break;
    }
    final f = failed;
    _failed = f == null ? null : (f is AddonFailure ? f.problem : AddonProblem.badReply);
    _tell();
  }

  Future<List<MetaPreview>> _page(_Source s) async {
    final skip = s.got;
    final got = await _store.watchFetch(s.of.addonId, s.of.path(skip), parseMetas, soon: true, onFresh: (v) {
      // A newer first page replaces the kept one while nothing more is shown.
      if (_gone || skip != 0 || _sources.length != 1 || items.length > v.length) return;
      items.clear();
      _seen.clear();
      for (final m in v) {
        if (_seen.add(m.id)) items.add(m);
      }
      s.got = v.length;
      _tell();
    });
    return got ?? const <MetaPreview>[];
  }
}

/// True when a grid this far down should ask for more: two windows of posters
/// are still below, so scrolling seldom reaches the end before more are there.
bool watchGridNearEnd(ScrollMetrics p, BuildContext c) => p.extentAfter < p.viewportDimension * 2 + watchPosterSize(c).height;

/// [feed] as a grid of posters with names and years, for a CustomScrollView.
/// Posters keep the profile's size, grey cards hold the place while the first
/// page comes, and further pages are asked for as the grid nears its end.
class WatchGridSliver extends StatefulWidget {
  const WatchGridSliver({super.key, required this.feed, required this.side, required this.onOpen, this.firstNode, this.empty = 'Nothing in this list yet.', this.tight = false});

  /// Posters side by side with no names under them, close together (Search on a PC: the owner, 2026-12-02).
  final bool tight;
  final WatchGridFeed feed;
  final double side;
  final ValueChanged<MetaPreview> onOpen;

  /// Given to the first poster, so a TV can start there.
  final FocusNode? firstNode;

  /// What an empty grid says.
  final String empty;
  @override
  State<WatchGridSliver> createState() => _WatchGridSliverState();
}

class _WatchGridSliverState extends State<WatchGridSliver> {
  ScrollPosition? _position;

  @override
  void initState() {
    super.initState();
    widget.feed.addListener(_changed);
    if (widget.feed.items.isEmpty) unawaited(widget.feed.more());
  }

  @override
  void didUpdateWidget(WatchGridSliver old) {
    super.didUpdateWidget(old);
    if (old.feed == widget.feed) return;
    old.feed.removeListener(_changed);
    widget.feed.addListener(_changed);
    if (widget.feed.items.isEmpty) unawaited(widget.feed.more());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p == _position) return;
    _position?.removeListener(_check);
    _position = p?..addListener(_check);
  }

  @override
  void dispose() {
    widget.feed.removeListener(_changed);
    _position?.removeListener(_check);
    super.dispose();
  }

  // Each page that lands checks again, so a grid fills ahead on its own.
  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    final p = _position;
    if (!mounted || p == null || !p.hasContentDimensions || widget.feed.done) return;
    if (watchGridNearEnd(p, context)) unawaited(widget.feed.more());
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.feed;
    final side = widget.side;
    final problem = feed.problem;
    Widget note(String text) => SliverToBoxAdapter(
      child: Padding(padding: EdgeInsets.symmetric(horizontal: side), child: Text(text, style: wt(16, c: W0.text2, height: 1.45))),
    );
    if (feed.items.isEmpty && problem != null) {
      return SliverToBoxAdapter(child: Padding(padding: EdgeInsets.symmetric(horizontal: side), child: WatchGridAgain(problem, onAgain: feed.again, start: true)));
    }
    if (feed.items.isEmpty && feed.done) return note(widget.empty);
    final size = watchPosterSize(context);
    final items = feed.items;
    // Under the last row: a quiet line with Try again when a page failed, a
    // small circle while the next page comes, and nothing at the end.
    final Widget? foot = items.isEmpty
        ? null
        : (problem != null ? WatchGridAgain(problem, onAgain: feed.again) : (feed.asking ? const WatchGridMore() : null));
    return SliverMainAxisGroup(
      slivers: [
        if (widget.tight)
          watchTightGrid(context, items, side, widget.onOpen, below: foot == null ? 48 : 0, named: context.store.watchPref(watchSearchNamesPref) == '1')
        else _grid(size, items, side, foot == null ? 48 : 0),
        if (foot != null) SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(side, 20, side, 48), child: foot)),
      ],
    );
  }

  Widget _grid(Size size, List<MetaPreview> items, double side, double below) => SliverPadding(
      padding: EdgeInsets.fromLTRB(side, 4, side, below),
      sliver: SliverLayoutBuilder(
        builder: (_, box) {
          const gap = 14.0;
          final w = box.crossAxisExtent;
          final n = ((w + gap) / (size.width + gap)).floor().clamp(1, 99);
          // The room left spreads between the posters.
          final spread = n > 1 ? (w - n * size.width) / (n - 1) : 0.0;
          final loading = items.isEmpty;
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: n, mainAxisSpacing: 18, crossAxisSpacing: spread, mainAxisExtent: size.height + _nameRoom),
            delegate: SliverChildBuilderDelegate(
              (_, i) => loading
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        key: const ValueKey('watch grid gap'),
                        width: size.width,
                        height: size.height,
                        decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(wlook(context).posterRadius)),
                      ),
                    )
                  : Align(
                      alignment: Alignment.topLeft,
                      child: WatchPoster(items[i], key: ValueKey('watch grid ${items[i].id}'), size: size, named: true, node: i == 0 ? widget.firstNode : null, onTap: () => widget.onOpen(items[i])),
                    ),
              childCount: loading ? n * 2 : items.length,
            ),
          );
        },
      ),
    );
}

/// Posters in a close grid, no names under them: the picture says which it is, and a hover card
/// tells the rest (Search on a PC, the owner's ask, 2026-12-02).
Widget watchTightGrid(BuildContext context, List<MetaPreview> items, double side, ValueChanged<MetaPreview> onOpen, {double below = 48, bool named = false}) {
  final size = watchPosterSize(context);
  return SliverPadding(
    padding: EdgeInsets.fromLTRB(side, 4, side, below),
    sliver: SliverLayoutBuilder(
      builder: (_, box) {
        const gap = 8.0;
        final n = ((box.crossAxisExtent + gap) / (size.width + gap)).floor().clamp(1, 99);
        // each poster grows a little to fill the row, keeping its shape
        final w = (box.crossAxisExtent - gap * (n - 1)) / n;
        final s = Size(w, w * size.height / size.width);
        return SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: n, mainAxisSpacing: gap, crossAxisSpacing: gap, mainAxisExtent: s.height + (named ? _nameRoom : 0)),
          delegate: SliverChildBuilderDelegate(
            (_, i) => Align(
              alignment: Alignment.topLeft,
              child: WatchPoster(items[i], key: ValueKey('watch tight ${items[i].id}'), size: s, named: named, onTap: () => onOpen(items[i])),
            ),
            childCount: items.length,
          ),
        );
      },
    ),
  );
}

/// Whether Search's posters have their names under them: off at first (the owner, 2026-12-02).
const watchSearchNamesPref = 'watch.search_names';

/// The small circle under a grid while its next page comes. It never takes
/// focus. With less motion asked for, a quiet line stands in for it.
class WatchGridMore extends StatelessWidget {
  const WatchGridMore({super.key});

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    child: Center(
      key: const ValueKey('watch grid more'),
      child: MediaQuery.disableAnimationsOf(context)
          ? Text('Loading more titles', style: wt(15, c: W0.text3))
          : Semantics(
              label: 'Loading more titles',
              child: const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2, color: W0.text3)),
            ),
    ),
  );
}

/// Why a page of a grid didn't come, with Try again. Under titles it is one
/// quiet centred line; with nothing shown yet it stands at the [start].
class WatchGridAgain extends StatelessWidget {
  const WatchGridAgain(this.problem, {super.key, required this.onAgain, this.start = false});
  final String problem;
  final VoidCallback onAgain;
  final bool start;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const ValueKey('watch grid again'),
    alignment: start ? WrapAlignment.start : WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 16,
    runSpacing: 12,
    children: [
      Text(problem, textAlign: start ? TextAlign.start : TextAlign.center, style: wt(start ? 16 : 15, c: W0.text2, height: 1.45)),
      WPill('Try again', icon: Icons.refresh_rounded, onTap: onAgain),
    ],
  );
}
