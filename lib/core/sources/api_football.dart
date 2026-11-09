import 'dart:convert';

import 'package:http/http.dart' as http;

const _host = 'v3.football.api-sports.io';
const _wait = Duration(seconds: 10);

/// A failed request. Its text never quotes the address or the key.
class ApiFootballFailure implements Exception {
  const ApiFootballFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One player in a squad, with the address of their photo.
class SquadPlayer {
  const SquadPlayer(this.name, this.number, this.photo);
  final String name;
  final int? number;
  final String photo;

  Map<String, Object?> toJson() => {'n': name, 'k': number, 'p': photo};
  static SquadPlayer? fromJson(Object? j) {
    if (j is! Map) return null;
    final p = j['p'];
    return p is String ? SquadPlayer('${j['n'] ?? ''}', j['k'] as int?, p) : null;
  }
}

/// API-Football, with the owner's own key. It asks two things only: a team's
/// id from its name, and that team's squad, each player with a photo. The
/// squad does not depend on the season, which a free key limits.
class ApiFootballClient {
  ApiFootballClient(this.key, {http.Client? client}) : _http = client ?? http.Client();
  final String key;
  final http.Client _http;

  Future<Map<dynamic, dynamic>> _ask(String path, Map<String, String> query) async {
    final http.Response res;
    try {
      res = await _http.get(Uri.https(_host, path, query), headers: {'x-apisports-key': key}).timeout(_wait);
    } catch (_) {
      throw const ApiFootballFailure('API-Football could not be reached. Check the internet connection.');
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw const ApiFootballFailure('API-Football did not accept this key.');
    if (res.statusCode == 429) throw const ApiFootballFailure("This key has used today's requests. It starts again tomorrow.");
    if (res.statusCode != 200) throw ApiFootballFailure('API-Football answered with an error (${res.statusCode}).');
    final body = jsonDecode(res.body);
    if (body is! Map) throw const ApiFootballFailure('API-Football sent a reply Vesper could not read.');
    // It reports a bad key or a used-up day inside a 200 reply.
    final errors = body['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final text = '${errors.values.first}'.toLowerCase();
      if (text.contains('limit')) throw const ApiFootballFailure("This key has used today's requests. It starts again tomorrow.");
      throw const ApiFootballFailure('API-Football did not accept this key.');
    }
    return body;
  }

  /// The id of the team called [name], or null when none is found. A club is
  /// preferred to a national side of the same name.
  Future<int?> teamId(String name) async {
    final list = (await _ask('/teams', {'search': _searchable(name)}))['response'];
    if (list is! List || list.isEmpty) return null;
    final teams = list.whereType<Map<dynamic, dynamic>>().map((x) => x['team']).whereType<Map<dynamic, dynamic>>().toList();
    final club = teams.where((t) => t['national'] != true).firstOrNull ?? teams.firstOrNull;
    final id = club?['id'];
    return id is int ? id : null;
  }

  /// The current squad of team [id].
  Future<List<SquadPlayer>> squad(int id) async {
    final list = (await _ask('/players/squads', {'team': '$id'}))['response'];
    if (list is! List || list.isEmpty) return const [];
    final players = (list.first as Map?)?['players'];
    if (players is! List) return const [];
    return [
      for (final p in players.whereType<Map<dynamic, dynamic>>())
        if (p['photo'] is String) SquadPlayer('${p['name'] ?? ''}', p['number'] as int?, p['photo'] as String),
    ];
  }

  /// Whether the key works, by asking how much of today it has left. This
  /// costs none of the day's requests.
  Future<bool> checkKey() async {
    try {
      await _ask('/status', const {});
      return true;
    } on ApiFootballFailure catch (e) {
      if (e.message.contains('did not accept')) return false;
      rethrow;
    }
  }

  void close() => _http.close();
}

// The search takes letters, numbers and spaces only, three or more of them.
String _searchable(String name) => name.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
