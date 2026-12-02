import 'dart:io';

import 'package:path/path.dart' as p;

/// On Windows, Vesper's data and saved passwords live in
/// %APPDATA%\<CompanyName>\<ProductName>, read from the exe's details in
/// windows/runner/Runner.rc. Changing either name moves everyone to an empty
/// folder, so they never change.
const dataCompany = 'com.lumentv';
const dataProduct = 'Lumen';

/// 0.1.1 to 0.1.10 shipped with both names as "Vesper", which moved the folder here.
// Lumen's own build (2026-12-01) never had a stray folder: a path that is never there.
const strayDataParts = ['com.lumentv', 'Lumen', 'never'];

/// Brings back data that 0.1.1 to 0.1.10 kept in the wrong folder. A copy that
/// only ever used that folder has it moved into place, passwords with it.
/// Where both folders hold a database, the original stays and the other is
/// left as it is. Runs before anything opens either folder.
Future<void> bringBackDataFolder(String appData) async {
  final home = Directory(p.join(appData, dataCompany, dataProduct));
  final stray = Directory(p.joinAll([appData, ...strayDataParts]));
  if (!File(p.join(stray.path, 'vesper.db')).existsSync()) return;
  if (File(p.join(home.path, 'vesper.db')).existsSync()) return;
  if (!home.existsSync()) {
    home.parent.createSync(recursive: true);
    try {
      await stray.rename(home.path);
      return;
    } on FileSystemException {
      // Something held a file open: copy instead, and keep the stray folder.
    }
  }
  await _copyInto(stray, home);
}

/// Copies [from] into [to], replacing what is there. The database goes last,
/// so a copy cut short is tried again on the next launch.
Future<void> _copyInto(Directory from, Directory to) async {
  await to.create(recursive: true);
  final last = <File>[];
  await for (final e in from.list()) {
    final target = p.join(to.path, p.basename(e.path));
    if (e is Directory) {
      await _copyInto(e, Directory(target));
    } else if (e is File) {
      if (p.basename(e.path) == 'vesper.db') {
        last.add(e);
      } else {
        await e.copy(target);
      }
    }
  }
  for (final f in last) {
    await f.copy(p.join(to.path, p.basename(f.path)));
  }
}
