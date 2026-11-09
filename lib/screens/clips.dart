import 'package:flutter/material.dart';

import '../core/data/capture_data.dart';
import '../core/data/guide_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/watch_data.dart';
import '../core/db.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'page_search.dart';
import 'player.dart';
import 'source_page.dart' show askFirst, tell;

/// Recordings as things to watch. What is coming or running sits quietly above.
class CapturesScreen extends StatefulWidget {
  const CapturesScreen({super.key});
  @override
  State<CapturesScreen> createState() => _CapturesScreenState();
}

class _CapturesScreenState extends State<CapturesScreen> {
  List<Clip>? _clips;
  int _reads = 0;
  final _find = TextEditingController();
  String _q = '';

  // Recordings and clips share a page, shown one kind at a time.
  bool _showClips = false;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  // Runs again whenever the store moves, so a finished recording appears on its own.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.store;
    _read();
  }

  Future<void> _read() async {
    final n = ++_reads;
    final got = await context.storeOnce.clips();
    if (mounted && n == _reads) setState(() => _clips = got);
  }

  Future<void> _delete(Clip c) async {
    final s = context.storeOnce;
    final file = c.state == ClipState.ready;
    final ok = await askFirst(context, 'Delete ${c.title}?', file ? 'The recording is removed from this PC. This cannot be undone.' : 'This takes it off the list.', 'Delete');
    if (!ok) return;
    final gone = await s.deleteClip(c.id);
    if (!gone && mounted) tell(context, 'That file could not be deleted. It may be open in another app.');
  }

  Widget _waiting(Row0 r) {
    final on = r['state'] == 'recording';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          if (on) ...[const Icon(Icons.circle, size: 9, color: Ink0.live), const SizedBox(width: 8)],
          Expanded(child: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim))),
          const SizedBox(width: 12),
          Text(on ? 'Recording now' : '${dayName(r['start_at'] as int)}, ${clock(r['start_at'] as int)}', style: ts(13.5, c: Ink0.faint)),
          if (!on) TextButton(onPressed: () => context.storeOnce.cancelCapture(r['id'] as int), child: Text('Cancel', style: ts(13.5, c: Ink0.faint))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final soon = [
      if (!_showClips)
        for (final r in context.store.pendingCaptures())
          if (hasWords(_q, ['${r['title']}'])) r,
    ];
    final clips = _clips?.where((c) => c.isClip == _showClips && hasWords(_q, [c.title])).toList();
    final none = clips != null && clips.isEmpty && soon.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 30),
      children: [
        Row(
          children: [
            Text('Recordings', style: titleStyle),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 270),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: PageSearch(hint: 'Find a recording', controller: _find, onSearch: (t) => setState(() => _q = t))),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Tag('Recordings', on: !_showClips, onTap: () => setState(() => _showClips = false)),
            const SizedBox(width: 8),
            Tag('Clips', on: _showClips, onTap: () => setState(() => _showClips = true)),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          _showClips
              ? 'While a live channel plays, choose Clip to keep what you just watched, up to five minutes.'
              : (isTv ? 'Open the controls while watching and choose Record, or record a show from the Guide.' : 'Press R while watching to record, or record a show from the Guide. Files save to your Documents folder.'),
          style: ts(15, c: Ink0.dim),
        ),
        const SizedBox(height: 18),
        for (final r in soon) _waiting(r),
        if (soon.isNotEmpty) const SizedBox(height: 14),
        if (none)
          SizedBox(
            height: 320,
            child: _q.isNotEmpty
                ? Blank('No ${_showClips ? 'clips' : 'recordings'} match "$_q"', 'Try other words, or look everywhere.', action: SearchEverything(_q))
                : _showClips
                ? const Blank('No clips yet', 'Clips you save while watching appear here, ready to watch.')
                : const Blank('No recordings yet', 'Recordings you make appear here, ready to watch.'),
          ),
        for (final c in clips ?? const <Clip>[]) _ClipRow(c, onDelete: () => _delete(c)),
      ],
    );
  }
}

class _ClipRow extends StatelessWidget {
  const _ClipRow(this.c, {required this.onDelete});
  final Clip c;
  final VoidCallback onDelete;

  bool get _ready => c.state == ClipState.ready;

  String _facts() {
    final when = '${dayName(c.startAt)}, ${clock(c.startAt)}';
    if (c.state == ClipState.failed) return '$when · Recording failed';
    if (c.state == ClipState.missing) return '$when · The file is missing';
    final length = c.lengthMs;
    return [when, if (length != null) left(length ~/ 1000), sizeText(c.size), if (c.watched) 'Watched'].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final at = c.progress;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Card0(
        onTap: _ready ? () => playClip(context, c.id) : null,
        pad: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(_ready ? Icons.play_arrow_rounded : Icons.error_outline_rounded, size: 22, color: _ready ? Ink0.text : Ink0.faint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500, c: _ready ? Ink0.text : Ink0.dim)),
                  const SizedBox(height: 2),
                  Text(_facts(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim)),
                  if (_ready && at != null) ...[const SizedBox(height: 7), SizedBox(width: 220, child: Bar0(at, height: 3))],
                ],
              ),
            ),
            if (_ready && canRevealFiles) IconButton(tooltip: 'Show in folder', onPressed: () => revealFile(c.path!), icon: const Icon(Icons.folder_open_rounded, size: 19, color: Ink0.dim)),
            IconButton(tooltip: 'Delete', onPressed: onDelete, icon: const Icon(Icons.delete_outline_rounded, size: 19, color: Ink0.dim)),
          ],
        ),
      ),
    );
  }
}
