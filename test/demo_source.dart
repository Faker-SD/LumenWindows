import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:vesper/core/store.dart';

/// A small playlist and guide on disk, for tests only. The app ships no channels.
extension DemoSource on Store {
  Future<String> demoPlaylist() async {
    const a = 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';
    const b = 'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8';
    const shows = {
      'daily.news': ('Daily News FHD', 'News', b, ['Morning Update', 'World Today', 'The Briefing']),
      'open.sport': ('Open Sport HD', 'Sports', a, ['Matchday', 'Highlights', 'Full Time']),
      'cine.one': ('Cine One FHD', 'Movies', b, ['The Long Road', 'Paper Moons', 'Harbor Lights']),
      'wild.planet': ('Wild Planet', 'Documentary', a, ['Ocean Life', 'Great Plains', 'Mountain Year']),
      'kids.zone': ('Kids Zone', 'Family', a, ['Bubble Town', 'Robo Pals', 'Story Time']),
    };
    final dir = await Directory(p.join(supportDir, 'sample')).create(recursive: true);
    final xml = StringBuffer('<tv>');
    final m3u = StringBuffer('#EXTM3U url-tvg="${p.join(dir.path, 'guide.xml').replaceAll(r'\', '/')}"\n');
    String t(DateTime d) {
      String n(int v) => '$v'.padLeft(2, '0');
      return '${d.year}${n(d.month)}${n(d.day)}${n(d.hour)}${n(d.minute)}00 +0000';
    }

    final start = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    var n = 1;
    shows.forEach((id, s) {
      m3u.writeln('#EXTINF:-1 tvg-id="$id" tvg-chno="${n++}" group-title="${s.$2}",${s.$1}\n${s.$3}');
      xml.write('<channel id="$id"><display-name>${s.$1}</display-name></channel>');
      final kind = s.$2 == 'Family' ? 'Children' : s.$2;
      var at = DateTime.utc(start.year, start.month, start.day, start.hour);
      for (var i = 0; i < 80; i++) {
        final end = at.add(Duration(minutes: 30 * (1 + (i + n) % 3)));
        xml.write('<programme start="${t(at)}" stop="${t(end)}" channel="$id"><title>${s.$4[i % 3]}</title><desc>A sample listing from the sample guide.</desc><category>$kind</category></programme>');
        at = end;
      }
    });
    m3u.writeln('#EXTINF:600 group-title="Sample films",Big Buck Bunny (2008)\n$a#movie.mp4');
    for (var e = 1; e <= 3; e++) {
      m3u.writeln('#EXTINF:600 group-title="Sample shows",Open Water S01E0$e\n$a#series/$e.mp4');
    }
    await File(p.join(dir.path, 'guide.xml')).writeAsString('$xml</tv>');
    final path = p.join(dir.path, 'sample.m3u');
    await File(path).writeAsString('$m3u');
    return path;
  }
}
