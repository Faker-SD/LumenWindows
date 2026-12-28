import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/addons/watch_streams.dart';
import '../../ui/look.dart';

/// How long the pointer rests on, or the remote stays on, a film or an
/// episode before its streams are asked for ahead. Tier 2: long enough that
/// sweeping across a row asks nothing, short enough to beat most clicks.
const streamsAheadDelay = Duration(milliseconds: 300);

/// Wraps whatever opens a film's or an episode's streams, such as Play or an
/// episode card. When the pointer rests on it, or the remote focuses it,
/// the streams start loading, so the list is often ready on click. The store
/// caps how many are asked at once.
class StreamsAhead extends StatefulWidget {
  const StreamsAhead({super.key, required this.type, required this.id, this.videoId, this.atOnce = false, required this.child});
  final String type;
  final String id;

  /// The episode, for a series.
  final String? videoId;

  /// Asked as it shows, not only when the pointer rests on it: a title's own Play (the owner, 2026-12-28: a bit quicker).
  final bool atOnce;
  final Widget child;

  @override
  State<StreamsAhead> createState() => _StreamsAheadState();
}

class _StreamsAheadState extends State<StreamsAhead> {
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (widget.atOnce) _near(true);
  }

  @override
  void didUpdateWidget(StreamsAhead old) {
    super.didUpdateWidget(old);
    if (widget.atOnce && (old.id != widget.id || old.videoId != widget.videoId)) _near(true);
  }

  void _near(bool on) {
    // the pointer leaving Play doesn't undo what its page asked for
    if (!on && widget.atOnce) return;
    _wait?.cancel();
    _wait = !on
        ? null
        : Timer(streamsAheadDelay, () {
            if (mounted) context.storeOnce.streamsAhead(widget.type, widget.videoId ?? widget.id);
          });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    onEnter: (_) => _near(true),
    onExit: (_) => _near(false),
    child: Focus(canRequestFocus: false, skipTraversal: true, onFocusChange: _near, child: widget.child),
  );
}
