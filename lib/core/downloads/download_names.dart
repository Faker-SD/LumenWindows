import 'dart:io';

// Where a download goes on disk, laid out the way Plex and Jellyfin read it.
// ADR 0019.

/// What a Windows file name can't hold, and control characters.
final _bad = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

/// [name] made safe as one part of a path: no characters Windows refuses, no
/// dots or spaces at the end, not a name Windows keeps for itself, and not too
/// long. Never empty.
String safeFileName(String name, {int most = 120}) {
  var s = name.replaceAll(_bad, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  if (s.length > most) s = s.substring(0, most).trimRight();
  if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)$', caseSensitive: false).hasMatch(s)) s = '$s _';
  return s.isEmpty ? 'Untitled' : s;
}

/// "Title (2025)", or the title alone when the year is unknown.
String titleWithYear(String name, String? year) {
  final y = RegExp(r'\d{4}').firstMatch(year ?? '')?[0];
  return safeFileName(y == null ? name : '$name ($y)');
}

String _two(int n) => n.toString().padLeft(2, '0');

/// The file's extension from the stream's file name or link, `.mkv` when it
/// names none Vesper knows.
String videoExtension(String? fileName) {
  final m = RegExp(r'\.(mkv|mp4|m4v|avi|mov|webm|ts|m2ts|wmv)$', caseSensitive: false).firstMatch(fileName?.split('?').first.trim() ?? '');
  return m == null ? '.mkv' : '.${m[1]!.toLowerCase()}';
}

/// The path under the download folder [root], without the extension:
/// `Movies\Title (Year)\Title (Year)` or
/// `Series\Show (Year)\Season 02\Show - S02E06 - Name`.
String downloadStem(String root, {required String type, required String name, String? year, int? season, int? episode, String? episodeName}) {
  final title = titleWithYear(name, year);
  final sep = Platform.pathSeparator;
  if (type == 'movie' || season == null || episode == null) return [root, 'Movies', title, title].join(sep);
  final show = safeFileName(name);
  final label = 'S${_two(season)}E${_two(episode)}';
  final ep = episodeName == null || episodeName.trim().isEmpty ? '$show - $label' : '$show - $label - ${safeFileName(episodeName, most: 80)}';
  return [root, 'Series', title, season == 0 ? 'Specials' : 'Season ${_two(season)}', ep].join(sep);
}

/// The folder Vesper downloads into when the person chose none: Videos\Vesper.
String defaultDownloadRoot() {
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? Directory.systemTemp.path;
  return [home, 'Videos', 'Vesper'].join(Platform.pathSeparator);
}
