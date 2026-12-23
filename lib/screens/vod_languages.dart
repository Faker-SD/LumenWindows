import 'package:flutter/material.dart';

import '../core/data/title_data.dart';
import '../core/sources/titles.dart' show languageNames;
import '../ui/look.dart';
import '../ui/tv.dart';

/// Movies and Series → Languages (the owner, 2026-12-23): keep only the films and series in the languages
/// picked, read from the marks a source puts on them ("EN", "FR", "[ES]") or on their category. The others
/// leave every list, search and Home row until they are picked again.
Future<void> showVodLanguages(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _Languages());

/// "All languages", or the ones kept: "English, Spanish".
String vodLangsLabel(Set<String> l) => l.isEmpty ? 'All languages' : l.length > 2 ? '${l.length} languages' : l.map(_name).join(', ');

String _name(String code) => code.isEmpty ? 'No language mark' : languageNames[code] ?? code.toUpperCase();

class _Languages extends StatefulWidget {
  const _Languages();
  @override
  State<_Languages> createState() => _LanguagesState();
}

class _LanguagesState extends State<_Languages> {
  late final List<(String, int)> _all = context.storeOnce.vodLanguages();

  Widget _line(String code, int n, bool on, VoidCallback tap) => Card0(
    radius: 10,
    color: Colors.transparent,
    pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    onTap: tap,
    child: Row(
      children: [
        Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 22, color: on ? context.accent : Ink0.dim),
        const SizedBox(width: 12),
        if (code.isNotEmpty && code != 'multi') ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: Ink0.faint)),
            child: Text(code.toUpperCase(), style: ts(11, w: FontWeight.w700, c: Ink0.dim)),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(child: Text(_name(code), style: ts(15, w: on ? FontWeight.w600 : FontWeight.w500))),
        Text('$n', style: ts(13, c: Ink0.faint)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final kept = s.vodLangs;
    void flip(String code) => s.setVodLangs(kept.contains(code) ? (kept.toSet()..remove(code)) : {...kept, code});
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Languages', style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Keep only the movies and series in the languages you tick. The rest leave Movies, Series, Home and search until you tick them again.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 12),
              Tag('All languages', on: kept.isEmpty, onTap: () => s.setVodLangs(const {})),
              const SizedBox(height: 8),
              Flexible(
                child: TvStart(
                  child: ListView(
                    shrinkWrap: true,
                    padding: tvListPad,
                    children: [
                      if (_all.isEmpty) Padding(padding: const EdgeInsets.all(10), child: Text('No movies or series yet.', style: ts(14, c: Ink0.dim))),
                      for (final (code, n) in _all) _line(code, n, kept.contains(code), () => flip(code)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: Action0('Done', main: true, onTap: () => Navigator.of(context).pop())),
            ],
          ),
        ),
      ),
    );
  }
}
