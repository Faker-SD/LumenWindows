import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_filter.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import 'watch_filters.dart';
import 'watch_grid.dart';
import 'watch_hover.dart';
import 'watch_search_picks.dart';

/// Where the last searches are kept, in each profile's own settings.
const watchRecentPref = 'watch.recent';
const watchRecentMax = 8;

/// How long typing must pause before the addons are asked.
const watchSearchWait = Duration(milliseconds: 300);

/// The search field's widest and its height.
const watchSearchWidth = 720.0;
const watchSearchHeight = 56.0;

/// The last searches, newest first.
List<String> watchRecent(Store s) {
  try {
    final v = jsonDecode(s.watchPref(watchRecentPref) ?? '[]');
    return v is List
        ? [
            for (final w in v)
              if (w is String && w.trim().isNotEmpty) w,
          ]
        : const [];
  } catch (_) {
    return const [];
  }
}

/// Puts [words] first in the recent searches, once, keeping the last 8.
void rememberWatchSearch(Store s, String words) {
  final w = words.trim();
  if (w.isEmpty) return;
  final old = watchRecent(s);
  if (old.isNotEmpty && old.first == w) return;
  final next = [w, ...old.where((o) => o.toLowerCase() != w.toLowerCase())].take(watchRecentMax).toList();
  s.setWatchPref(watchRecentPref, jsonEncode(next));
}

/// Movies & Shows' Search: one large field in the middle at the top. Before
/// anything is typed, recent searches and picks for this profile; then a row
/// of posters per addon list that can search.
/// Lists the person left out of Search (the owner's ask, 2026-11-10: a
/// debrid library that lists file names). By addon name, type and list, so
/// it holds on every device.
const watchSearchHiddenPref = 'watch.search_hidden';

List<String> watchSearchHidden(Store s) {
  try {
    return [for (final x in jsonDecode(s.watchPref(watchSearchHiddenPref) ?? '[]') as List) '$x'];
  } on Object {
    return const [];
  }
}

class WatchSearch extends StatefulWidget {
  const WatchSearch({super.key});
  @override
  State<WatchSearch> createState() => _WatchSearchState();
}

class _WatchSearchState extends State<WatchSearch> with WatchFiltering<WatchSearch> {
  @override
  ValueNotifier<WatchFilter> choiceIn(WatchFilterScope scope) => scope.search;

  // Before typing a choice shows its grid in place of the picks; once there
  // are words, it narrows the results instead.
  @override
  WatchFilter get gridFilter => _words.isEmpty ? settled : WatchFilter.none;

  final _field = TextEditingController();
  final _node = FocusNode(debugLabel: 'watch search field');
  Timer? _wait;
  String _words = '';
  List<WatchRow> _rows = const [];
  int _run = 0;

  @override
  void initState() {
    super.initState();
    // The clear key and the ring follow the field.
    _field.addListener(_redraw);
    _node.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _wait?.cancel();
    _run++;
    _field.dispose();
    _node.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _wait?.cancel();
    final w = v.trim();
    if (w.isEmpty) {
      _run++;
      setState(() {
        _words = '';
        _rows = const [];
        syncFeed();
      });
      return;
    }
    _wait = Timer(watchSearchWait, () => _search(w));
  }

  void _search(String w) {
    if (!mounted) return;
    final run = ++_run;
    setState(() {
      _words = w;
      _rows = const [];
      syncFeed();
    });
    unawaited(
      context.storeOnce.searchWatch(w, (rows) {
        if (mounted && run == _run) setState(() => _rows = rows);
      }),
    );
  }

  void _submit(String v) {
    final w = v.trim();
    if (w.isEmpty) return;
    _wait?.cancel();
    rememberWatchSearch(context.storeOnce, w);
    if (w != _words || _rows.isEmpty) _search(w);
  }

  void _again(String w) {
    _field.value = TextEditingValue(
      text: w,
      selection: TextSelection.collapsed(offset: w.length),
    );
    _wait?.cancel();
    rememberWatchSearch(context.storeOnce, w);
    _search(w);
  }

  void _clear() {
    _field.clear();
    _typed('');
    if (!isTv) _node.requestFocus();
  }

  void _open(MetaPreview m) {
    if (_words.isNotEmpty) rememberWatchSearch(context.storeOnce, _words);
    context.push('/watch/title/${Uri.encodeComponent(m.type)}/${Uri.encodeComponent(m.id)}');
  }

