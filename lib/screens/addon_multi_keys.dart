import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/data/player_prefs.dart';
import '../core/engine.dart' show BufferSize;
import '../core/knobs.dart' show videoHwdec, videoOutput, videoSimple;
import '../core/popout_open.dart';
import '../core/popout_wire.dart';
import '../core/store.dart';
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

/// A game can go to its own window, on Windows: the pop-out window (ADR 0017) as a plain one.
bool get gameWindows => Platform.isWindows;

/// The games in their own windows, kept so their pipes stay open; each closes itself when Lumen does.
final _gameWindows = <PopLink>[];

/// Starts a window of its own playing this game, to drag to another screen and fill with two clicks (the owner,
/// 2026-12-07: two monitors, one Lumen). The link goes only over the window's pipe, as the pop-out's does. False
/// when the window would not start.
Future<bool> openGameWindow(Store s, String label, String url) async {
  final PopLink link;
  try {
    link = await PopChild.start();
  } catch (_) {
    return false;
  }
  _gameWindows.add(link);
  link.messages.listen(
    (m) {
      if (m.type == PopFrom.closed || m.type == PopFrom.expand) _gameWindows.remove(link);
    },
    onDone: () => _gameWindows.remove(link),
    onError: (_) => _gameWindows.remove(link),
  );
  link.send(
    PopOpen(
      url: url,
      title: label,
      props: s.playerPrefs.engineProps(live: true),
      hwdec: videoHwdec,
      output: videoOutput,
      simple: videoSimple,
      buffer: s.pref('player.buffer') ?? BufferSize.standard.name,
      game: true,
    ).toMsg(),
  );
  return true;
}
