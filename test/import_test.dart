import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:vesper/core/db.dart';
import 'package:vesper/core/importer.dart';
import 'package:vesper/core/sources/xtream_client.dart';

void main() {
  test('import errors never keep text that could quote a URL', () {
    const url = 'http://host/player_api.php?username=me&password=SECRET';
    expect(safeImportError(http.ClientException('failed', Uri.parse(url))), isNot(contains('SECRET')));
    expect(safeImportError(Exception(url)), isNot(contains('SECRET')));
    expect(safeImportError(XtreamAuthFailure('The username or password is wrong.')), 'The username or password is wrong.');
  });

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vp'));
  tearDown(() => dir.deleteSync(recursive: true));

  String stamp(int s) {
    final d = DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
    String t(int v) => '$v'.padLeft(2, '0');
    return '${d.year}${t(d.month)}${t(d.day)}${t(d.hour)}${t(d.minute)}${t(d.second)} +0000';
  }

  Future<String> run(String body) async {
    final dbPath = p.join(dir.path, 'a.db');
    final file = File(p.join(dir.path, 'a.m3u'))..writeAsStringSync(body);
    final db = openDb(dbPath);
    db.execute("INSERT INTO source (id, name, type, url) VALUES (1, 'T', 'file', ?)", [file.path]);
    db.close();
    await runImport(ImportJob(dbPath: dbPath, sourceId: 1, type: 'file', url: file.path)).last;
    return dbPath;
  }

  test('imports channels, media and the guide, and shows what is on now', () async {
    final now = nowS();
    final guide = File(p.join(dir.path, 'g.xml'))
      ..writeAsStringSync('''<tv><channel id="a.one"><display-name>Alpha One</display-name></channel>
<programme start="${stamp(now - 60)}" stop="${stamp(now + 60)}" channel="a.one"><title>Current</title></programme>
<programme start="${stamp(now + 60)}" stop="${stamp(now + 120)}" channel="a.one"><title>Following</title></programme></tv>''');
    final path = await run('''#EXTM3U url-tvg="${guide.path.replaceAll(r'\', '/')}"
#EXTINF:-1 tvg-id="a.one" group-title="News",Alpha One FHD
http://x/1.ts
#EXTINF:-1 group-title="News",Alpha One HD
http://x/2.ts
#EXTINF:600 group-title="Films",Some Film (2020)
http://x/movie/7.mp4
#EXTINF:600 group-title="Shows",Tide S01E02
http://x/series/1.mp4
''');
    final db = openDb(path);
    expect(q(db, "SELECT count(*) n FROM item WHERE kind = 'live'").first['n'], 2);
    expect(q(db, "SELECT count(*) n FROM item WHERE kind = 'movie'").first['n'], 1);
    expect(q(db, 'SELECT count(*) n FROM episode').first['n'], 1);
    final rows = q(db, '${channelSql(nowS())} WHERE i.kind = ? ORDER BY i.number', ['live']);
    expect(rows[0]['now_title'], 'Current');
    expect(rows[0]['next_title'], 'Following');
    expect(rows[0]['quality'], 'fhd');
    // The second feed has no guide id, so it is matched by its cleaned name.
    expect(rows[1]['now_title'], 'Current');
    expect(q(db, "SELECT kind FROM find WHERE find MATCH 'alpha'"), hasLength(2));
    db.close();
  });

  test('keeps channels that share a stream URL, and repeated names', () async {
    final path = await run('''#EXTM3U
#EXTINF:-1 group-title="A",One
http://x/same.ts
#EXTINF:-1 group-title="A",Two
http://x/same.ts
#EXTINF:-1 group-title="A",Two
http://x/other.ts
''');
    final db = openDb(path);
    expect(q(db, "SELECT count(*) n FROM item WHERE kind = 'live'").first['n'], 3);
    db.close();
  });

  test('a refresh keeps a guide link the user set by hand', () async {
    const body = '#EXTM3U\n#EXTINF:-1 tvg-id="provider.id" group-title="A",One\nhttp://x/1.ts\n';
    final path = await run(body);
    var db = openDb(path);
    db.execute("UPDATE item SET guide_id = 'mine', guide_how = 'manual', custom_name = 'Renamed'");
    db.close();
    final file = p.join(dir.path, 'a.m3u');
    await runImport(ImportJob(dbPath: path, sourceId: 1, type: 'file', url: file)).last;
    db = openDb(path);
    final row = q(db, "SELECT guide_id, guide_how FROM item WHERE kind = 'live'").single;
    expect(row, {'guide_id': 'mine', 'guide_how': 'manual'});
    expect(q(db, '${channelSql(nowS())} WHERE i.kind = ?', ['live']).single['title'], 'Renamed');
    expect(q(db, "SELECT kind FROM find WHERE find MATCH 'renamed'"), hasLength(1));
    db.close();
  });

  test('imports 50,000 channels quickly', () async {
    final b = StringBuffer('#EXTM3U\n');
    for (var i = 0; i < 50000; i++) {
      b.writeln('#EXTINF:-1 tvg-id="c$i" group-title="G${i % 40}",Channel $i HD\nhttp://x/$i.ts');
    }
    final t = Stopwatch()..start();
    await run(b.toString());
    t.stop();
    // ignore: avoid_print
    print('50k channels imported in ${t.elapsedMilliseconds} ms');
    expect(t.elapsed.inSeconds, lessThan(10));
  });
}
