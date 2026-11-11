import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/watch_collections.dart';

void main() {
  test('a Nuvio collections export reads as Vesper collections', () {
    final j = jsonDecode('''{"collections": [{"id": "c1", "title": "Discovery", "folders": [
      {"id": "f1", "title": "Latest horror", "tileShape": "poster", "coverImageUrl": "https://x.test/c.jpg", "hideTitle": true,
       "sources": [{"type": "series", "genre": "Horror", "addonId": "aio-metadata", "provider": "addon", "catalogId": "mdblist.128046"}]}]}]}''');
    final list = [for (final x in watchCollectionList(j)!) ?WatchCollection.fromJson(x)];
    final f = list.single.folders.single;
    expect(list.single.title, 'Discovery');
    expect(f.shape, FolderShape.poster);
    expect(f.cover, 'https://x.test/c.jpg');
    expect(f.hideName, isTrue);
    expect(f.sources.single.toJson(), {'addon': 'aio-metadata', 'type': 'series', 'catalog': 'mdblist.128046', 'genre': 'Horror'});
  });
}
