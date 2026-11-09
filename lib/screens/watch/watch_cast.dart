import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart' show CastMember;
import '../../core/addons/watch_cast.dart' show castSearchLink;
import '../../core/device.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_title_more.dart' show initials, watchDecode, watchOpenLink;

// Who is in the episode or film playing, while it is paused, laid out as Prime
// Video does (the owner's call, 2026-11-06): a row of large portrait cards on
// the pause screen, and on a PC a light list on a shade at the left while the
// controls are up. Clicking someone, there or in a title's Cast row,
// searches their name on Google in the browser. Data: core/data/cast_data.dart.

/// People on the pause screen's row.
const pauseCastShown = 6;

/// People in the panel beside the controls. More scroll.
const sideCastShown = 12;

/// The pause screen leaves out who is in it below this height, where it would
/// not fit under the title and about text.
const pauseCastLeast = 560.0;

/// From this height the pause screen's cards are their full size.
const pauseCastTall = 820.0;

/// A person's photo is a portrait, three across to four down, as Prime Video's.
const castPhotoRatio = 4 / 3;

const _sideFace = 40.0;
const _sideW = 320.0;

/// How far across the picture the panel's shade reaches, at most.
const _shadeW = 620.0;

// What the panel keeps clear of: the title at the top left, and the timeline
// and keys at the bottom, with the Skip intro card above them. Then its own
// heading, and one row.
const _sideTop = 130.0;
const _sideBottom = 205.0;
const _sideHead = 40.0;
const _sideRow = _sideFace * castPhotoRatio + 12;

String castHeading({required bool film}) => film ? 'In this film' : 'In this episode';

/// A portrait photo with rounded corners, or the person's initials on a dark
/// card. [width] across, [castPhotoRatio] times that down.
class _Face extends StatelessWidget {
  const _Face(this.c, this.width);
  final CastMember c;
  final double width;
  @override
  Widget build(BuildContext context) {
    final letters = Container(
      alignment: Alignment.center,
      color: W0.card,
      child: Text(
        initials(c.name),
        style: wt(width * 0.32, w: FontWeight.w700, c: W0.text2),
      ),
    );
    final photo = webArt(c.photo);
    final height = width * castPhotoRatio;
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: W0.card, borderRadius: BorderRadius.circular(width >= 80 ? 10 : 6)),
      child: photo == null ? letters : NetImage(photo, width: width, height: height, cacheWidth: watchDecode(context, width), failed: letters),
    );
  }
}

/// The pause screen's "In this episode" row, as Prime Video's: up to
/// [pauseCastShown] large portrait cards, the name in bold below each and the
/// part under it. Smaller cards on a short window.
class PauseCastRow extends StatelessWidget {
  const PauseCastRow({super.key, required this.people, required this.film});
  final List<CastMember> people;
  final bool film;
  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();
    final face = MediaQuery.sizeOf(context).height >= pauseCastTall ? 108.0 : 84.0;
    final cell = face + 16;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          castHeading(film: film),
          style: wt(16, w: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (_, box) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // As many as the width has room for, in a narrow window.
              for (final c in people.take((box.maxWidth / cell).floor().clamp(1, pauseCastShown)))
                Container(
                  width: face,
                  margin: EdgeInsets.only(right: cell - face),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Face(c, face),
                      const SizedBox(height: 8),
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: wt(14, w: FontWeight.w700),
                      ),
                      if (c.character != null)
                        Text(
                          c.character!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: wt(12.5, c: W0.text2),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// On a PC, paused with the controls up: who is in it, as Prime Video shows
/// it. No box: the picture darkens toward the left, and a light list sits on
/// it between the title and the controls. Each person can be clicked to search
/// their name. It fades in when [shown] and out when not, and scrolls when
/// more people are known than fit.
class CastSide extends StatelessWidget {
  const CastSide({super.key, required this.people, required this.film, required this.shown});
  final List<CastMember> people;
  final bool film;
  final bool shown;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxHeight - _sideTop - _sideBottom;
      final few = people.take(sideCastShown).toList();
      if (few.length < 2 || room < _sideHead + _sideRow * 2) return const SizedBox.shrink();
      final shade = (MediaQuery.sizeOf(context).width * 0.45).clamp(_sideW + 40, _shadeW);
      return IgnorePointer(
        ignoring: !shown,
        child: ExcludeFocus(
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: motion(context, W0.enter),
            curve: W0.curve,
            child: SizedBox(
              width: shade,
              child: Stack(
                children: [
                  // The shade, which the picture shows through toward the right.
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [Color(0xD90A0A0C), Color(0x8C0A0A0C), Color(0x000A0A0C)], stops: [0, 0.55, 1]),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: _sideTop),
                    child: Container(
                      width: _sideW,
                      constraints: BoxConstraints(maxHeight: room),
                      padding: const EdgeInsets.fromLTRB(40, 0, 12, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              castHeading(film: film),
                              style: wt(15, w: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Flexible(
                            child: ListView(
                              shrinkWrap: true,
                              padding: const EdgeInsets.only(right: 8),
                              children: [for (final c in few) _SideRow(c)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// One person in the panel: photo, name and part, lit under the mouse.
class _SideRow extends StatefulWidget {
  const _SideRow(this.c);
  final CastMember c;
  @override
  State<_SideRow> createState() => _SideRowState();
}

class _SideRowState extends State<_SideRow> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Tooltip(
      message: 'Search ${c.name} on Google',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: GestureDetector(
          key: ValueKey('watch cast person ${c.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => searchPerson(c.name),
          child: AnimatedContainer(
            duration: motion(context, W0.focus),
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: _over ? const Color(0x1AFFFFFF) : Colors.transparent, borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                _Face(c, _sideFace),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: wt(15, w: FontWeight.w700),
                      ),
                      if (c.character != null)
                        Text(
                          c.character!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: wt(13, c: W0.text2),
                        ),
                    ],
                  ),
                ),
                AnimatedOpacity(
                  opacity: _over ? 1 : 0,
                  duration: motion(context, W0.focus),
                  child: const Icon(Icons.open_in_new_rounded, size: 16, color: W0.text2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Searches [name] on Google in the person's browser.
Future<void> searchPerson(String name) => watchOpenLink(castSearchLink(name));

/// The column is a PC's only: on a TV, whose controls fill more of a smaller
/// screen, who is in it shows on the pause screen alone.
bool get castSideFits => !isTv;
