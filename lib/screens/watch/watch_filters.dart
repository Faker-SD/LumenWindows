import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/watch_filter.dart';
import '../../core/addons/watch_holidays.dart';
import '../../core/data/addon_data.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../../ui/watch_menu.dart';
import 'watch_grid.dart';

/// The filter choices of Home and of Search, kept while Movies & Shows is
/// open and forgotten when it closes. The frame holds them.
class WatchFilterScope extends InheritedWidget {
  const WatchFilterScope({super.key, required this.home, required this.search, required super.child});
  final ValueNotifier<WatchFilter> home;
  final ValueNotifier<WatchFilter> search;

  static WatchFilterScope? maybeOf(BuildContext c) => c.getInheritedWidgetOfExactType<WatchFilterScope>();

  @override
  bool updateShouldNotify(WatchFilterScope old) => old.home != home || old.search != search;
}

/// What the menus offer for this profile's enabled addons.
WatchFilterPlan watchFilterPlan(Store s) => WatchFilterPlan.of([for (final a in s.watchAddons(enabledOnly: true)) (a.id, a.manifest)]);

/// How long picks must rest before the grid follows them, so several quick
/// presses make one request.
const watchFilterWait = Duration(milliseconds: 250);

/// A page with the filter menus: its choice, what the menus offer, and the
/// feed of the filtered grid while one shows.
mixin WatchFiltering<T extends StatefulWidget> on State<T> {
  ValueNotifier<WatchFilter>? _choice;
  ValueNotifier<WatchFilter>? _own;
  WatchFilter _rested = WatchFilter.none;
  Timer? _wait;
  WatchFilterPlan plan = WatchFilterPlan.empty;
  WatchGridFeed? feed;

  /// Which of the frame's choices this page keeps.
  ValueNotifier<WatchFilter> choiceIn(WatchFilterScope scope);

  /// The choice as the menus show it, with anything the addons no longer
  /// offer left out.
  WatchFilter get filter => plan.shown ? plan.fit(_choice?.value ?? WatchFilter.none) : WatchFilter.none;
  set filter(WatchFilter f) => _choice?.value = f;

  /// The choice once picks have rested for [watchFilterWait]. Whether the
  /// grid shows, its heading and its titles follow this one.
  WatchFilter get settled => plan.shown ? plan.fit(_rested) : WatchFilter.none;

  /// The choice the grid shows now, or none while it should not show.
  WatchFilter get gridFilter => settled;

  /// Told when [settled] moved on, after the grid's lists followed.
  void settledChanged() {}

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_choice == null) {
      final scope = WatchFilterScope.maybeOf(context);
      _choice = (scope != null ? choiceIn(scope) : (_own = ValueNotifier(WatchFilter.none)))..addListener(_chose);
      _rested = _choice!.value;
    }
    plan = watchFilterPlan(context.store);
    syncFeed();
  }

  // The pills follow at once; the grid once the picks rest.
  void _chose() {
    if (!mounted) return;
    setState(() {});
    _wait?.cancel();
    _wait = Timer(watchFilterWait, () {
      if (!mounted) return;
      setState(() {
        _rested = _choice?.value ?? WatchFilter.none;
        syncFeed();
      });
      settledChanged();
    });
  }

  /// Starts a feed when the grid's lists change, and drops the old one.
  void syncFeed() {
    final sources = plan.sources(gridFilter);
    final key = sources.map((s) => s.key).join(' ');
    if ((feed?.key ?? '') == key) return;
    feed?.dispose();
    feed = sources.isEmpty ? null : WatchGridFeed(context.storeOnce, sources);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _choice?.removeListener(_chose);
    _own?.dispose();
    feed?.dispose();
    super.dispose();
  }
}

/// Type, Service, Genre, Holiday and Year as pills, each opening a short list under it,
/// then Clear once anything is picked. A pill with picks turns light. Each
/// list's rows turn on and off and the list stays open, so several can be
/// picked: any of them within a menu, and every menu at once. [typing] hides
/// Service, Holiday and Anime, which typed results can't be narrowed by. Year is
/// one choice, so its list closes on it.
class WatchFilterBar extends StatefulWidget {
  const WatchFilterBar({super.key, required this.plan, required this.filter, required this.onChanged, this.onClear, this.typing = false, this.center = false, this.firstNode, this.places = false});

