import 'dart:async';
import 'dart:io';

import '../db.dart';
import '../kids.dart';
import '../store.dart';
import 'addon_data.dart';
import 'home_data.dart';

class Profile {
  const Profile(this.id, this.name, {this.kids = false, this.active = false});
  final int id;
  final String name;
  final bool kids;
  final bool active;

  String get letter => name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase();
}

enum PinCheck { right, wrong, locked, unset }

const _unlockS = 300;
const rememberProfilePref = 'profiles.remember';
const _nameLimit = 30;

/// What only lasts while Vesper runs.
class _Session {
  bool? gate;
  int unlockedUntil = 0;
}

final _sessions = Expando<_Session>();

/// Profiles, the PIN and what a Kids profile may reach. Only one profile is open
/// at a time. See docs/adr/0004-profiles.md.
extension ProfileData on Store {
  _Session get _s => _sessions[this] ??= _Session();

  List<Profile> profiles() => [
    for (final r in sql('SELECT id, name, kids, active FROM profile ORDER BY id')) Profile(r['id'] as int, r['name'] as String, kids: r['kids'] == 1, active: r['active'] == 1),
  ];

  Profile get openProfile => profiles().firstWhere((x) => x.active, orElse: () => profiles().first);

  bool get kidsMode => sql('SELECT 1 FROM profile WHERE active = 1 AND kids = 1').isNotEmpty;

  /// True while a Kids profile is open and nobody has entered the PIN. Settings,
  /// Sources and other profiles stay shut until then.
  bool get kidsLocked => kidsMode && nowS() >= _s.unlockedUntil;

  /// Shuts things again, for when the owner leaves Settings.
  void relock() => _s.unlockedUntil = 0;

  /// The picker at launch. It appears once, and only when Vesper started with
  /// more than one profile.
  // with one profile too, once "Ask who's watching" was chosen on (the owner, 2026-12-02)
  bool get needsProfilePick => _s.gate ??= (profiles().length > 1 || pref(rememberProfilePref) == '0') && !rememberProfile;

  /// Settings, System, Remember last profile: launch straight into the
  /// profile open last, with no picker. For the whole device.
  bool get rememberProfile => pref(rememberProfilePref) == '1';
  set rememberProfile(bool on) => setPref(rememberProfilePref, on ? '1' : '0');

  void profilePicked() {
    _s.gate = false;
    changed();
  }

  /// Null when refused: an empty or repeated name, or a Kids profile with no PIN.
  int? createProfile(String name, {bool kids = false}) {
    final clean = _name(name);
    if (kidsLocked || clean == null || _taken(clean) || (kids && !hasPin)) return null;
    db.execute('INSERT INTO profile (name, kids) VALUES (?, ?)', [clean, kids ? 1 : 0]);
    final id = db.lastInsertRowId;
    changed();
    return id;
  }

  bool renameProfile(int id, String name) {
    final clean = _name(name);
    if (kidsLocked || clean == null || _taken(clean, except: id)) return false;
    db.execute('UPDATE profile SET name = ? WHERE id = ?', [clean, id]);
    changed();
    return true;
  }

  String? _name(String name) {
    final t = name.trim();
    return t.isEmpty || t.length > _nameLimit ? null : t;
  }

  bool _taken(String name, {int? except}) => profiles().any((x) => x.id != except && x.name.toLowerCase() == name.toLowerCase());

  /// Someone must always be able to reach Settings without the PIN being the
  /// only way in, so the last ordinary profile stays ordinary.
  bool _lastGrownUp(int id) => !profiles().any((x) => x.id != id && !x.kids);

  bool setProfileKids(int id, bool on) {
    if (kidsLocked || (on && (!hasPin || _lastGrownUp(id)))) return false;
    db.execute('UPDATE profile SET kids = ? WHERE id = ?', [on ? 1 : 0, id]);
    _dropUnusedPin();
    _afterAccessChange();
    return true;
  }

  bool deleteProfile(int id) {
    final all = profiles();
    final target = all.where((x) => x.id == id).firstOrNull;
    if (kidsLocked || target == null || all.length < 2 || (!target.kids && _lastGrownUp(id))) return false;
    if (target.active && !_open(all.firstWhere((x) => x.id != id && !x.kids).id)) return false;
    db.execute('DELETE FROM profile WHERE id = ?', [id]);
    // Its addon links hold debrid keys, and they go with it.
    unawaited(forgetProfileAddons(id));
    _dropUnusedPin();
    for (final end in ['', '-wal', '-shm']) {
      try {
        final f = File('${profileFile(dbPath, id)}$end');
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // A reader may still hold it. Ids are never reused, so nobody inherits it.
      }
    }
    if (target.active) {
      _afterAccessChange();
    } else {
      changed();
    }
    return true;
  }

