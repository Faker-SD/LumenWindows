import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/data/title_data.dart';
import 'package:vesper/core/sources/titles.dart';
import 'package:vesper/core/store.dart';

// Movies and Series → Languages (the owner, 2026-12-23): only the films in the languages kept, read from the
// source's marks ("EN - ", "|FR|"); the list to pick from counts them all.
void main() {
  test('keeping English and Spanish leaves the French copy out, and All brings it back', () async {
    final dir = Directory.systemTemp.createTempSync('vlang');
    final s = Store(p.join(dir.path, 'v.db'), dir.path, dir.path);
    s.db.execute("INSERT INTO source (id, name, type) VALUES (1, 'First', 'm3u')");
    s.db.execute("INSERT INTO category (id, source_id, kind, name) VALUES (1, 1, 'movie', 'Films')");
    for (final (id, name) in [('a', 'EN - Harbor Lights (2021)'), ('b', 'ES - Luz de Puerto (2020)'), ('c', '|FR| La Nuit (2019)'), ('d', 'Plain Title (2018)')]) {
      final t = readTitle(name);
      s.db.execute('INSERT INTO item (id, source_id, kind, category_id, name, title, lang, year, seen_at, title_key) VALUES (?,1,?,1,?,?,?,?,0,?)', [id, 'movie', name, t.label, t.lang, t.year, t.key]);
    }
    Set<String> ids() => {for (final r in s.mediaPage('movie')) '${r['id']}'};
    expect(ids(), {'a', 'b', 'c', 'd'});
    expect({for (final (l, _) in s.vodLanguages()) l}, {'en', 'es', 'fr', ''});
    final before = s.shelfStamp();
    s.setVodLangs({'en', 'es'});
    expect(s.shelfStamp(), isNot(before));
    expect(ids(), {'a', 'b'});
    expect(s.vodLanguages().length, 4, reason: 'the list to pick from still has every language');
    s.setVodLangs({'en', ''});
    expect(ids(), {'a', 'd'});
    s.setVodLangs(const {});
    expect(ids(), {'a', 'b', 'c', 'd'});
    s.dispose();
  });
}
