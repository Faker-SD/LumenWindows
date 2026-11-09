import 'package:flutter/material.dart';

import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'game_card.dart';
import 'player.dart';

/// What the user's own channels and guide say about a sport. This is how a
/// sport with no score feed still gets found, and it backs up the ones that do.
class OnYourGuide extends StatefulWidget {
  const OnYourGuide(this.sport, {super.key, this.alone = false});
  final String sport;

  /// Nothing else is on the page, so an empty answer has to say so.
  final bool alone;
  @override
  State<OnYourGuide> createState() => _GuideState();
}

class _GuideState extends State<OnYourGuide> {
  // A sport already read shows at once, and is read again behind it.
  final _read = <String, SportGuide>{};
  int _asks = 0;

  String get sport => widget.sport;
  bool get alone => widget.alone;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(OnYourGuide old) {
    super.didUpdateWidget(old);
    if (old.sport != sport) _ask();
  }

  Future<void> _ask() async {
    final asked = sport;
    final ask = ++_asks;
    final s = context.storeOnce;
    try {
      final got = await sportGuideAway(s.dbPath, asked);
      if (mounted && ask == _asks) setState(() => _read[asked] = got);
    } catch (_) {
      // The games above still stand without this.
    }
  }

  Widget _row(BuildContext context, Row0 r) {
    final start = r['start_at'] as int;
    final on = start <= nowS();
    return Card0(
      onTap: () => playChannel(context, r['id'] as String),
      radius: 0,
      color: Colors.transparent,
      hoverColor: Ink0.raised,
      pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          Logo0(r['logo'] as String?, '${r['channel']}', size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5)),
                Text('${r['channel']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (on) ...[const LiveDot(size: 6), const SizedBox(width: 6)],
          Text(on ? 'On now' : gameWhen(start), style: ts(13, c: on ? Ink0.live : Ink0.dim)),
        ],
      ),
    );
  }

  Widget _channel(BuildContext context, Row0 c) => SizedBox(
    width: 220,
    child: Card0(
      onTap: () => playChannel(context, c['id'] as String),
      radius: 12,
      pad: const EdgeInsets.all(10),
      child: Row(
        children: [
          Logo0(c['logo'] as String?, '${c['title']}', size: 30),
          const SizedBox(width: 10),
          Expanded(child: Text('${c['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final got = _read[sport];
    if (got == null) return const SizedBox.shrink();
    final shows = got.shows;
    final channels = got.channels;
    if (shows.isEmpty && channels.isEmpty) {
      if (!alone) return const SizedBox.shrink();
      return SizedBox(height: 320, child: Blank('Nothing found for ${sport.toLowerCase()}', 'No channel name or guide listing mentions it right now. Add a source with a guide and it will appear here.'));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shows.isNotEmpty) ...[
            const Section('On your guide'),
            Group0(inset: 60, children: [for (final r in shows) _row(context, r)]),
          ],
          if (channels.isNotEmpty) ...[
            Section('${sport == 'Fighting' ? 'Fight' : sport} channels'),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final c in channels) _channel(context, c)]),
          ],
        ],
      ),
    );
  }
}