  /// Closes one profile and opens another. False while [kidsLocked], or if a
  /// transaction is open. The old profile comes back if the new one will not open.
  bool switchProfile(int id) {
    if (kidsLocked) return false;
    if (id == openProfile.id) return true;
    if (!_open(id)) return false;
    _afterAccessChange();
    return true;
  }

  bool _open(int id) {
    if (!db.autocommit) return false;
    final was = activeProfile(db);
    db.execute('DETACH DATABASE me');
    try {
      attachProfile(db, dbPath, id);
    } catch (_) {
      attachProfile(db, dbPath, was);
      return false;
    }
    db.execute('UPDATE profile SET active = CASE id WHEN ? THEN 1 ELSE 0 END', [id]);
    return true;
  }

  // Home keeps its rows for a while, so they must not survive into a Kids profile.
  void _afterAccessChange() {
    relock();
    freshenShelves();
    changed();
  }

  Row0? get _lock => sql('SELECT * FROM kids_lock').firstOrNull;

  bool get hasPin => _lock != null;

  // With no Kids profile left the PIN guards nothing, and this is the way back
  // for an owner who forgot it: delete the Kids profile from an ordinary one.
  // A profile locked with it (Edit profile, Security) keeps it too.
  void _dropUnusedPin() => db.execute("DELETE FROM kids_lock WHERE NOT EXISTS (SELECT 1 FROM profile WHERE kids = 1) AND NOT EXISTS (SELECT 1 FROM pref WHERE name LIKE 'profile.locked.%' AND value = '1')");

  /// Seconds until another try is allowed. A clock wound back cannot make it
  /// longer than one lockout.
  int pinWait({int? now}) {
    final until = (_lock?['locked_until'] as int?) ?? 0;
    return (until - (now ?? nowS())).clamp(0, pinLockS);
  }

  int get pinTriesLeft => (pinTries - ((_lock?['fails'] as int?) ?? 0)).clamp(1, pinTries);

  /// Checks a PIN and counts a wrong one. Five in a row lock it for a minute,
  /// and each later miss locks it again, so guessing takes days. A right PIN opens
  /// Settings and other profiles for five minutes, or until the owner leaves.
  PinCheck checkPin(String pin, {int? now}) {
    final lock = _lock;
    if (lock == null) return PinCheck.unset;
    final t = now ?? nowS();
    if (pinWait(now: t) > 0) return PinCheck.locked;
    if (sameHash(pinHash(pin, lock['salt'] as String), lock['hash'] as String)) {
      db.execute('UPDATE kids_lock SET fails = 0, locked_until = 0');
      _s.unlockedUntil = t + _unlockS;
      return PinCheck.right;
    }
    final fails = (lock['fails'] as int) + 1;
    db.execute('UPDATE kids_lock SET fails = ?, locked_until = ?', [fails, fails >= pinTries ? t + pinLockS : 0]);
    return PinCheck.wrong;
  }

  /// Sets the PIN. Changing one needs the current one, even on an ordinary
  /// profile, and a wrong guess here counts like any other.
  bool setPin(String pin, {String? current}) {
    if (kidsLocked || !validPin(pin)) return false;
    if (hasPin && (current == null || checkPin(current) != PinCheck.right)) return false;
    final salt = newPinSalt();
    db.execute('INSERT OR REPLACE INTO kids_lock (id, salt, hash, fails, locked_until) VALUES (1, ?, ?, 0, 0)', [salt, pinHash(pin, salt)]);
    changed();
    return true;
  }

  /// Every group, with what the word list found and what the owner marked.
  List<Row0> kidsGroups({String filter = '', int limit = 200}) => sql(
    "SELECT id, name, kind, adult, kids_block FROM category WHERE name LIKE ? ORDER BY adult DESC, kids_block DESC, name COLLATE NOCASE LIMIT ?",
    ['%$filter%', limit],
  );

  void setKidsGroup(int id, bool blocked) {
    if (kidsLocked) return;
    db.execute('UPDATE category SET kids_block = ? WHERE id = ?', [blocked ? 1 : 0, id]);
    freshenShelves();
    changed();
  }

  /// For a page opened by id, which no list filtered first.
  bool kidsAllows(String id) => sql('SELECT 1 FROM item i WHERE i.id = ? AND $kidsSafe', [id]).isNotEmpty || !kidsMode;
}
