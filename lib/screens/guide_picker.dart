import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/guide_data.dart';
import '../core/db.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

/// A guide's name as it reads on screen. Guide names are stored normalized.
String guideName(String name) => norm(name).split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

/// Searches every name in the guide. What each one is showing now is the quickest proof of a right match.
class GuidePicker extends StatefulWidget {
  const GuidePicker({super.key, required this.c, required this.hits});
  final Row0 c;
  final List<GuideHit> hits;
  @override
  State<GuidePicker> createState() => _GuidePickerState();
}

class _GuidePickerState extends State<GuidePicker> {
  late final _field = TextEditingController(text: (widget.c['feed'] as String?) ?? '');
  late List<Row0> _rows = _search();
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    _field.dispose();
    super.dispose();
  }

  List<Row0> _search() {
    final s = context.storeOnce;
    final found = s.searchGuide(_field.text);
    return [
      // With no exact text match, the nearest names still give a starting point.
      if (found.isEmpty)
        for (final h in widget.hits) {'name': h.name, 'guide_id': h.guideId, 'now_title': s.onNowTitle(h.guideId)},
      ...found,
    ];
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 520,
      height: 560,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pick a guide for ${widget.c['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(20, w: FontWeight.w600)),
            const SizedBox(height: 12),
            TvField(
              child: TextField(
                controller: _field,
                autofocus: true,
                style: ts(15),
                onChanged: (_) {
                  _typing?.cancel();
                  _typing = Timer(const Duration(milliseconds: 160), () => setState(() => _rows = _search()));
                },
                decoration: InputDecoration(isDense: true, hintText: 'Search the guide', filled: true, fillColor: Ink0.raised, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _rows.isEmpty
                  ? const Blank('No guide names found', 'Try fewer words, or just the network name.')
                  : ListView.builder(
                      itemExtent: 56,
                      itemCount: _rows.length,
                      itemBuilder: (_, i) {
                        final g = _rows[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Card0(
                            onTap: () => Navigator.pop(context, g['guide_id'] as String),
                            radius: 11,
                            color: Ink0.raised,
                            pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(guideName('${g['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                                Text(g['now_title'] == null ? 'Nothing on now in this guide' : 'On now: ${g['now_title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
