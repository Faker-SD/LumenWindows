// A local fake provider for testing Vesper on an emulator: an M3U playlist and
// an XMLTV guide, made up, pointing at public test streams. No real account.
// Run: dart fake_provider.dart  (serves on port 8099)
import 'dart:io';

const streams = [
  'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
  'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8',
];

final channels = <(String id, String name, String group)>[
  ('espn.us', 'US: ESPN', 'US| SPORTS'),
  ('espn2.us', 'US: ESPN 2', 'US| SPORTS'),
  ('fs1.us', 'US: FS1', 'US| SPORTS'),
  ('nbatv.us', 'US: NBA TV', 'US| SPORTS'),
  ('nfln.us', 'US: NFL Network', 'US| SPORTS'),
  ('tennis.us', 'US: Tennis Channel', 'US| SPORTS'),
  ('golf.us', 'US: Golf Channel', 'US| SPORTS'),
  ('cnn.us', 'US: CNN', 'US| NEWS'),
  ('fox.news.us', 'US: Fox News', 'US| NEWS'),
  ('msnbc.us', 'US: MSNBC', 'US| NEWS'),
  ('abc.us', 'US: ABC HD', 'US| ENTERTAINMENT'),
  ('cbs.us', 'US: CBS HD', 'US| ENTERTAINMENT'),
  ('nbc.us', 'US: NBC HD', 'US| ENTERTAINMENT'),
  ('hbo.us', 'US: HBO', 'US| MOVIES'),
  ('amc.us', 'US: AMC', 'US| MOVIES'),
  ('skyme.uk', 'UK: Sky Sports Main Event', 'UK| SPORTS'),
  ('skypl.uk', 'UK: Sky Sports Premier League', 'UK| SPORTS'),
  ('bbc1.uk', 'UK: BBC One', 'UK| ENTERTAINMENT'),
  ('bbcnews.uk', 'UK: BBC News', 'UK| NEWS'),
  ('tsn1.ca', 'CA: TSN 1', 'CA| SPORTS'),
  ('sn.ca', 'CA: Sportsnet ONE', 'CA| SPORTS'),
  ('nba1', 'NBA 01: Lakers vs Celtics', 'NBA PASS'),
  ('nba2', 'NBA 02: Warriors vs Suns', 'NBA PASS'),
  ('nhl1', 'NHL 01: Rangers vs Bruins', 'NHL CENTER ICE'),
  ('mlb1', 'MLB 01: Yankees vs Red Sox', 'MLB'),
  ('ufc1', 'UFC Fight Pass', 'PPV EVENTS'),
  ('f1', 'F1 TV', 'RACING'),
  ('disney.us', 'US: Disney Channel', 'US| KIDS'),
  ('nick.us', 'US: Nickelodeon', 'US| KIDS'),
  ('radio1', 'Radio: Classic Hits', 'RADIO'),
];

const shows = ['SportsCenter', 'Live Coverage', 'The Evening News', 'Morning Show', 'Movie: The Long Night', 'Highlights', 'Documentary', 'Kids Hour', 'Late Show', 'Weather Today'];

String playlist(String host) {
  final b = StringBuffer('#EXTM3U url-tvg="http://$host/guide.xml"\n');
  for (final (i, c) in channels.indexed) {
    b.writeln('#EXTINF:-1 tvg-id="${c.$1}" tvg-chno="${i + 1}" group-title="${c.$3}",${c.$2}');
    b.writeln(streams[i % streams.length]);
  }
  return '$b';
}

String stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  final u = t.toUtc();
  return '${u.year}${two(u.month)}${two(u.day)}${two(u.hour)}${two(u.minute)}00 +0000';
}

String guide() {
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n<tv>\n');
  for (final c in channels) {
    b.writeln('<channel id="${c.$1}"><display-name>${c.$2.replaceAll('&', '&amp;')}</display-name></channel>');
  }
  final now = DateTime.now().toUtc();
  final start = DateTime.utc(now.year, now.month, now.day, now.hour).subtract(const Duration(hours: 6));
  for (final (ci, c) in channels.indexed) {
    for (var h = 0; h < 30; h++) {
      final s = start.add(Duration(hours: h));
      final title = shows[(ci + h) % shows.length];
      b.writeln('<programme start="${stamp(s)}" stop="${stamp(s.add(const Duration(hours: 1)))}" channel="${c.$1}"><title>$title</title><desc>Made up for testing.</desc></programme>');
    }
  }
  b.writeln('</tv>');
  return '$b';
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.anyIPv4, 8099);
  stdout.writeln('fake provider on :8099');
  await for (final r in server) {
    final host = r.headers.host == null ? '127.0.0.1:8099' : '${r.headers.host}:${r.headers.port ?? 8099}';
    stdout.writeln('${DateTime.now().toIso8601String()} ${r.method} ${r.uri.path} from ${r.connectionInfo?.remoteAddress.address}');
    switch (r.uri.path) {
      case '/vesper.m3u' || '/v':
        r.response.headers.contentType = ContentType('audio', 'x-mpegurl');
        r.response.write(playlist(host));
      case '/guide.xml':
        r.response.headers.contentType = ContentType('application', 'xml');
        r.response.write(guide());
      default:
        r.response.statusCode = 404;
    }
    await r.response.close();
  }
}
