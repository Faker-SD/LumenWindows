import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show md5, sha256;
import 'package:http/http.dart' as http;

import '../log.dart';
import '../store.dart';
import '../updates.dart' show ownerAccount, updateEarlyPref;

// A Vesper account (the owner's ask, 2026-11-10): sign in on the PC, the phone
// and the TV, and each keeps the same profiles, settings, addons, Library,
// Continue watching and Live TV sources. The account lives on a Supabase
// project the owner runs, reached through its plain web API, so no SDK is
// needed. See docs/sync.md for setting the project up.

/// The project, built in. Filled in once the owner's project exists, so every
/// copy of Vesper reaches it with nothing to type. Until then, Account asks.
/// Vesper's own project (the owner's, 2026-11-10). The key is Supabase's
/// publishable one, meant to ship inside apps: each account's row is kept to
/// itself by row-level security (docs/sync.md). A build can point elsewhere
/// with --dart-define.
// Lumen's own account (the owner's ask, 2026-12-01): the same project as Lumen
// on the TV, the phone and the iPad, with its publishable key.
const builtInSyncUrl = String.fromEnvironment('LUMEN_SYNC_URL', defaultValue: 'https://npykamabzkusungzcsbr.supabase.co');
const builtInSyncKey = String.fromEnvironment('LUMEN_SYNC_KEY', defaultValue: 'sb_publishable_gACX6Pq2vMChACXQleOkkg_6F54ty5u');

const syncUrlPref = 'sync.url';

/// '0' when Remember this device was turned off at sign-in: the next start
/// signs out and clears the device (main.dart). Kept on this device only.
const rememberDevicePref = 'account.remember';
const syncKeyPref = 'sync.key';

/// A username in place of an email (the owner's ask, 2026-11-24). The account
/// server wants an address, so a name with no @ becomes one on a reserved
/// domain that can never take mail. For these to sign up, the Supabase
/// project has Confirm email turned off (docs/sync.md). An email still works.
// Lumen's: a username "faker" is faker@users.lumentv.app inside, as the TV and the phone sign in.
const usernameDomain = 'users.lumentv.app';

/// What the account server is given for what was typed in the first box.
String accountLogin(String typed) {
  final t = typed.trim();
  return t.contains('@') ? t : '${t.toLowerCase()}@$usernameDomain';
}

/// The key the Live TV lists are locked with on the account, from its password, the same on the PC, the phone and
/// the TV (the owner, 2026-12-22: no sync code to type). The server never has the password, so it can't open them.
String listCodeFor(String login, String password) => sha256.convert(utf8.encode('lumen-lists|${login.trim().toLowerCase()}|$password')).toString();

/// Where the lists' key is kept, and the sync code used before it, kept until the lists are locked again.
const listCodeSecret = 'lumen-sync-code', oldListCodeSecret = 'lumen-sync-code-old';

/// How an account is shown: its username, or its email if it was made with one.
String accountName(String email) => email.toLowerCase().endsWith('@$usernameDomain') ? email.substring(0, email.length - usernameDomain.length - 1) : email;

/// Null when [typed] can be a username or is an email; otherwise why not.
String? usernameProblem(String typed) {
  final t = typed.trim();
  if (t.isEmpty) return 'Type a username.';
  if (t.contains('@')) return null;
  if (!RegExp(r'^[A-Za-z0-9._-]{3,30}$').hasMatch(t)) return 'A username is 3 to 30 letters or digits, and may have . _ or -.';
  return null;
}
const _sessionName = 'lumen-account';

/// Tests hand in a fake web client here.
http.Client? accountHttp;
final _shared = http.Client();
http.Client get _http => accountHttp ?? _shared;

class AccountFailure implements Exception {
  const AccountFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Who is signed in, and the keys that prove it.
class AccountSession {
  const AccountSession({required this.user, required this.email, required this.access, required this.refresh, required this.until});
  final String user;
  final String email;
  final String access;
  final String refresh;

  /// When [access] runs out, in ms since 1970.
  final int until;

  Map<String, Object?> toJson() => {'user': user, 'email': email, 'access': access, 'refresh': refresh, 'until': until};
  static AccountSession? fromJson(Object? j) => j is Map && j['user'] is String && j['refresh'] is String
      ? AccountSession(user: j['user'] as String, email: '${j['email'] ?? ''}', access: '${j['access'] ?? ''}', refresh: j['refresh'] as String, until: (j['until'] as num?)?.toInt() ?? 0)
      : null;

