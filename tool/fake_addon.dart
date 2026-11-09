// A pretend Stremio addon on this PC, for trying Movies & Shows by hand
// without a real account. Every title is made up.
//
//   dart run tool/fake_addon.dart
//
// Then paste http://127.0.0.1:7171/manifest.json on the Addons page.
import 'dart:convert';
import 'dart:io';

import '../test/watch_fixtures.dart';

const _port = 7171;

final _moreMovies = [
  for (final (i, name) in ['Red Meridian', 'Low Tide', 'Quiet Hours', 'Velvet Static', 'Halfway House', 'Salt and Iron', 'The Long Thaw', 'Copper Sky'].indexed)
    {'id': 'tt91000${10 + i}', 'type': 'movie', 'name': name, 'releaseInfo': '${2019 + i}', 'imdbRating': '${6 + i % 3}.${i + 1}', 'genres': ['Drama'], 'description': 'A made-up film for trying Vesper.'},
];

Object? _reply(String path) {
  if (path == '/manifest.json') return fakeManifest;
  if (path.startsWith('/catalog/movie/top')) {
    if (path.contains('search=')) return fakeMovies;
    return {
      'metas': [...(fakeMovies['metas']! as List), ..._moreMovies],
    };
  }
  if (path.startsWith('/catalog/series/top')) return fakeShows;
  if (path == '/meta/series/tt9100001.json') return fakeShowMeta;
  if (path == '/meta/movie/tt9000001.json') return fakeMovieMeta;
  if (path.startsWith('/meta/')) return {'meta': null};
  return null;
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
  stdout.writeln('Fake addon at http://127.0.0.1:$_port/manifest.json (Ctrl+C stops it)');
  await for (final req in server) {
    final body = _reply(Uri.decodeComponent(req.uri.path));
    req.response.headers
      ..set('access-control-allow-origin', '*')
      ..contentType = ContentType.json;
    if (body == null) {
      req.response.statusCode = 404;
      req.response.write('{}');
    } else {
      req.response.write(jsonEncode(body));
    }
    await req.response.close();
    stdout.writeln('${req.method} ${req.uri.path}');
  }
}
