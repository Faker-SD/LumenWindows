import '../addons/streams.dart';

export '../addons/streams.dart' show StreamPick, dashRelease;

/// The source an episode or film played from, by name only, as the phone and the TV carry it in Continue watching's
/// "src" (the owner, 2026-12-24: the next episode on another device took another source): its add-on, its release
/// ("b:" binge group, or "t:" a season pack's first line) and its group ("qxr"), a line each. Never its link.
String? srcOfPick(StreamPick? p) {
  final name = p?.addonName;
  if (p == null || name == null || name.isEmpty) return null;
  final line = p.firstLine?.trim() ?? '';
  final pack = line.isEmpty || line == p.filename || RegExp(r'\bS\d{1,2}E\d{1,3}\b', caseSensitive: false).hasMatch(line) ? '' : 't:$line';
  return '$name\n${p.bingeGroup != null ? 'b:${p.bingeGroup}' : pack}\n${p.release ?? ''}';
}

/// Another device's "src" as a pick this PC can find among its streams; null when it names none.
StreamPick? pickOfSrc(Object? src) {
  final p = '${src ?? ''}'.split('\n');
  if (p.length != 3 || p[0].isEmpty) return null;
  return StreamPick(
    addonId: -1,
    addonName: p[0],
    bingeGroup: p[1].startsWith('b:') ? p[1].substring(2) : null,
    firstLine: p[1].startsWith('t:') ? p[1].substring(2) : null,
    release: p[2].isEmpty ? null : p[2],
  );
}
