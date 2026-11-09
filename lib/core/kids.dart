import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

/// True while no Kids profile is open. The profile table is in the main file,
/// so every connection can evaluate it.
const kidsOff = 'NOT EXISTS (SELECT 1 FROM profile WHERE active = 1 AND kids = 1)';

/// A row of `item` under alias [a] that a Kids profile may see. The one place
/// that says so: `liveVisible` and the media filters are built from it.
String kidsSafeAs(String a) => '($kidsOff OR ($a.adult = 0 AND ($a.category_id IS NULL OR $a.category_id NOT IN (SELECT id FROM category WHERE adult = 1 OR kids_block = 1))))';

/// [kidsSafeAs] for the usual alias `i`.
final kidsSafe = kidsSafeAs('i');

/// A row of `category` under alias `c` that a Kids profile may see.
const kidsSafeGroup = '($kidsOff OR (c.adult = 0 AND c.kids_block = 0))';

/// A `capture` row under alias `c`. Clips are shared, so a Kids profile sees only
/// those from channels it may watch. One whose channel has gone is left out,
/// since nothing vouches for it.
final kidsSafeClip = '($kidsOff OR c.item_id IN (SELECT i.id FROM item i WHERE $kidsSafe))';

/// A `reminder` row under alias `r`, joined to `item i`. Reminders are shared too.
final kidsSafeReminder = '($kidsOff OR r.item_id IS NULL OR $kidsSafe)';

// Whole words only, so Essex and Sussex stay. It errs towards hiding: a title
// such as Sex Education goes too. It cannot see a channel that does not say
// what it is, which is why the owner can also mark groups by hand.
final _adultWords = RegExp(
  r'(?<![\p{L}\p{N}])(?:'
  r'adults?|adultos?|adultes?|erwachsene|xxx+|porn|porno|pornos|pornhub|erotic|erotica|erotico|erotik|erotique|'
  r'nsfw|hentai|sex|sexo|sexe|sexy|nude|nudes|nudity|softcore|milf|jav|playboy|penthouse|hustler|brazzers|dorcel|'
  r'redlight|red\s+light|onlyfans|x[\s-]rated|r18|18\s?plus|18\s?only'
  r')(?![\p{L}\p{N}])'
  r'|(?<![\p{N}+])\+\s?18(?!\p{N})'
  r'|(?<![\p{N}])18\s?\+',
  caseSensitive: false,
  unicode: true,
);

/// Whether a channel, title or group name says it is for adults.
bool looksAdult(String? text) => text != null && _adultWords.hasMatch(text);

/// Stamps the word list onto categories and items. The importer calls this
/// inside the transaction that adds the rows, so a Kids profile never sees one
/// unmarked. It only writes rows whose answer changed.
void markAdult(Database db, {int? sourceId}) {
  markAdultGroups(db, sourceId: sourceId);
  final setItem = db.prepare('UPDATE item SET adult = ? WHERE id = ?');
  try {
    for (final r in db.select('SELECT id, name, title, adult FROM item ${sourceId == null ? '' : 'WHERE source_id = ?'}', [?sourceId])) {
      final on = adultItem(r['name'] as String?, r['title'] as String?) ? 1 : 0;
      if (on != r['adult']) setItem.execute([on, r['id']]);
    }
  } finally {
    setItem.close();
  }
}

/// The groups alone. The importer marks each row as it writes it.
void markAdultGroups(Database db, {int? sourceId}) {
  final setGroup = db.prepare('UPDATE category SET adult = ? WHERE id = ?');
  try {
    for (final r in db.select('SELECT id, name, adult FROM category ${sourceId == null ? '' : 'WHERE source_id = ?'}', [?sourceId])) {
      final on = looksAdult(r['name'] as String?) ? 1 : 0;
      if (on != r['adult']) setGroup.execute([on, r['id']]);
    }
  } finally {
    setGroup.close();
  }
}

bool adultItem(String? name, String? title) => looksAdult(name) || looksAdult(title);

const pinTries = 5;
const pinLockS = 60;
const _pinRounds = 4096;

final _fourDigits = RegExp(r'^\d{4}$');

bool validPin(String pin) => _fourDigits.hasMatch(pin);

String newPinSalt() {
  final r = Random.secure();
  return base64Encode(List<int>.generate(16, (_) => r.nextInt(256)));
}

/// PBKDF2 with SHA-256, one block. It keeps a PIN out of plain sight, but four
/// digits are only ten thousand guesses for anyone holding the file, so the
/// lockout does the real work.
String pinHash(String pin, String salt) {
  final mac = Hmac(sha256, utf8.encode(pin));
  var u = mac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
  final out = List<int>.of(u);
  for (var n = 1; n < _pinRounds; n++) {
    u = mac.convert(u).bytes;
    for (var i = 0; i < out.length; i++) {
      out[i] ^= u[i];
    }
  }
  return base64Encode(out);
}

/// Compares without stopping at the first difference.
bool sameHash(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
