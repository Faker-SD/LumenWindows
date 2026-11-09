import 'package:flutter/material.dart';

import '../core/data/guide_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/source_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_page.dart' show SettingLine, askFirst, pickLocalFile;

const _guideHours = {0: 'With channels', 2: '2 hr', 4: '4 hr', 6: '6 hr', 8: '8 hr', 12: '12 hr', 24: '24 hr'};

/// Minus and plus around one source's own guide time.
class SourceShiftKeys extends StatelessWidget {
  const SourceShiftKeys(this.sourceId, {super.key});
  final int sourceId;
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final m = s.sourceGuideShift(sourceId);
    return Container(
      decoration: ShapeDecoration(color: Ink0.raised, shape: squircle(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: '15 minutes earlier', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: m <= -guideShiftMost ? null : () => s.setSourceGuideShift(sourceId, m - guideShiftStep), icon: const Icon(Icons.remove_rounded)),
          SizedBox(width: 62, child: Text(guideShiftLabel(m), textAlign: TextAlign.center, style: ts(13.5, c: m == 0 ? Ink0.dim : Ink0.text).copyWith(fontFeatures: tabular))),
          IconButton(tooltip: '15 minutes later', iconSize: 15, visualDensity: VisualDensity.compact, onPressed: m >= guideShiftMost ? null : () => s.setSourceGuideShift(sourceId, m + guideShiftStep), icon: const Icon(Icons.add_rounded)),
        ],
      ),
    );
  }
}

String _updated(int? at, int? count, String word) {
  if (at == null) return 'Not loaded yet.';
  return count == null ? 'Updated ${agoText(at)}.' : 'Updated ${agoText(at)}, ${manyText(count)} $word.';
}

/// The end of a guide file's path, or the host of a link. The whole link is long
/// and its host says more.
String guideLabel(String target) {
  final u = Uri.tryParse(target);
  if (u != null && u.hasScheme && u.host.isNotEmpty) return u.host;
  return target.replaceAll(r'\', '/').split('/').last;
}

/// Asks for a guide link or file, checks it, saves it and fetches it. With
/// [row], it changes that one instead of adding another.
Future<void> showGuideEditor(BuildContext context, int sourceId, {Row0? row}) => showDialog(
  context: context,
  builder: (_) => _GuideEditor(sourceId, row),
);

class _GuideEditor extends StatefulWidget {
  const _GuideEditor(this.sourceId, this.row);
  final int sourceId;
  final Row0? row;
  @override
  State<_GuideEditor> createState() => _GuideEditorState();
}

class _GuideEditorState extends State<_GuideEditor> {
  late final _link = TextEditingController(text: widget.row?['url'] as String?);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final path = await pickLocalFile(context, title: 'Choose a guide file', ends: const {'.xml', '.gz', '.xmltv'});
    if (path != null) setState(() => _link.text = path);
  }

  Future<void> _save() async {
    final text = _link.text.trim();
    final problem = text.isEmpty ? 'Enter a guide link or choose a file.' : guideProblem(text);
    if (problem != null) return setState(() => _error = problem);
    final target = guideTarget(text);
    if (target == null) return setState(() => _error = 'That guide link does not look right.');
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = await checkGuide(target);
    if (!mounted) return;
    if (!c.ok) {
      return setState(() {
        _busy = false;
        _error = c.message;
      });
    }
    final s = context.storeOnce;
    final row = widget.row;
    // Saved at once, and it goes on loading after this closes.
    row == null ? s.addGuide(widget.sourceId, target) : s.changeGuide(row['id'] as int, target);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? 'Add a guide' : 'Change this guide', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('An XMLTV link or file, plain or gzipped. Vesper checks it first.', style: ts(14.5, c: Ink0.dim)),
          const SizedBox(height: 14),
          TvField(
            open: true,
            child: TextField(
              controller: _link,
              autocorrect: false,
              onSubmitted: (_) => _busy ? null : _save(),
              style: ts(15),
              decoration: const InputDecoration(labelText: 'Guide link or file', fillColor: Ink0.raised),
            ),
          ),
          // A TV box has no folder of guides to browse.
          if (!isTv) Padding(padding: const EdgeInsets.only(top: 8), child: TextButton.icon(onPressed: _browse, icon: const Icon(Icons.folder_open_rounded, size: 18), label: const Text('Browse for a file'))),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: ts(14, c: Ink0.live))),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      Action0(_busy ? 'Checking' : 'Check and save', main: true, onTap: _busy ? () {} : _save),
    ],
  );
}

