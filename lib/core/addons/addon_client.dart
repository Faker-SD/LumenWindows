import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../sources/failure.dart';
import 'stremio.dart';

/// A failed addon request. Its text never quotes the link, which can hold the
/// user's debrid key.
class AddonFailure implements Exception {
  const AddonFailure(this.problem, {this.serverError = false});
  final AddonProblem problem;

  /// Its server answered with an error, which says nothing of what the link is.
  final bool serverError;
  String get message => addonFailure(problem);
  @override
  String toString() => message;
}

/// Vesper's own catalog addon, served on this device from TMDB by
/// `VesperCatalogClient`. The link holds no secret.
const vesperCatalogLink = 'vesper://catalog';

/// The addon's base address from what someone pasted: an https or stremio
/// install link, with or without `/manifest.json`. Null when it is not a link.
String? addonBase(String pasted) {
  var s = pasted.trim();
  if (s.toLowerCase().replaceFirst(RegExp(r'/(manifest\.json)?$'), '') == vesperCatalogLink) return vesperCatalogLink;
  if (s.toLowerCase().startsWith('stremio://')) s = 'https://${s.substring('stremio://'.length)}';
  final u = Uri.tryParse(s);
  if (u == null || !(u.isScheme('http') || u.isScheme('https')) || u.host.isEmpty) return null;
  var path = u.path;
  if (path.toLowerCase().endsWith('/manifest.json')) path = path.substring(0, path.length - '/manifest.json'.length);
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  // Built fresh, because replace() can't drop a fragment.
  return Uri(scheme: u.scheme.toLowerCase(), userInfo: u.userInfo.isEmpty ? null : u.userInfo, host: u.host, port: u.hasPort ? u.port : null, path: path, query: u.hasQuery && u.query.isNotEmpty ? u.query : null).toString();
}

// Above this, reading the reply would hold up the screen.
const _bigReply = 200 * 1024;

/// Speaks the Stremio addon protocol to one addon.
class AddonClient {
  AddonClient(this.base, {http.Client? client, this.wait = const Duration(seconds: 8)}) : _http = client ?? http.Client();

  /// The addon's address. It may hold a key: never log or show it.
  final String base;
  final Duration wait;
  final http.Client _http;

  /// The addon's own settings page.
  String get configureUrl => _url('configure').toString();

  // The path goes before any settings the link carries after a question mark.
  Uri _url(String path) {
    final b = Uri.parse(base);
    return b.replace(path: '${b.path}/$path', query: b.hasQuery ? b.query : null);
  }

  // Lists and searches get longer: an AI addon (Bingecat, say) works out
  // its answer as it is asked, and that takes a while (the owner's report,
  // 2026-11-10). Anything else keeps this client's own wait.
  Duration _waitFor(String path) {
    if (wait != const Duration(seconds: 8)) return wait;
    if (path.contains('search=')) return const Duration(seconds: 40);
    if (path.startsWith('catalog/')) return const Duration(seconds: 25);
    return wait;
  }

  /// The reply's text for [path], unread, waiting up to [wait] or this
  /// client's own. Asked once: a retry would only double the wait.
  Future<String> fetchBody(String path, {Duration? wait}) async {
    final http.Response res;
    try {
      res = await _http.get(_url(path)).timeout(wait ?? _waitFor(path));
    } on TimeoutException {
      throw const AddonFailure(AddonProblem.timeout);
    } catch (_) {
      throw const AddonFailure(AddonProblem.unreachable);
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw const AddonFailure(AddonProblem.refused);
    if (res.statusCode == 404) throw const AddonFailure(AddonProblem.notAddon);
    if (res.statusCode != 200) throw const AddonFailure(AddonProblem.badReply, serverError: true);
    return res.body;
  }

  Future<(Object?, String)> _get(String path) async {
    final body = await fetchBody(path);
    try {
      return (body.length > _bigReply ? await Isolate.run(() => jsonDecode(body)) : jsonDecode(body), body);
    } catch (_) {
      throw const AddonFailure(AddonProblem.badReply);
    }
  }

  Future<AddonManifest> manifest() async {
    final Object? json;
    try {
      json = (await fetchText('manifest.json')).$1;
    } on AddonFailure catch (e) {
      // A web page or garbage where a manifest should be means it isn't an addon.
      throw e.problem == AddonProblem.badReply && !e.serverError ? const AddonFailure(AddonProblem.notAddon) : e;
    }
    final m = AddonManifest.parse(json);
    if (m == null) throw const AddonFailure(AddonProblem.notAddon);
    if (m.configurationRequired) throw const AddonFailure(AddonProblem.needsSetup);
    return m;
  }

  /// The path after [base] for a catalog page. It holds no secret, so it can
  /// key a cache. [more] are extras only Vesper Catalog reads.
  static String catalogPath(String type, String id, {String? search, int skip = 0, String? genre, Map<String, String> more = const {}}) {
    final extra = [
      if (search != null && search.trim().isNotEmpty) 'search=${Uri.encodeComponent(search.trim())}',
      if (genre != null) 'genre=${Uri.encodeComponent(genre)}',
      for (final e in more.entries) '${e.key}=${Uri.encodeComponent(e.value)}',
      if (skip > 0) 'skip=$skip',
    ].join('&');
    final t = Uri.encodeComponent(type);
    final i = Uri.encodeComponent(id);
    return extra.isEmpty ? 'catalog/$t/$i.json' : 'catalog/$t/$i/$extra.json';
  }

  static String metaPath(String type, String id) => 'meta/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}.json';

  /// Raw reply for [path].
  Future<Object?> fetch(String path) async => (await fetchText(path)).$1;

  /// The reply for [path] and the text it came as, for the cache. [soon] says
  /// someone is waiting on it; only Vesper Catalog, which queues its asks, reads it.
  Future<(Object?, String)> fetchText(String path, {bool soon = false}) => _get(path);

  Future<List<MetaPreview>> catalog(String type, String id, {String? search, int skip = 0, String? genre}) async =>
      parseMetas((await fetchText(catalogPath(type, id, search: search, skip: skip, genre: genre))).$1);

  Future<Meta?> meta(String type, String id) async => parseMeta((await fetchText(metaPath(type, id))).$1);
}
