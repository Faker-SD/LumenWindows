import 'package:flutter/material.dart';

import '../core/data/version_data.dart';
import '../core/db.dart';
import '../core/library.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

const _shownFirst = 4;

/// A small plate on a poster, solid so a tile costs no blur.
class _Plate extends StatelessWidget {
  const _Plate(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: Ink0.glass, shape: squircle(7)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Text(text, style: ts(11.5, w: FontWeight.w500)),
    ),
  );
}

class Poster extends StatelessWidget {
  const Poster(this.m, {super.key});
  final Row0 m;
  @override
  Widget build(BuildContext context) {
    final copies = copiesLabel(m);
    final badge = qualityBadge(m);
    return Card0(
      onTap: () => goOrPush(context, '/title/${Uri.encodeComponent(m['id'] as String)}'),
      pad: const EdgeInsets.all(8),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Art(m['logo'] as String?, cache: posterCache, fallback: TitleArt('${m['title']}')),
                  if (badge != null) Positioned(top: 7, right: 7, child: _Plate(badge)),
                  if (copies != null) Positioned(left: 7, bottom: 7, child: _Plate(copies)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('${m['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w500)),
          // Always there, so every poster in the grid is the same height.
          Text('${m['year'] ?? ''}', maxLines: 1, style: ts(12, c: Ink0.faint)),
        ],
      ),
    );
  }
}

/// The versions on a title page, best first. A long list shows its first few
/// until asked, and the one in use always stays in view.
class VersionList extends StatelessWidget {
  const VersionList({super.key, required this.versions, required this.chosen, required this.onPick, required this.onAll, this.last, this.all = false});
  final List<Row0> versions;
  final String chosen;
  final String? last;
  final bool all;
  final VoidCallback onAll;
  final ValueChanged<String> onPick;

  List<Row0> _shown() {
    if (all || versions.length <= _shownFirst) return versions;
    final first = versions.take(_shownFirst).toList();
    if (!first.any((v) => v['id'] == chosen)) first[_shownFirst - 1] = versions.firstWhere((v) => v['id'] == chosen);
    return first;
  }

  @override
  Widget build(BuildContext context) {
    final sources = versions.map((v) => v['source_id']).toSet().length;
    final shown = _shown();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Section('Versions', trailing: shown.length < versions.length ? 'Show all ${versions.length}' : null, onTrailing: onAll),
        for (final v in shown)
          _VersionRow(v, on: v['id'] == chosen, last: v['id'] == last, showSource: sources > 1, onTap: () => onPick(v['id'] as String)),
      ],
    );
  }
}

class _VersionRow extends StatelessWidget {
  const _VersionRow(this.v, {required this.on, required this.last, required this.showSource, required this.onTap});
  final Row0 v;
  final bool on;
  final bool last;
  final bool showSource;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final where = [?v['category'], if (showSource) ?v['source']].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Card0(
        onTap: onTap,
        color: on ? Ink0.hover : Ink0.panel,
        pad: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            SizedBox(width: 30, child: on ? const Icon(Icons.check_rounded, size: 19, color: Ink0.text) : null),
            SizedBox(width: 130, child: Text(versionName(v), overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500))),
            SizedBox(width: 150, child: Text(versionLanguage(v) ?? '', overflow: TextOverflow.ellipsis, style: ts(14.5, c: Ink0.dim))),
            Expanded(child: Text(where, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.faint))),
            if (last) ...[const SizedBox(width: 10), Text('Played last', style: ts(13, c: Ink0.dim))],
          ],
        ),
      ),
    );
  }
}
