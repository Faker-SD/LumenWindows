/// What kind of link a stream is, in words, for Details (the owner, 2026-12-07: "HTTPS or HTTP, and from where").
/// Only the scheme, the server's name and the format: never the path or the query, which can hold a key.
String linkKind(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.scheme.isEmpty) return 'Link: not a web address';
  final scheme = switch (u.scheme.toLowerCase()) {
    'https' => 'HTTPS (encrypted)',
    'http' => 'HTTP (not encrypted)',
    final x => x.toUpperCase(),
  };
  final path = u.path.toLowerCase();
  final format = path.endsWith('.m3u8') || url.toLowerCase().contains('.m3u8')
      ? 'HLS (.m3u8)'
      : path.endsWith('.mpd')
      ? 'DASH (.mpd)'
      : path.endsWith('.ts')
      ? 'MPEG-TS (.ts)'
      : path.endsWith('.mp4')
      ? 'MP4'
      : path.endsWith('.mkv')
      ? 'MKV'
      : 'format not in the link';
  final host = u.host.isEmpty ? 'no server name' : u.host;
  return '$scheme · $host · $format';
}
