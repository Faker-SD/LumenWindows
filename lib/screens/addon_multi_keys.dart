import 'package:flutter/material.dart';

import '../ui/look.dart';
import 'addon_multi.dart';

// Ways into Multi: Sports' round key, a player's Multi key and a source's Multi (the owner, 2026-12-06 and 07).

const _orange = Color(0xFFFF6A3D);

/// Something live (a game, a channel): not a film, a series or an anime.
bool liveKind(String type) => !const {'movie', 'series', 'anime'}.contains(type);

/// A game to start Multi with: what a player or a source's Multi hands over.
class MultiStart {
  const MultiStart(this.label, this.url, this.type, this.id);
  final String label, url, type, id;
}

/// From a player: it closes, and Multi opens with its game in, + Add a game beside it (the owner, 2026-12-07).
void openAddonMulti(BuildContext context, MultiStart first) {
  final nav = Navigator.of(context, rootNavigator: true);
  Navigator.of(context).pop();
  nav.push(MaterialPageRoute(builder: (_) => AddonMultiScreen(first: first)));
}

/// The small Multi key on a source or a player's bar.
class MultiChip extends StatelessWidget {
  const MultiChip({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Watch in Multi, with other games',
    child: Material(
      color: Colors.transparent,
      shape: const StadiumBorder(side: BorderSide(color: _orange, width: 1.5)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        hoverColor: _orange.withValues(alpha: 0.25),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.grid_view_rounded, size: 15, color: Colors.white),
              const SizedBox(width: 6),
              Text('Multi', style: ts(13, w: FontWeight.w800)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The round orange key at the top of Sports.
class AddonMultiKey extends StatelessWidget {
  const AddonMultiKey({super.key, this.before});

  /// Told first, so a preview lets go of its stream.
  final VoidCallback? before;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Multi: several games at once',
    // as the other keys at rest, orange under the mouse (the owner, 2026-12-07: too strong)
    child: Material(
      color: Ink0.panel,
      shape: const CircleBorder(side: BorderSide(color: Color(0x33FFFFFF))),
      child: InkWell(
        customBorder: const CircleBorder(),
        hoverColor: _orange,
        onTap: () {
          before?.call();
          Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const AddonMultiScreen()));
        },
        child: const SizedBox(width: 38, height: 38, child: Icon(Icons.grid_view_rounded, size: 19, color: Colors.white)),
      ),
    ),
  );
}