  /// Library and Downloads beside the menus (Movies' Home on a PC: the owner, 2026-12-02).
  final bool places;
  final WatchFilterPlan plan;
  final WatchFilter filter;
  final ValueChanged<WatchFilter> onChanged;

  /// Clear, when it must do more than set every menu back to any.
  final VoidCallback? onClear;
  final bool typing;
  final bool center;

  /// Given to the Type pill, so a page can send focus up to the menus.
  final FocusNode? firstNode;
  @override
  State<WatchFilterBar> createState() => _WatchFilterBarState();
}

class _WatchFilterBarState extends State<WatchFilterBar> {
  final _own = FocusNode(debugLabel: 'watch filter type');
  final _service = FocusNode(debugLabel: 'watch filter service');
  final _genre = FocusNode(debugLabel: 'watch filter genre');
  final _holiday = FocusNode(debugLabel: 'watch filter holiday');
  final _year = FocusNode(debugLabel: 'watch filter year');
  final _clear = FocusNode(debugLabel: 'watch filter clear');

  FocusNode get _type => widget.firstNode ?? _own;

  @override
  void dispose() {
    _own.dispose();
    _service.dispose();
    _genre.dispose();
    _holiday.dispose();
    _year.dispose();
    _clear.dispose();
    super.dispose();
  }

