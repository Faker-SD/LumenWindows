import 'dart:io';

import 'package:path/path.dart' as p;

import '../db.dart';
import '../store.dart';
import 'backup_data.dart';

/// How many before-update copies are kept, newest first.
const updateCopiesKept = 2;

/// An update replaces only the program. Everything a person set up lives in
/// the support folder and the system keystore, which no installer touches. This
/// is the safety net under that: a whole copy of the library and every
/// profile, taken just before an update installs.
extension UpdateSafety on Store {
  String get updateCopiesDir => p.join(backupsDir, 'before-updates');

  /// Copies the database and every profile into `before-updates/to-<version>`,
  /// and returns that folder. Throws if any of it could not be written, so the
  /// update can stop rather than go ahead without a way back.
  Future<String> copyBeforeUpdate(String toVersion) async {
    final safe = toVersion.replaceAll(RegExp(r'[^0-9A-Za-z.\-]'), '_');
    final dir = Directory(p.join(updateCopiesDir, 'to-$safe'));
    if (await dir.exists()) await dir.delete(recursive: true);
    final people = Directory(p.join(dir.path, 'profiles'));
    await people.create(recursive: true);
    // VACUUM INTO writes a consistent copy of a database that is open and in use.
    db.execute('VACUUM main INTO ?', [p.join(dir.path, p.basename(dbPath))]);
    final open = activeProfile(db);
    db.execute('VACUUM me INTO ?', [p.join(people.path, '$open.db')]);
    // The other profiles are closed, so a plain copy is a whole one.
    final saved = Directory(p.dirname(profileFile(dbPath, open)));
    if (await saved.exists()) {
      await for (final f in saved.list()) {
        if (f is File && f.path.endsWith('.db') && p.basename(f.path) != '$open.db') await f.copy(p.join(people.path, p.basename(f.path)));
      }
    }
    if (!File(p.join(dir.path, p.basename(dbPath))).existsSync()) throw const FileSystemException('The copy of the library was not written.');
    await _keepNewest();
    return dir.path;
  }

  Future<void> _keepNewest() async {
    final root = Directory(updateCopiesDir);
    final all = [await for (final d in root.list()) if (d is Directory) d]..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    for (final old in all.skip(updateCopiesKept)) {
      await old.delete(recursive: true);
    }
  }
}
