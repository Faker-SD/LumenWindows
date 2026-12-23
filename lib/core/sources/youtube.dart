import 'dart:convert';

import 'package:http/http.dart' as http;

const _wait = Duration(seconds: 10);
final _videoId = RegExp(r'^[A-Za-z0-9_-]{6,20}$');

/// A failed request. Its text never quotes the address, which holds the key.
class YoutubeFailure implements Exception {
  const YoutubeFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// YouTube's public search, with the owner's own key. It asks for one thing:
/// the first video that can be played outside YouTube for some words.
class YoutubeClient {
  YoutubeClient(this.key, {http.Client? client}) : _http = client ?? http.Client();
  final String key;
  final http.Client _http;

  Uri _search(String words, {int results = 1, DateTime? after}) => Uri.https('www.googleapis.com', '/youtube/v3/search', {
    'part': 'snippet',
    'type': 'video',
    'maxResults': '$results',
    'videoEmbeddable': 'true',
    'q': words,
    if (after != null) 'publishedAfter': after.toUtc().toIso8601String().replaceFirst(RegExp(r'\.\d+'), ''),
    'key': key,
  });

  Future<Map<dynamic, dynamic>> _ask(String words, {int results = 1, DateTime? after}) async {
    final http.Response res;
    try {
      res = await _http.get(_search(words, results: results, after: after)).timeout(_wait);
    } catch (_) {
      throw const YoutubeFailure('YouTube could not be reached. Check the internet connection.');
    }
    if (res.statusCode == 400) throw const YoutubeFailure('YouTube did not accept this key.');
    if (res.statusCode == 403) throw const YoutubeFailure("This key can't search YouTube yet, or it has used today's searches. Check that YouTube Data API v3 is turned on for it.");
    if (res.statusCode != 200) throw YoutubeFailure('YouTube answered with an error (${res.statusCode}).');
    final body = jsonDecode(res.body);
    if (body is! Map) throw const YoutubeFailure('YouTube sent a reply Lumen could not read.');
    return body;
  }

  /// The id of the first video found, or null when there is none.
  Future<String?> firstVideo(String words) async {
    final items = (await _ask(words))['items'];
    if (items is! List || items.isEmpty) return null;
    final id = '${(items.first as Map?)?['id']?['videoId'] ?? ''}';
    return _videoId.hasMatch(id) ? id : null;
  }

  /// The highlights of one match: a video put up after [after], the kickoff,
  /// whose title names both teams and says it is highlights. Failing that, one
  /// that names either team, since titles often shorten a name (PSG, Man Utd).
  /// Null when there is none yet.
  Future<String?> matchHighlight(String home, String away, DateTime after) async => (await matchHighlights(home, away, after)).firstOrNull;

  /// Every video that may be the match's highlights, best first: those naming both teams, then either. The next
  /// is played when one's owner won't let it play outside YouTube (the owner, 2026-12-22: "blocked it from
  /// display on this website or application").
  Future<List<String>> matchHighlights(String home, String away, DateTime after) async {
    final items = (await _ask('$home vs $away highlights', results: 10, after: after))['items'];
    if (items is! List) return const [];
    final h = _teamWords(home);
    final a = _teamWords(away);
    final both = <String>[], either = <String>[];
    for (final item in items.whereType<Map<dynamic, dynamic>>()) {
      final id = '${item['id']?['videoId'] ?? ''}';
      final title = _plain('${item['snippet']?['title'] ?? ''}');
      if (!_videoId.hasMatch(id) || !_highlightWords.hasMatch(title)) continue;
      final hasH = h.any(title.contains);
      final hasA = a.any(title.contains);
      if (hasH && hasA) {
        both.add(id);
      } else if (hasH || hasA) {
        either.add(id);
      }
    }
    return [...both, ...either];
  }

  /// Whether the key works, by one small search.
  Future<bool> checkKey() async {
    try {
      await _ask('highlights');
      return true;
    } on YoutubeFailure catch (e) {
      if (e.message.startsWith('YouTube did not accept')) return false;
      rethrow;
    }
  }

  void close() => _http.close();
}

final _highlightWords = RegExp(r'highlight|resumen|resumo|extended|all goals|goles|gols|goals');
const _commonWords = {'fc', 'cf', 'sc', 'ac', 'as', 'afc', 'club', 'cd', 'sd', 'ud', 'rc', 'de', 'del', 'la', 'le', 'the', 'of', 'fk', 'sk', 'if', 'bk', 'sv', 'vfb', 'vfl', 'tsg', 'and'};

String _plain(String s) {
  const folds = {'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e', 'í': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o', 'ú': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n', 'ç': 'c', 'ş': 's', 'ğ': 'g', 'ı': 'i'};
  return s.toLowerCase().split('').map((c) => folds[c] ?? c).join();
}

// The words of a team's name that say which team it is.
List<String> _teamWords(String team) => [
  for (final w in _plain(team).split(RegExp(r'[^a-z0-9]+')))
    if (w.length >= 3 && !_commonWords.contains(w)) w,
];
