import 'package:flutter/material.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show isTv;
import 'game_card.dart';

/// Every sport, with the ones the user hid marked. Pressing one hides it or
/// brings it back to the Sports page. Leagues have their own Customize, from
/// a right click on Leagues in a sport's row of leagues, or holding OK there.
class HiddenSportsDialog extends StatefulWidget {
  const HiddenSportsDialog({super.key});
  @override
  State<HiddenSportsDialog> createState() => _HiddenSportsState();
}

class _HiddenSportsState extends State<HiddenSportsDialog> {
  // Hidden ones first, so bringing one back is near the top. The order holds
  // while the dialog is open, so a pressed row stays under the pointer, or
  // under a remote's focus.
  late final List<String> _order = () {
    final hidden = context.storeOnce.hiddenSports.toSet();
    final all = [...sports, ...unscheduledSports];
    return [...all.where(hidden.contains), ...all.where((x) => !hidden.contains(x))];
  }();

  // A rim on a remote, like every other row, where a plain ink well only tints.
  Widget _row(BuildContext context, String sport, bool hidden) => Card0(
    key: ValueKey(sport),
    onTap: () => context.storeOnce.setSportHidden(sport, !hidden),
    radius: 10,
    color: Colors.transparent,
    hoverColor: Ink0.raised,
    pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    child: Row(
        children: [
          Icon(sportIcon(sport), size: 19, color: hidden ? Ink0.faint : Ink0.dim),
          const SizedBox(width: 12),
          Expanded(child: Text(sport, style: ts(15, w: FontWeight.w500, c: hidden ? Ink0.faint : Ink0.text))),
          Text(hidden ? 'Hidden' : 'Shown', style: ts(13, c: hidden ? Ink0.faint : Ink0.dim)),
          const SizedBox(width: 10),
          Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 19, color: hidden ? Ink0.faint : context.accent),
        ],
      ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final hidden = s.hiddenSports.toSet();
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 460,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hide sports', style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Press a sport to hide it or bring it back. A hidden sport leaves the tabs and the All page. For a sport\'s leagues, ${isTv ? 'hold OK on Leagues on its page, or use Customize' : 'right-click Leagues on its page'}.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 14),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  // Room for a lit row's rim.
                  padding: tvListPad,
                  children: [for (final sport in _order) _row(context, sport, hidden.contains(sport))],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (hidden.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        for (final sport in hidden) {
                          s.setSportHidden(sport, false);
                        }
                      },
                      child: Text('Show all', style: ts(14.5, c: Ink0.dim)),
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
}

/// A small menu at the pointer, or under the item in [c] for a remote.
Future<int?> menuAt(BuildContext c, Offset? at, List<(IconData, String)> items) {
  // Measured from the overlay, because the TV canvas is scaled.
  final over = Overlay.of(c, rootOverlay: true).context.findRenderObject()! as RenderBox;
  if (at == null) {
    final box = c.findRenderObject()! as RenderBox;
    at = box.localToGlobal(box.size.bottomLeft(const Offset(0, 6)), ancestor: over);
  }
  final size = over.size;
  return showMenu<int>(
    context: c,
    useRootNavigator: true,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Ink0.line)),
    position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
    items: [
      for (final (i, (icon, text)) in items.indexed)
        PopupMenuItem(
          value: i,
          height: 42,
          child: Row(
            children: [
              Icon(icon, size: 18, color: Ink0.dim),
              const SizedBox(width: 12),
              Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: ts(14.5))),
            ],
          ),
        ),
    ],
  );
}
