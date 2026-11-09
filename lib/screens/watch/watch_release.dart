import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/vesper_catalog_meta.dart' show imdbIdPattern;
import '../../core/addons/watch_release.dart';
import '../../core/data/release_data.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

/// A film that is only in cinemas, or not out yet, says so: a tag and when it
/// comes to streaming. Nothing shows for a series, an older film, or while
/// the dates are unknown, so nothing moves on a page that has no notice.
class WatchReleaseNote extends StatefulWidget {
  const WatchReleaseNote(this.m, {super.key, this.size = 15, this.top = 0});
  final Meta m;

  /// The line's text size, as the page's own.
  final double size;

  /// Room above the notice, when there is one.
  final double top;
  @override
  State<WatchReleaseNote> createState() => _WatchReleaseNoteState();
}

class _WatchReleaseNoteState extends State<WatchReleaseNote> {
  ({String tag, String line})? _note;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(WatchReleaseNote old) {
    super.didUpdateWidget(old);
    if (old.m.id != widget.m.id) {
      _note = null;
      _ask();
    }
  }

  Future<void> _ask() async {
    final m = widget.m;
    final note = await _noteFor(context, m, released: m.released);
    if (mounted && note != null && widget.m.id == m.id) setState(() => _note = note);
  }

  @override
  Widget build(BuildContext context) {
    final n = _note;
    if (n == null) return const SizedBox.shrink();
    final s = widget.size;
    return Padding(
      padding: EdgeInsets.only(top: widget.top),
      child: Semantics(
        container: true,
        label: '${n.tag}. ${n.line}',
        child: ExcludeSemantics(
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: s * 0.6, vertical: s * 0.25),
                decoration: BoxDecoration(color: W0.accent, borderRadius: BorderRadius.circular(6)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.theaters_rounded, size: s * 1.05, color: W0.onAccent),
                    SizedBox(width: s * 0.35),
                    Text(n.tag, style: wt(s * 0.9, w: FontWeight.w700, c: W0.onAccent)),
                  ],
                ),
              ),
              Text(n.line, style: wt(s, w: FontWeight.w600, c: W0.text2)),
            ],
          ),
        ),
      ),
    );
  }
}

// What a recent film's page or poster says, or null. Only films that could
// still be in cinemas are asked about, once a run each.
Future<({String tag, String line})?> _noteFor(BuildContext context, MetaPreview m, {String? released}) async {
  final now = DateTime.now().toUtc();
  if (m.type != 'movie' || !imdbIdPattern.hasMatch(m.id) || !mayBeInCinemas(released, m.releaseInfo, now)) return null;
  final r = await context.storeOnce.filmRelease(m.id);
  return r == null ? null : releaseNote(r, now);
}

/// The same tag, small, on a film's poster in a row, a grid or search:
/// "In cinemas", "Coming to cinemas" or "Coming soon". Nothing otherwise.
class WatchCinemaTag extends StatefulWidget {
  const WatchCinemaTag(this.m, {super.key});
  final MetaPreview m;
  @override
  State<WatchCinemaTag> createState() => _WatchCinemaTagState();
}

class _WatchCinemaTagState extends State<WatchCinemaTag> {
  String? _tag;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(WatchCinemaTag old) {
    super.didUpdateWidget(old);
    if (old.m.id != widget.m.id) {
      _tag = null;
      _ask();
    }
  }

  Future<void> _ask() async {
    final m = widget.m;
    final note = await _noteFor(context, m);
    if (mounted && note != null && widget.m.id == m.id) setState(() => _tag = note.tag);
  }

  @override
  Widget build(BuildContext context) {
    final t = _tag;
    if (t == null) return const SizedBox.shrink();
    return Container(
      key: ValueKey('watch cinema tag ${widget.m.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: W0.accent, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.theaters_rounded, size: 12, color: W0.onAccent),
          const SizedBox(width: 4),
          Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(11, w: FontWeight.w700, c: W0.onAccent))),
        ],
      ),
    );
  }
}
