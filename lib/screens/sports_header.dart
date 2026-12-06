import 'package:flutter/material.dart';

import '../ui/look.dart';
import '../ui/tv.dart';
import 'page_search.dart';
import 'sports_board.dart' show sportsLookPref;
import 'sports_competitions.dart';
import 'sports_refresh.dart';

// Below these widths the header gives up words, then the search box itself.
const _iconsBelow = 1100.0;
const _menuBelow = 760.0;

/// The Sports page's top bar: the title and a wide search on the left, and on
/// the right two quiet round keys (refresh, hide scores), Pick for Multi, and
/// one Customize menu for favorites, hidden sports and section order. It gives
/// up words before it would crowd the search, and a narrow window keeps the
/// rest behind a menu. A TV names every key, since a remote reads labels.
class SportsHeader extends StatefulWidget {
  const SportsHeader({
    super.key,
    required this.find,
    required this.onSearch,
    required this.hideScores,
    required this.onHideScores,
    required this.picking,
    required this.onPicking,
    required this.hidden,
    required this.onFavorites,
    required this.onHideSports,
    required this.onArrange,
    this.onLook,
  });
  final TextEditingController find;
  final ValueChanged<String> onSearch;
  final bool hideScores;
  final VoidCallback onHideScores;
  final bool picking;
  final VoidCallback onPicking;

  /// How many sports are hidden, shown beside Hide sports.
  final int hidden;
  final VoidCallback onFavorites;
  final VoidCallback onHideSports;
  final VoidCallback onArrange;

  /// The board, as on Lumen's TV and phone (the owner, 2026-12-05).
  final VoidCallback? onLook;

  @override
  State<SportsHeader> createState() => _SportsHeaderState();
}

class _SportsHeaderState extends State<SportsHeader> {
  // A narrow window opens its search over the title.
  bool _searching = false;

  String get _hiddenLabel => widget.hidden == 0 ? 'Hide sports' : 'Hide sports  ${widget.hidden}';

  Widget get _search => PageSearch(hint: 'Find a game or team', controller: widget.find, onSearch: widget.onSearch);

  PopupMenuItem<VoidCallback> _item(String label, IconData icon, VoidCallback run, {bool on = false}) => PopupMenuItem(
    value: run,
    height: 42,
    child: Row(
      children: [
        Icon(icon, size: 18, color: on ? context.accent : Ink0.dim),
        const SizedBox(width: 12),
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5))),
      ],
    ),
  );

  List<PopupMenuItem<VoidCallback>> get _customize => [
    _item('Choose competitions', Icons.playlist_add_check_rounded, () => showChooseCompetitions(context)),
    _item('Favorite teams', Icons.star_outline_rounded, widget.onFavorites),
    _item(_hiddenLabel, Icons.visibility_off_outlined, widget.onHideSports, on: widget.hidden > 0),
    _item('Arrange sections', Icons.swap_vert_rounded, widget.onArrange),
  ];

  Future<void> _menu(BuildContext c, List<PopupMenuItem<VoidCallback>> items) async {
    final run = await showMenuBelow<VoidCallback>(c, items);
    if (run != null && mounted) run();
  }

  Widget _round(IconData icon, String tip, VoidCallback onTap, {bool on = false}) => Tooltip(
    message: tip,
    child: Card0(
      onTap: onTap,
      instant: true,
      radius: 19,
      pad: const EdgeInsets.all(9),
      color: on ? context.accent.withValues(alpha: 0.18) : Colors.transparent,
      edge: on ? context.accent.withValues(alpha: 0.6) : Ink0.line,
      child: Icon(icon, size: 18, color: on ? context.accent : Ink0.text),
    ),
  );

  Widget get _hideScoresKey => _round(widget.hideScores ? Icons.visibility_off_outlined : Icons.visibility_outlined, widget.hideScores ? 'Show scores' : 'Hide scores', widget.onHideScores, on: widget.hideScores);

  // A TV keeps one row of named keys after the search, as before.
  Widget _tv() => Padding(
    padding: const EdgeInsets.fromLTRB(28, 8, 28, 4),
    child: Row(
      children: [
        Flexible(flex: 2, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: Padding(padding: const EdgeInsets.only(right: 12), child: _search))),
        Flexible(
          flex: 5,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              const RefreshScoresKey(),
              Tag('Hide scores', icon: widget.hideScores ? Icons.visibility_off_outlined : Icons.visibility_outlined, on: widget.hideScores, onTap: widget.onHideScores),
              Tag('Favorites', icon: Icons.star_outline_rounded, onTap: widget.onFavorites),
              Tag('Pick for Multi', icon: Icons.grid_view_outlined, on: widget.picking, onTap: widget.onPicking),
              Tag(_hiddenLabel, icon: Icons.visibility_off_outlined, on: widget.hidden > 0, onTap: widget.onHideSports),
              Tag('Customize', icon: Icons.tune_rounded, onTap: widget.onArrange),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (isTv) return _tv();
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 14),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          if (w < _menuBelow) return _narrow();
          final words = w >= _iconsBelow;
          return Row(
            children: [
              Text('Sports', style: titleStyle),
              const SizedBox(width: 20),
              // The keys sit right beside the search, as one group, not out at the far edge.
              Flexible(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: _search)),
              const SizedBox(width: 10),
              const RefreshScoresKey(),
              const SizedBox(width: 6),
              _hideScoresKey,
              const SizedBox(width: 10),
              words
                  ? Tag(widget.picking ? 'Done picking' : 'Pick for Multi', icon: Icons.grid_view_rounded, on: widget.picking, onTap: widget.onPicking)
                  : _round(Icons.grid_view_rounded, widget.picking ? 'Done picking' : 'Pick for Multi', widget.onPicking, on: widget.picking),
              const SizedBox(width: 8),
              Builder(
                builder: (c) => words
                    ? Tag('Customize', icon: Icons.tune_rounded, onTap: () => _menu(c, _customize))
                    : _round(Icons.tune_rounded, 'Customize', () => _menu(c, _customize), on: widget.hidden > 0),
              ),
              const SizedBox(width: 8),
              _round(Icons.swap_horiz_rounded, 'The new look', widget.onLook ?? () => context.storeOnce.setPref(sportsLookPref, 'board')),
            ],
          );
        },
      ),
    );
  }

  // Search opens over the title, and everything else sits behind one menu.
  Widget _narrow() {
    if (_searching) {
      return Row(
        children: [
          Expanded(child: _search),
          const SizedBox(width: 8),
          _round(Icons.close_rounded, 'Close search', () {
            widget.find.clear();
            widget.onSearch('');
            setState(() => _searching = false);
          }),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: Text('Sports', maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle)),
        _round(Icons.search_rounded, 'Find a game or team', () => setState(() => _searching = true)),
        const SizedBox(width: 6),
        const RefreshScoresKey(),
        const SizedBox(width: 6),
        Builder(
          builder: (c) => _round(Icons.more_horiz_rounded, 'More', () => _menu(c, [
            _item(widget.hideScores ? 'Show scores' : 'Hide scores', widget.hideScores ? Icons.visibility_off_outlined : Icons.visibility_outlined, widget.onHideScores, on: widget.hideScores),
            _item(widget.picking ? 'Done picking' : 'Pick for Multi', Icons.grid_view_rounded, widget.onPicking, on: widget.picking),
            ..._customize,
          ]), on: widget.picking || widget.hideScores),
        ),
      ],
    );
  }
}