  static AccountSession _read(Map j) {
    final u = j['user'] is Map ? j['user'] as Map : const {};
    return AccountSession(
      user: '${u['id'] ?? ''}',
      email: '${u['email'] ?? ''}',
      access: '${j['access_token']}',
      refresh: '${j['refresh_token']}',
      until: DateTime.now().millisecondsSinceEpoch + ((j['expires_in'] as num?)?.toInt() ?? 3600) * 1000,
    );
  }
}

// What is known this run, so the keystore is read once.
AccountSession? _session;
bool _read = false;

extension VesperAccount on Store {
  /// Keeps the lists' key for [login] and [password]; a sync code here before stays aside, to open lists still locked
  /// with it and lock them again with the key.
  Future<void> takeListCode(String login, String password) async {
    final code = listCodeFor(login, password);
    final had = (await readSecret(listCodeSecret))?.trim() ?? '';
    if (had.isNotEmpty && had != code) await writeSecret(oldListCodeSecret, had);
    await writeSecret(listCodeSecret, code);
  }

  String get syncUrl {
    final u = builtInSyncUrl.isNotEmpty ? builtInSyncUrl : (pref(syncUrlPref) ?? '');
    return u.trim().replaceAll(RegExp(r'/+$'), '');
  }

  String get syncKey => (builtInSyncKey.isNotEmpty ? builtInSyncKey : (pref(syncKeyPref) ?? '')).trim();

  /// Whether a project is set, built in or typed.
  bool get syncReady => syncUrl.startsWith('https://') && syncKey.length > 20;

  /// Whether the project was built in, so Account need not show it.
  bool get syncBuiltIn => builtInSyncUrl.isNotEmpty && builtInSyncKey.isNotEmpty;

  void setSyncServer(String url, String key) {
    setPref(syncUrlPref, url.trim());
    setPref(syncKeyPref, key.trim());
  }

  Future<AccountSession?> accountSession() async {
    if (!_read) {
      _read = true;
      try {
        _session = AccountSession.fromJson(jsonDecode(await readSecret(_sessionName) ?? ''));
      } on Object {
        _session = null;
      }
    }
    return _session;
  }

  /// Already read: for screens, which cannot wait.
  AccountSession? get accountNow => _session;

  Future<void> _keep(AccountSession? s) async {
    _session = s;
    _read = true;
    await writeSecret(_sessionName, s == null ? null : jsonEncode(s.toJson()));
    changed();
  }

  // Supabase's newer publishable keys (sb_publishable_…) are not sign-ins, so
  // they go only as the apikey; the Authorization line carries a user's own.
  Map<String, String> _head({String? token}) => {
    'apikey': syncKey,
    if (token != null) 'Authorization': 'Bearer $token' else if (syncKey.startsWith('eyJ')) 'Authorization': 'Bearer $syncKey',
    'Content-Type': 'application/json',
  };

  Future<Object?> _post(String path, Object body, {String? token}) async {
    if (!syncReady) throw const AccountFailure('No account server is set.');
    final http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('$syncUrl$path'),
            headers: _head(token: token),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const AccountFailure('The account server did not answer. Try again.');
    } on Object {
      throw const AccountFailure('The account server could not be reached. Check the internet connection.');
    }
    final Object? j;
    try {
      j = res.body.isEmpty ? null : jsonDecode(res.body);
    } on FormatException {
      throw AccountFailure('The account server answered ${res.statusCode}.');
    }
    if (res.statusCode >= 400) {
      final said = j is Map ? (j['msg'] ?? j['error_description'] ?? j['message'] ?? j['error']) : null;
      throw AccountFailure(_plain('${said ?? 'The account server answered ${res.statusCode}.'}'));
    }
    return j;
  }

  // A username has no inbox, so the project must not ask to confirm one.
  static const _confirmOff = 'The account server still asks to confirm by email, which a username cannot do. In Supabase, Authentication, turn off Confirm email, then try again.';

  static String _plain(String s) => switch (s) {
    'Invalid login credentials' => 'That username and password do not match an account.',
    'Email not confirmed' => 'Open the email the account server sent, confirm it, then sign in.',
    'User already registered' => 'There is already an account with that name. Sign in instead.',
    _ when s.contains(usernameDomain) => _confirmOff,
    _ => s,
  };

  /// Null when signed in, or what went wrong in plain words.
  Future<String?> signIn(String email, String password) async {
    try {
      final j = await _post('/auth/v1/token?grant_type=password', {'email': accountLogin(email), 'password': password});
      if (j is! Map) return 'The account server gave an answer Lumen does not read.';
      await _keep(AccountSession._read(j));
      await takeListCode(accountLogin(email), password);
      vlog.info('account', 'Signed in');
      return null;
    } on AccountFailure catch (e) {
      return e.message;
    }
  }

  /// Makes an account. Null when signed in straight away; otherwise what to do.
  Future<String?> signUp(String email, String password) async {
    final bad = usernameProblem(email);
    if (bad != null) return bad;
    if (password.length < 6) return 'Use at least 6 characters for the password.';
    try {
      final j = await _post('/auth/v1/signup', {'email': accountLogin(email), 'password': password});
      if (j is Map && j['access_token'] != null) {
        await _keep(AccountSession._read(j));
        await takeListCode(accountLogin(email), password);
        return null;
      }
      if (!email.contains('@')) return _confirmOff;
      return 'Account made. Open the email the account server sent to confirm it, then sign in.';
    } on AccountFailure catch (e) {
      return e.message;
    }
  }

