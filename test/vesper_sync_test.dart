import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/profile_data.dart';
import 'package:vesper/core/data/profile_look_data.dart';
import 'package:vesper/core/data/watch_library_data.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/core/sync/vesper_account.dart';
import 'package:vesper/core/sync/vesper_sync.dart';

import 'quiet_store.dart';

void main() {
  group('mergeThree', () {
    test('a change on one side wins, deletions included', () {
      final base = {'a': 1, 'b': 1, 'c': 1};
      final here = {'a': 2, 'b': 1};
      final there = {'a': 1, 'b': 3, 'c': 1, 'd': 4};
      expect(mergeThree(base, here, there), {'a': 2, 'b': 3, 'd': 4});
    });
    test('both changed: the newer, else the account', () {
      expect(mergeThree({'a': 1}, {'a': 2}, {'a': 3}), {'a': 3});
      expect(mergeThree({'a': 1}, {'a': 9}, {'a': 3}, localNewer: (l, r) => (l as int) > (r as int)), {'a': 9});
    });
    test('the first time, both sides are kept', () {
      expect(mergeThree(null, {'a': 1}, {'b': 2}), {'a': 1, 'b': 2});
    });
    test('1.0 and 1 are the same', () {
      expect(mergeThree({'a': 1}, {'a': 1.0}, {'a': 1}), {'a': 1.0});
    });
  });

  group('two devices on one account', () {
    late Directory dir;
    Map<String, Object?>? row;
    final stores = <Store>[];

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      forgetAccountSession();
      dir = Directory.systemTemp.createTempSync('vsync');
      row = null;
      accountHttp = MockClient((r) async {
        final path = r.url.path;
        if (path.startsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode({
              'access_token': 'tok',
              'refresh_token': 'ref',
              'expires_in': 3600,
              'user': {'id': 'u1', 'email': 'a@b.c'},
            }),
            200,
          );
        }
        if (path == '/rest/v1/vesper_sync' && r.method == 'GET') return http.Response(jsonEncode([?row]), 200);
        if (path == '/rest/v1/vesper_sync' && r.method == 'POST') {
          // As the account's database keeps it: through JSON.
          row = jsonDecode(r.body) as Map<String, Object?>;
          return http.Response('', 201);
        }
        return http.Response('{}', 404);
      });
    });

    tearDown(() async {
      for (final s in stores) {
        s.dispose();
      }
      stores.clear();
      accountHttp = null;
      dir.deleteSync(recursive: true);
    });

    Store device(String name) {
      final d = Directory(p.join(dir.path, name))..createSync();
      final s = quietStore(p.join(d.path, 'v.db'), d.path);
      s.setSyncServer('https://x.supabase.co', 'k' * 40);
      stores.add(s);
      return s;
    }

    test('what one changes, the other gets, and a removal travels', () async {
      final pc = device('pc');
      expect(await pc.signIn('a@b.c', 'secret1'), isNull);
      pc.setWatchPref('watch.autoplay', 'best');
      pc.setPref('ui.clock', '1');
      pc.setPref('recording.dir', r'C:\Users\me\Videos');
      pc.saveToLibrary(const MetaPreview(id: 'tt0111161', type: 'movie', name: 'The Shawshank Redemption'));
      pc.setProfileAvatar(pc.openProfile.id, 'lorelei_3');
      pc.createProfile('Ana');
      await VesperSync.quiet(pc).syncNow();
      expect(row, isNotNull);

      final tv = device('tv');
      await VesperSync.quiet(tv).syncNow();
      expect(tv.watchPref('watch.autoplay'), 'best');
      expect(tv.pref('ui.clock'), '1');
      expect(tv.pref('recording.dir'), isNull, reason: 'a path stays on its own device');
      expect(tv.inLibrary('movie', 'tt0111161'), isTrue);
      expect(tv.profileAvatar(tv.openProfile.id), 'lorelei_3');
      expect(tv.profiles().map((x) => x.name), contains('Ana'));

      tv.removeFromLibrary('movie', 'tt0111161');
      await VesperSync.quiet(tv).syncNow();
      await VesperSync.quiet(pc).syncNow();
      expect(pc.inLibrary('movie', 'tt0111161'), isFalse, reason: 'removed on the TV, so removed on the PC');
      expect(pc.watchPref('watch.autoplay'), 'best', reason: 'nothing else moved');
    });

    test('an addon that does not answer here is not taken as removed', () async {
      addonHttp = MockClient((_) async => http.Response('down', 500));
      final pc = device('pc');
      await pc.signIn('a@b.c', 'secret1');
      final me = pc.openProfile.name.toLowerCase();
      row = {
        'data': {
          'v': 1,
          'prefs': <String, Object?>{},
          'sources': <String, Object?>{},
          'profiles': {
            me: {
              'name': pc.openProfile.name,
              'tables': <String, Object?>{},
              'addons': {
                'zz': {'link': 'https://bad.test/manifest.json', 'pos': 1, 'enabled': 1, 'added_at': 1},
              },
            },
          },
        },
      };
      await VesperSync.quiet(pc).syncNow();
      await VesperSync.quiet(pc).syncNow();
      final addons = ((((row!['data'] as Map)['profiles'] as Map)[me] as Map)['addons'] as Map);
      expect(addons.containsKey('zz'), isTrue);
      addonHttp = null;
    });

    test('a broken copy on the account stops nothing', () async {
      final pc = device('pc');
      await pc.signIn('a@b.c', 'secret1');
      row = {
        'data': {
          'v': 1,
          'prefs': 'nonsense',
          'profiles': {'x': 5},
          'sources': [1, 2],
        },
        'device': 'zz',
      };
      await VesperSync.quiet(pc).syncNow();
      expect(pc.profiles(), isNotEmpty);
    });
  });

  group('a username instead of an email (2026-11-24)', () {
    test('a name becomes an address that cannot take mail; an email stays as it is', () {
      expect(accountLogin(' Stefa '), 'stefa@users.vesper.invalid');
      expect(accountLogin('me@mail.com'), 'me@mail.com');
      expect(accountName('stefa@users.vesper.invalid'), 'stefa');
      expect(accountName('me@mail.com'), 'me@mail.com');
      expect(usernameProblem('stefa'), isNull);
      expect(usernameProblem('me@mail.com'), isNull);
      expect(usernameProblem('ab'), isNotNull);
      expect(usernameProblem('two words'), isNotNull);
      expect(usernameProblem(''), isNotNull);
    });

    test('sign up and sign in send the address, and an asked-for confirmation says what to turn off', () async {
      FlutterSecureStorage.setMockInitialValues({});
      forgetAccountSession();
      final dir = Directory.systemTemp.createTempSync('vuser');
      final sent = <String>[];
      var confirm = true;
      accountHttp = MockClient((r) async {
        sent.add('${r.url.path} ${(jsonDecode(r.body) as Map)['email']}');
        final ok = {
          'access_token': 'tok',
          'refresh_token': 'ref',
          'expires_in': 3600,
          'user': {'id': 'u1', 'email': 'stefa@users.vesper.invalid'},
        };
        if (r.url.path == '/auth/v1/signup') return http.Response(jsonEncode(confirm ? {'id': 'u1'} : ok), 200);
        return http.Response(jsonEncode(ok), 200);
      });
      final s = quietStore(p.join(dir.path, 'v.db'), dir.path);
      s.setSyncServer('https://x.supabase.co', 'k' * 40);
      try {
        expect(await s.signUp('Stefa', 'secret1'), contains('Confirm email'));
        confirm = false;
        expect(await s.signUp('Stefa', 'secret1'), isNull);
        expect(await s.signIn('stefa', 'secret1'), isNull);
        expect(sent, everyElement(endsWith('stefa@users.vesper.invalid')));
        expect(accountName((await s.accountSession())!.email), 'stefa');
        expect(await s.signUp('a b', 'secret1'), isNotNull, reason: 'not a username, and nothing is sent');
        expect(sent, hasLength(3));
      } finally {
        s.dispose();
        accountHttp = null;
        dir.deleteSync(recursive: true);
      }
    });
  });
}
