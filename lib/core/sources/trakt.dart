import 'dart:convert';

import 'package:http/http.dart' as http;

const _base = 'https://api.trakt.tv';
const _wait = Duration(seconds: 15);

/// The redirect address Trakt asks an app to register when it signs in with a
/// code on another screen, as Vesper does.
const traktRedirect = 'urn:ietf:wg:oauth:2.0:oob';

/// A failed request. Its text never quotes a key or a token.
class TraktFailure implements Exception {
  const TraktFailure(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// The owner's own Trakt app: its client id and secret, from trakt.tv/oauth/applications.
typedef TraktApp = ({String id, String secret});

/// What Trakt gave after sign-in. [expires] is in seconds since 1970.
typedef TraktTokens = ({String access, String refresh, int expires});

/// The code to type at Trakt's address to link Vesper.
typedef TraktCode = ({String device, String user, String url, int expiresIn, int interval});

/// Trakt's API, version 2, with the owner's own app.
class TraktClient {
  TraktClient(this.app, {this.token, http.Client? client}) : _http = client ?? http.Client();
  final TraktApp app;
  final String? token;
  final http.Client _http;

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'trakt-api-version': '2',
    'trakt-api-key': app.id,
    'User-Agent': 'Vesper',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<Object?> _send(String method, String path, [Object? body]) async {
    final http.Response res;
    try {
      final uri = Uri.parse('$_base$path');
      final data = body == null ? null : jsonEncode(body);
      final going = switch (method) {
        'GET' => _http.get(uri, headers: _headers),
        'DELETE' => _http.delete(uri, headers: _headers),
        _ => _http.post(uri, headers: _headers, body: data),
      };
      res = await going.timeout(_wait);
    } on Object {
      throw const TraktFailure('Trakt did not answer.');
    }
    if (res.statusCode == 204) return null;
    if (res.statusCode >= 300) {
      final why = switch (res.statusCode) {
        401 => 'Trakt refused the sign-in.',
        403 => 'Trakt refused this app. Check its client id.',
        420 => 'Your Trakt account has reached its list limit.',
        429 => 'Trakt asked Vesper to slow down.',
        _ => 'Trakt answered ${res.statusCode}.',
      };
      throw TraktFailure(why, status: res.statusCode);
    }
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const TraktFailure('Trakt sent something that is not JSON.');
    }
  }

  Future<Object?> get(String path) => _send('GET', path);
  Future<Object?> post(String path, Object body) => _send('POST', path, body);

  /// Checks the client id answers, before anyone signs in.
  Future<void> checkApp() async => get('/movies/trending?limit=1');

  Future<TraktCode> deviceCode() async {
    final j = await post('/oauth/device/code', {'client_id': app.id});
    if (j is! Map || j['device_code'] is! String) throw const TraktFailure('Trakt gave no code.');
    return (
      device: j['device_code'] as String,
      user: '${j['user_code']}',
      url: '${j['verification_url'] ?? 'https://trakt.tv/activate'}',
      expiresIn: (j['expires_in'] as num?)?.toInt() ?? 600,
      interval: (j['interval'] as num?)?.toInt() ?? 5,
    );
  }

  static TraktTokens _tokens(Object? j) {
    if (j is! Map || j['access_token'] is! String) throw const TraktFailure('Trakt gave no sign-in.');
    final created = (j['created_at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return (access: j['access_token'] as String, refresh: '${j['refresh_token'] ?? ''}', expires: created + ((j['expires_in'] as num?)?.toInt() ?? 86400));
  }

  /// Asks once whether the code was typed. Null while it waits; throws when
  /// it was refused or ran out.
  Future<TraktTokens?> pollDevice(String device) async {
    try {
      return _tokens(await post('/oauth/device/token', {'code': device, 'client_id': app.id, 'client_secret': app.secret}));
    } on TraktFailure catch (e) {
      return switch (e.status) {
        400 || 429 => null,
        404 => throw const TraktFailure('Trakt does not know that code. Start again.'),
        409 => throw const TraktFailure('That code was used already.'),
        410 => throw const TraktFailure('The code ran out. Start again.'),
        418 => throw const TraktFailure('The sign-in was turned down on Trakt.'),
        _ => throw e,
      };
    }
  }

  Future<TraktTokens> refresh(String refreshToken) async => _tokens(
    await post('/oauth/token', {'refresh_token': refreshToken, 'client_id': app.id, 'client_secret': app.secret, 'redirect_uri': traktRedirect, 'grant_type': 'refresh_token'}),
  );

  Future<void> revoke(String accessToken) async {
    try {
      await post('/oauth/revoke', {'token': accessToken, 'client_id': app.id, 'client_secret': app.secret});
    } on TraktFailure {
      // Forgetting the sign-in here is what matters.
    }
  }
}

/// A Trakt sync body for an IMDb id: a film, a whole series, or one episode
/// of a series by season and number, marked as watched at [watchedAt] when given.
Map<String, Object?> traktItem(String imdb, {bool show = false, int? season, int? episode, String? watchedAt}) {
  final ids = <String, Object?>{'imdb': imdb};
  if (!show && season == null) {
    return {
      'movies': [
        <String, Object?>{'ids': ids, 'watched_at': ?watchedAt},
      ],
    };
  }
  return {
    'shows': [
      <String, Object?>{
        'ids': ids,
        if (season != null)
          'seasons': [
            <String, Object?>{
              'number': season,
              'episodes': [
                <String, Object?>{'number': episode, 'watched_at': ?watchedAt},
              ],
            },
          ],
      },
    ],
  };
}