/// Opens everything about a source's guide on its own, for the Guide settings
/// and first run. First run has no page to go to yet, so it leaves out [review].
Future<void> showGuideSetup(BuildContext context, int sourceId, {bool review = true}) => showDialog(
  context: context,
  builder: (d) => AlertDialog(
    title: Text('Set up the guide', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(width: 640, child: SingleChildScrollView(child: GuidePanel(sourceId, review: review))),
    actions: [TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Close'))],
  ),
);

/// Where a source's schedule comes from, and everything that can be changed
/// about it. The same panel on the source page and in the Guide settings.
class GuidePanel extends StatelessWidget {
  const GuidePanel(this.sourceId, {super.key, this.review = true});
  final int sourceId;
  final bool review;

  bool _namesOwn(Row0 r) => r['type'] != 'portal' && r['type'] != 'tuner';

  Widget _own(BuildContext context, Row0 r) {
    final s = context.store;
    final on = r['guide_own'] != 0;
    final error = r['guide_error'] as String?;
    final what = r['type'] == 'xtream' ? 'The guide from your provider' : 'The guide this playlist names';
    return SettingLine(
      what,
      note: !on ? 'Off. Only the guides added below are loaded.' : (error ?? (r['guide_count'] == null ? 'None found yet.' : _updated(r['guide_at'] as int?, r['guide_count'] as int?, 'programmes'))),
      trailing: Switch(value: on, onChanged: (v) => s.setGuideOwn(sourceId, v)),
    );
  }

  Widget _link(BuildContext context, Row0 g) {
    final s = context.store;
    final error = g['last_error'] as String?;
    return SettingLine(
      guideLabel(g['url'] as String),
      note: error ?? _updated(g['synced_at'] as int?, g['programmes'] as int?, 'programmes'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(onPressed: () => showGuideEditor(context, sourceId, row: g), child: Text('Change', style: ts(14, w: FontWeight.w500, c: context.accent))),
          TextButton(
            onPressed: () async {
              final ok = await askFirst(context, 'Remove this guide?', 'Vesper stops loading it. What it already brought stays in the guide until those programmes end.', 'Remove guide');
              if (ok) s.removeGuide(g['id'] as int);
            },
            child: Text('Remove', style: ts(14, w: FontWeight.w500, c: context.accent)),
          ),
        ],
      ),
    );
  }

  String _schedule(Row0 r) {
    final next = nextGuideAt(r);
    if (next != null) return 'Reloads on its own schedule, next ${untilText(next)}.';
    final channels = nextRefreshAt(r);
    return channels == null ? 'Reloads when you refresh this source.' : 'Reloads with the channels, next ${untilText(channels)}.';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final r = s.sourceRow(sourceId);
    if (r == null) return const SizedBox.shrink();
    final links = s.guideLinks(sourceId);
    final stats = s.sourceGuideStats(sourceId);
    final busy = s.stage != null;
    return Group0(
      children: [
        if (_namesOwn(r)) _own(context, r) else if (links.isEmpty) const SettingLine('No guide yet', note: 'This source brings no guide of its own. Add one so its channels show what is on.'),
        for (final g in links) _link(context, g),
        SettingLine(
          links.isEmpty ? 'Add a guide' : 'Add another guide',
          note: 'An XMLTV link or file, plain or gzipped.',
          trailing: Action0('Add a guide', icon: Icons.add_rounded, onTap: () => showGuideEditor(context, sourceId)),
        ),
        SettingLine(
          'Refresh the guide',
          note: _schedule(r),
          trailing: Action0(busy ? 'Refreshing' : 'Refresh guide', onTap: busy ? null : () => s.refreshGuide(sourceId)),
          below: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final e in _guideHours.entries) Tag(e.value, on: r['guide_hours'] == e.key, onTap: () => s.setGuideHours(sourceId, e.key))],
          ),
        ),
        SettingLine('Guide time for this source', note: 'If this guide runs early or late, move it in steps of 15 minutes. Only the times shown change. Sources that use the same guide channels move together.', trailing: SourceShiftKeys(sourceId)),
        SettingLine(
          'Guide matches',
          note: stats['channels'] == 0 ? 'No channels yet.' : '${manyText(stats['linked']!)} of ${manyText(stats['channels']!)} channels are linked to a guide.',
          trailing: !review
              ? null
              : Action0('Review matches', onTap: () {
                  Navigator.of(context).popUntil((route) => route is! RawDialogRoute);
                  goOrPush(context, '/matches?source=$sourceId');
                }),
        ),
      ],
    );
  }
}