  void _forget() => context.storeOnce.setWatchPref(watchRecentPref, '[]');

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final side = W0.side(context);
    final canSearch = store.watchAddons(enabledOnly: true).any((a) => a.manifest.catalogs.any((c) => c.searchable));
    final grid = _words.isEmpty && !settled.isEmpty;
    final feed = this.feed;
    final typing = _words.isNotEmpty;
    // Posters open their hover cards over the page.
    return WatchHoverHost(
      onOpen: _open,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.only(top: isTv ? tvSafe.top + 16 : W0.top),
            sliver: SliverList.list(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: watchSearchWidth),
                      child: SizedBox(key: const ValueKey('watch search box'), height: watchSearchHeight, child: _box()),
                    ),
                  ),
                ),
                if (plan.shown)
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 16, side, 0),
                    child: WatchFilterBar(plan: plan, filter: typing ? _typedFilter : filter, typing: typing, center: true, onChanged: typing ? _chooseTyped : (f) => filter = f, onClear: () => filter = WatchFilter.none),
                  ),
                const SizedBox(height: 32),
                if (!canSearch) _none(),
                if (grid)
                  _pad(
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        plan.title(settled),
                        key: const ValueKey('watch grid title'),
                        style: wt(isTv ? 22 : 26, w: FontWeight.w800, spacing: -0.4),
                      ),
                    ),
                  )
                else if (!typing)
                  WatchSearchIdle(recent: canSearch ? watchRecent(store) : const [], onRecent: _again, onForget: _forget, onOpen: _open)
                else
                  ..._results(),
              ],
            ),
          ),
          if (grid && feed == null)
            SliverToBoxAdapter(
              child: _pad(Text('Nothing matches these choices.', style: wt(16, c: W0.text2))),
            )
          else if (grid)
            WatchGridSliver(feed: feed!, side: side, onOpen: _open, empty: 'Nothing matches these choices yet.'),
          const SliverToBoxAdapter(child: SizedBox(height: 48)),
        ],
      ),
    );
  }

  // While words are typed only Type and Genre narrow the results: they carry
  // no service, and can't tell anime from other animation. Those stay chosen
  // and come back once the field is empty.
  WatchFilter get _typedFilter {
    final f = filter;
    return WatchFilter(types: f.types, genres: plan.hasServices ? {...f.genres}.difference(const {watchAnime}) : f.genres);
  }

  void _chooseTyped(WatchFilter f) {
    final now = filter;
    filter = now.copy(types: f.types, genres: {...f.genres, if (plan.hasServices && now.genres.contains(watchAnime)) watchAnime});
  }

  // A rounded bar: the search mark, the words, and a clear key once there are some.
  Widget _box() {
    final lit = _node.hasFocus;
    return TvField(
      radius: watchSearchHeight / 2,
      child: AnimatedContainer(
        duration: motion(context, W0.focus),
        decoration: BoxDecoration(
          color: W0.raised,
          borderRadius: BorderRadius.circular(watchSearchHeight / 2),
          border: Border.all(color: lit ? W0.line : const Color(0x00000000), width: 1.5),
        ),
        child: Row(
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 20, right: 12),
              child: Icon(Icons.search_rounded, color: W0.text2, size: 24),
            ),
            Expanded(
              child: TextField(
                controller: _field,
                focusNode: _node,
                autofocus: !isTv,
                onChanged: _typed,
                onSubmitted: _submit,
                textInputAction: TextInputAction.search,
                style: wt(18),
                cursorColor: W0.text,
                // The bar draws its own outline, so the app's gold field
                // border is turned off here.
                decoration: InputDecoration(
                  isCollapsed: true,
                  hintText: 'Search movies and series',
                  hintStyle: wt(18, c: W0.text3),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            if (_field.text.isNotEmpty)
              // A remote clears with its keyboard, so the key is passed over.
              ExcludeFocus(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: IconButton(
                    tooltip: 'Clear',
                    onPressed: _clear,
                    icon: const Icon(Icons.close_rounded, color: W0.text2, size: 22),
                  ),
                ),
              )
            else
              const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }

  Widget _pad(Widget child) => Padding(
    padding: EdgeInsets.symmetric(horizontal: W0.side(context)),
    child: child,
  );

  Widget _none() => _pad(
    Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('None of your addons can search yet.', style: wt(20, w: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('Search asks every addon that offers it. Add one that does on the Addons page.', style: wt(15, c: W0.text2)),
          const SizedBox(height: 18),
          WPill('Add an addon', icon: Icons.extension_outlined, onTap: () => context.go('/watch/addons')),
        ],
      ),
    ),
  );

  // Type and Genre narrow what came back at once, with no new search.
  List<Widget> _results() {
    final f = _typedFilter;
    final genres = f.genres;
    final shown = [
      for (final r in _rows)
        if (!watchSearchHidden(context.storeOnce).contains(_key(r)))
          if (f.kind == WatchKind.all || f.kind.types.contains(r.catalog.type))
            if ((genres.isEmpty
                    ? r.items
                    : [
                        for (final m in r.items)
                          if (plan.matches(m, genres)) m,
                      ])
                case final items)
              if (r.loading || items.isNotEmpty || r.problem != null) (r, items),
    ];
    if (shown.isEmpty && _rows.every((r) => !r.loading)) {
      return [
        _pad(
          Text(
            'Nothing found for "$_words".',
            style: wt(18, w: FontWeight.w600, c: W0.text2),
          ),
        ),
        if (watchSearchHidden(context.storeOnce).isNotEmpty)
          _pad(
            WPill(
              'Show the lists hidden from Search',
              icon: Icons.visibility_rounded,
              onTap: () {
                context.storeOnce.setWatchPref(watchSearchHiddenPref, '[]');
                setState(() {});
              },
            ),
          ),
      ];
    }
    // Lists left out of Search, and the key to bring them back, right here.
    final hidden = watchSearchHidden(context.storeOnce);
    final unhide = hidden.isEmpty
        ? null
        : _pad(
            Row(
              children: [
                Text('${hidden.length} ${hidden.length == 1 ? 'list is' : 'lists are'} hidden from Search', style: wt(14, c: W0.text3)),
                const SizedBox(width: 12),
                WPill(
                  'Show all',
                  icon: Icons.visibility_rounded,
                  onTap: () {
                    context.storeOnce.setWatchPref(watchSearchHiddenPref, '[]');
                    setState(() {});
                  },
                ),
              ],
            ),
          );
    return [
      for (final (r, items) in shown)
        WatchShelf(
          key: ValueKey('${r.addonId} ${r.catalog.type} ${r.catalog.id}'),
          title: r.kindTitle,
          note: r.addonName,
          items: items,
          loading: r.loading,
          problem: r.problem,
          onOpen: _open,
          onHide: () {
            final s = context.storeOnce;
            s.setWatchPref(watchSearchHiddenPref, jsonEncode([...watchSearchHidden(s), _key(r)]));
            setState(() {});
          },
        ),
      ?unhide,
    ];
  }

  String _key(WatchRow r) => '${r.addonName}|${r.catalog.type}|${r.catalog.id}';
}