  // The page may rebuild around the bar after a pick, so a remote is put back
  // on the pill it used, or on Type when Clear went away.
  void _refocus(FocusNode n) {
    if (!isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (n.context != null ? n : _type).requestFocus();
    });
  }

  // Opens a menu whose rows turn on and off. Each press changes the choice at
  // once, from the one the list last made, so the page behind follows.
  Future<void> _open(BuildContext at, FocusNode node, String name, List<String> labels, Set<int> Function(WatchFilter f) on, WatchFilter Function(WatchFilter f, int i) flip) async {
    var live = widget.filter;
    await showWatchChecks(
      at,
      labels: labels,
      name: name,
      on: on(live),
      toggle: (i) {
        live = flip(live, i);
        widget.onChanged(live);
        return on(live);
      },
    );
    if (mounted) _refocus(node);
  }

  Future<void> _openYears(BuildContext at) async {
    final years = watchYears(DateTime.now());
    final i = await showWatchMenu(at, labels: ['Any year', ...years], current: years.indexOf(widget.filter.year) + 1, name: 'Year');
    if (!mounted) return;
    if (i != null) widget.onChanged(widget.filter.copy(year: i == 0 ? '' : years[i - 1]));
    _refocus(_year);
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final holidays = watchHolidaysFrom(DateTime.now());
    final f = widget.filter;
    final kinds = plan.kinds;
    final services = widget.typing ? const <(String, String)>[] : plan.services(f);
    final genres = plan.genres(f, typing: widget.typing);
    final pills = <Widget>[
      _MenuPill(
        key: const ValueKey('watch filter type'),
        label: f.kind.label,
        on: f.kind != WatchKind.all,
        node: _type,
        onTap: (at) => _open(
          at,
          _type,
          'Type',
          [for (final k in kinds) k.label],
          (f) => {for (final (i, k) in kinds.indexed) if (k == WatchKind.all ? f.types.isEmpty : f.types.contains(k.types.single)) i},
          (f, i) => kinds[i] == WatchKind.all ? f.copy(types: const {}) : f.flipType(kinds[i].types.single),
        ),
      ),
      if (plan.hasServices && !widget.typing)
        _MenuPill(
          key: const ValueKey('watch filter service'),
          label: plan.serviceLabel(f),
          on: f.services.isNotEmpty,
          node: _service,
          onTap: (at) => _open(
            at,
            _service,
            'Service',
            ['Any service', for (final s in services) s.$2],
            (f) => f.services.isEmpty ? {0} : {for (final (i, s) in services.indexed) if (f.services.contains(s.$1)) i + 1},
            (f, i) => i == 0 ? f.copy(services: const {}) : f.flipService(services[i - 1].$1),
          ),
        ),
      if (genres.isNotEmpty)
        _MenuPill(
          key: const ValueKey('watch filter genre'),
          label: plan.genreLabel(f),
          on: f.genres.isNotEmpty,
          node: _genre,
          onTap: (at) => _open(
            at,
            _genre,
            'Genre',
            ['Any genre', ...genres],
            (f) => f.genres.isEmpty ? {0} : {for (final (i, g) in genres.indexed) if (f.genres.contains(g)) i + 1},
            (f, i) => i == 0 ? f.copy(genres: const {}) : f.flipGenre(genres[i - 1]),
          ),
        ),
      if (plan.hasServices && !widget.typing)
        _MenuPill(
          key: const ValueKey('watch filter holiday'),
          label: plan.holidayLabel(f),
          on: f.holidays.isNotEmpty,
          node: _holiday,
          onTap: (at) => _open(
            at,
            _holiday,
            'Holiday',
            ['Any time', for (final h in holidays) h.label],
            (f) => f.holidays.isEmpty ? {0} : {for (final (i, h) in holidays.indexed) if (f.holidays.contains(h.id)) i + 1},
            (f, i) => i == 0 ? f.copy(holidays: const {}) : f.flipHoliday(holidays[i - 1].id),
          ),
        ),
      if (plan.hasServices) _MenuPill(key: const ValueKey('watch filter year'), label: plan.yearLabel(f), on: f.year.isNotEmpty, node: _year, onTap: _openYears),
      if (!f.isEmpty)
        WPill(
          'Clear',
          key: const ValueKey('watch filter clear'),
          icon: Icons.close_rounded,
          focusNode: _clear,
          onTap: () {
            widget.onClear != null ? widget.onClear!() : widget.onChanged(WatchFilter.none);
            _refocus(_type);
          },
        ),
    ];
    if (widget.places && !isTv) {
      pills.addAll([
        WPill('Library', key: const ValueKey('watch place library'), icon: Icons.bookmark_outline_rounded, onTap: () => context.go('/watch/library')),
        WPill('Calendar', key: const ValueKey('watch place calendar'), icon: Icons.calendar_month_outlined, onTap: () => context.go('/watch/calendar')),
        WPill('Sagas', key: const ValueKey('watch place sagas'), icon: Icons.route_outlined, onTap: () => context.go('/watch/sagas')),
        WPill('Downloads', key: const ValueKey('watch place downloads'), icon: Icons.download_outlined, onTap: () => context.go('/watch/downloads')),
      ]);
    }
    return Wrap(alignment: widget.center ? WrapAlignment.center : WrapAlignment.start, spacing: 10, runSpacing: 10, children: pills);
  }
}

/// A rounded pill with a chevron that opens its list.
class _MenuPill extends StatelessWidget {
  const _MenuPill({super.key, required this.label, required this.on, required this.node, required this.onTap});
  final String label;
  final bool on;
  final FocusNode node;
  final void Function(BuildContext at) onTap;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (at) => Semantics(
      button: true,
      selected: on,
      child: WFocus(
        onTap: () => onTap(at),
        focusNode: node,
        radius: 999,
        grow: 1.03,
        builder: (_, lit) => AnimatedContainer(
          duration: motion(context, W0.focus),
          padding: const EdgeInsets.fromLTRB(18, 11, 12, 11),
          decoration: BoxDecoration(color: on ? W0.accent : (lit ? const Color(0x33FFFFFF) : const Color(0x1FFFFFFF)), borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600, c: on ? W0.onAccent : W0.text))),
              const SizedBox(width: 4),
              Icon(Icons.expand_more_rounded, size: 20, color: on ? W0.onAccent : W0.text2),
            ],
          ),
        ),
      ),
    ),
  );
}
