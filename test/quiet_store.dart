import 'package:vesper/core/data/settings_data.dart';
import 'package:vesper/core/db.dart';
import 'package:vesper/core/store.dart';

/// A store that sends no score requests, with the setting in place before it
/// opens. `Store` asks for scores from its constructor, and a test never reaches
/// the network.
Store quietStore(String path, String dir) {
  final db = openDb(path);
  db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [sportsEnabledPref, '0']);
  db.close();
  return Store(path, dir, dir);
}
