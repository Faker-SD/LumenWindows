class M3uEntry {
  M3uEntry({required this.name, required this.url, required this.attrs, required this.headers, required this.kodi, this.group, this.duration});

  final String name;
  final String url;
  final Map<String, String> attrs;
  final Map<String, String> headers;
  final Map<String, String> kodi;
  final String? group;
  final int? duration;

  String? get tvgId => _blank(attrs['tvg-id']);
  String? get tvgName => _blank(attrs['tvg-name']);
  String? get logo => _blank(attrs['tvg-logo']);
  int? get number => int.tryParse(attrs['tvg-chno'] ?? attrs['channel-number'] ?? '');
  bool get isRadio => (attrs['radio'] ?? '').toLowerCase() == 'true';
  String? get catchupMode => _blank(attrs['catchup'] ?? attrs['timeshift']);
  String? get catchupSource => _blank(attrs['catchup-source']);
  int? get catchupDays => int.tryParse(attrs['catchup-days'] ?? attrs['timeshift'] ?? '');
  int get tvgShiftSeconds => (((double.tryParse(attrs['tvg-shift'] ?? '') ?? 0) * 3600)).round();

  /// live | vod | series, read from the URL and the name.
  String get kind {
    final u = url.toLowerCase();
    if (u.contains('/series/') || RegExp(r's\d{1,2}\s*e\d{1,3}', caseSensitive: false).hasMatch(name)) {
      return 'series';
    }
    if (u.contains('/movie/') || RegExp(r'\.(mp4|mkv|avi|mov|webm)(\?|$)').hasMatch(u)) return 'vod';
    return 'live';
  }

  static String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
}

class M3uPlaylist {
  M3uPlaylist(this.entries, this.guideUrls);
  final List<M3uEntry> entries;
  final List<String> guideUrls;
}

final _attr = RegExp(r'([\w-]+)="([^"]*)"');

M3uPlaylist parseM3u(String text) {
  final entries = <M3uEntry>[];
  final guides = <String>[];
  Map<String, String>? attrs;
  String? name;
  String? group;
  int? duration;
  var headers = <String, String>{};
  var kodi = <String, String>{};

  for (final raw in const LineSplitterLite().split(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final upper = line.length > 12 ? line.substring(0, 12).toUpperCase() : line.toUpperCase();
    if (upper.startsWith('#EXTM3U')) {
      for (final m in _attr.allMatches(line)) {
        if (m[1] == 'url-tvg' || m[1] == 'x-tvg-url') {
          guides.addAll(m[2]!.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty));
        }
      }
    } else if (upper.startsWith('#EXTINF')) {
      attrs = {for (final m in _attr.allMatches(line)) m[1]!.toLowerCase(): m[2]!};
      final comma = _titleComma(line);
      name = comma == -1 ? (attrs['tvg-name'] ?? '') : line.substring(comma + 1).trim();
      final dur = RegExp(r'#EXTINF:\s*(-?\d+)', caseSensitive: false).firstMatch(line);
      duration = int.tryParse(dur?[1] ?? '');
      group = attrs['group-title'];
    } else if (upper.startsWith('#EXTGRP:')) {
      group ??= line.substring(8).trim();
    } else if (upper.startsWith('#EXTVLCOPT:')) {
      final opt = line.substring(11);
      final eq = opt.indexOf('=');
      if (eq > 0) {
        final k = opt.substring(0, eq).trim().toLowerCase();
        final v = opt.substring(eq + 1).trim();
        if (k == 'http-user-agent') headers['User-Agent'] = v;
        if (k == 'http-referrer' || k == 'http-referer') headers['Referer'] = v;
      }
    } else if (upper.startsWith('#KODIPROP:')) {
      final opt = line.substring(10);
      final eq = opt.indexOf('=');
      if (eq > 0) kodi[opt.substring(0, eq).trim()] = opt.substring(eq + 1).trim();
    } else if (line.startsWith('#')) {
      continue;
    } else if (name != null) {
      entries.add(M3uEntry(name: name, url: line, attrs: attrs ?? {}, headers: headers, kodi: kodi, group: group, duration: duration));
      attrs = null;
      name = null;
      group = null;
      duration = null;
      headers = {};
      kodi = {};
    }
  }
  return M3uPlaylist(entries, guides);
}

// The title starts after the first comma outside the quoted attributes.
int _titleComma(String line) {
  var inQuote = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') inQuote = !inQuote;
    if (c == ',' && !inQuote) return i;
  }
  return -1;
}

class LineSplitterLite {
  const LineSplitterLite();
  Iterable<String> split(String s) => s.replaceFirst('﻿', '').split(RegExp(r'\r\n|\r|\n'));
}