  Future<void> signOut() async {
    final s = await accountSession();
    if (s != null) {
      try {
        // this PC's sign-in alone: the server's usual sign-out ends every device's (the TV and the phone were
        // signed out with it, the owner, 2026-12-22)
        await _post('/auth/v1/logout?scope=local', const {}, token: s.access);
      } on Object {
        // Signed out here either way.
      }
    }
    await _keep(null);
    vlog.info('account', 'Signed out');
  }

  /// Whether the account answers with this PC signed in to it (Check Lumen).
  Future<bool> accountAnswers() async {
    final a = await freshSession();
    if (a == null) return false;
    try {
      return (await _http.get(Uri.parse('$syncUrl/auth/v1/user'), headers: _head(token: a.access)).timeout(const Duration(seconds: 15))).statusCode < 300;
    } on Object {
      return false;
    }
  }

  /// New versions some days before everyone (the owner, 2026-12-25): as set under About; not set, on for his own
  /// account, named as its reports are.
  Future<bool> updatesEarly() async {
    final set = pref(updateEarlyPref);
    return set != null ? set == '1' : await ownersAccount();
  }

  /// Whether it is the owner's own account that is signed in, named as its reports are.
  Future<bool> ownersAccount() async {
    final a = await accountSession();
    return a != null && '${md5.convert(utf8.encode(a.user))}'.startsWith(ownerAccount);
  }

  /// A problem report sent as it is (the owner, 2026-12-25): the account's server opens the public issue, with a key
  /// only it holds. False when signed out or not taken.
  Future<bool> sendReport(String title, String body) async {
    final a = await freshSession();
    if (a == null) return false;
    try {
      final r = await _http
          .post(Uri.parse('$syncUrl/rest/v1/rpc/lumen_report'), headers: _head(token: a.access), body: jsonEncode({'app': 'PC', 'title': title, 'body': body}))
          .timeout(const Duration(seconds: 25));
      return r.statusCode >= 200 && r.statusCode < 300;
    } on Object {
      return false;
    }
  }

  /// A key that still works, renewed when it is near its end. Null when
  /// signed out, or when the account server no longer knows this sign-in.
  Future<AccountSession?> freshSession() async {
    final s = await accountSession();
    if (s == null) return null;
    if (s.until - DateTime.now().millisecondsSinceEpoch > 120000) return s;
    try {
      final j = await _post('/auth/v1/token?grant_type=refresh_token', {'refresh_token': s.refresh});
      if (j is! Map) return null;
      final n = AccountSession._read(j);
      await _keep(AccountSession(user: n.user.isEmpty ? s.user : n.user, email: n.email.isEmpty ? s.email : n.email, access: n.access, refresh: n.refresh, until: n.until));
      return _session;
    } on AccountFailure catch (e) {
      // A refused key means the sign-in was ended elsewhere; a network fault leaves it for later.
      if (!e.message.contains('could not be reached') && !e.message.contains('did not answer')) await _keep(null);
      return null;
    }
  }

  /// The account's saved copy, or null when there is none yet.
  Future<({Map<String, Object?> data, String? device})?> fetchSynced(AccountSession s) async {
    final res = await _http.get(Uri.parse('$syncUrl/rest/v1/vesper_sync?select=data,device&user_id=eq.${s.user}'), headers: _head(token: s.access)).timeout(const Duration(seconds: 30));
    if (res.statusCode >= 400) throw AccountFailure('Reading the account answered ${res.statusCode}.');
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is! List || j.isEmpty || j.first is! Map) return null;
    final row = j.first as Map;
    final data = row['data'];
    return data is Map<String, Object?> ? (data: data, device: row['device'] as String?) : null;
  }

  Future<void> putSynced(AccountSession s, Map<String, Object?> data, String device) async {
    final res = await _http
        .post(
          Uri.parse('$syncUrl/rest/v1/vesper_sync?on_conflict=user_id'),
          headers: {
            ..._head(token: s.access),
            'Prefer': 'resolution=merge-duplicates,return=minimal',
          },
          body: jsonEncode({'user_id': s.user, 'data': data, 'device': device, 'updated_at': DateTime.now().toUtc().toIso8601String()}),
        )
        .timeout(const Duration(seconds: 60));
    if (res.statusCode >= 400) throw AccountFailure('Saving to the account answered ${res.statusCode}.');
  }
}

/// Forgets what was read this run. For tests.
void forgetAccountSession() {
  _session = null;
  _read = false;
}
