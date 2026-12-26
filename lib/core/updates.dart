import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'data/settings_data.dart';
import 'device.dart';
import 'log.dart';

/// Where every copy of Vesper looks for a newer one. Empty: this copy has no
/// releases page of its own yet, so it never offers someone else's build.
/// Lumen for Windows' own (the owner's ask, 2026-12-02): the installer and this
/// file live on Lumen's public releases page, in its "windows" release.
const updateFeed = 'https://github.com/Faker-SD/lumen-tv/releases/download/windows/lumen-windows.json';

/// The same for a version still being tried, for those who get new versions first (the owner, 2026-12-25).
const updateFeedTest = 'https://github.com/Faker-SD/lumen-tv/releases/download/windows/lumen-windows-test.json';

/// '1' or '0' when set by hand: new versions some days before everyone.
const updateEarlyPref = 'updates.early';

/// The owner's own account, as its reports are named.
const ownerAccount = '7a8957ad';

/// Whether this copy gets them; the app says as it starts.
Future<bool> Function() updateEarly = () async => false;

/// Absent or anything but '0' means Vesper looks for updates by itself.
const updateCheckPref = 'updates.check';

/// How often a copy left open looks again.
const updateEvery = Duration(hours: 1);

/// For trying an update on a test build: `--dart-define=vesper.pretend_version=0.1.0`.
const _pretend = String.fromEnvironment('vesper.pretend_version');
String get runningVersion => _pretend.isEmpty ? vesperVersion : _pretend;

/// Which build in the feed is this device's. A Samsung TV has none it can use.
String get updatePlatform => isTizen ? 'samsung' : (Platform.isAndroid ? 'android' : 'windows');

/// Below zero when [a] is older than [b]. Missing parts count as zero, and
/// anything after a + or - is ignored, so 0.1 and 0.1.0+3 are the same version.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split(RegExp(r'[+-]')).first.split('.').map((s) => int.tryParse(s.trim()) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

class Update {
  const Update({required this.version, required this.notes, this.url, this.sha256, this.size});
  final String version;
  final String notes;

  /// Null where this device must be updated by hand, as on a Samsung TV.
  final String? url;
  final String? sha256;
  final int? size;

  bool get installable => url != null && sha256 != null;
}

/// The update in [feed] for [platform], if it is newer than [current]. A feed
/// that is malformed, or offers a link that is not https, offers nothing.
Update? updateFrom(Object? feed, {required String platform, required String current}) {
  if (feed is! Map) return null;
  final version = feed['version'];
  if (version is! String || compareVersions(version, current) <= 0) return null;
  final notes = feed['notes'] is String ? feed['notes'] as String : '';
  final build = feed[platform];
  if (build is! Map) return platform == 'samsung' ? Update(version: version, notes: notes) : null;
  final url = build['url'], sha = build['sha256'], size = build['size'];
  if (url is! String || !url.startsWith('https://') || sha is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return null;
  return Update(version: version, notes: notes, url: url, sha256: sha, size: size is int ? size : null);
}

/// What the feed offers this device, or null when it is current or the feed
/// cannot be reached. Never throws: a failed check is only a quiet log line.
/// Whether the last check reached the update page, so a check that finds
/// nothing can say "newest" or "could not reach" honestly.
bool lastCheckReached = false;

Future<Update?> checkForUpdate({http.Client? client, String? current, String? platform}) async {
  lastCheckReached = false;
  if (updateFeed.isEmpty && client == null) return null;
  final c = client ?? http.Client();
  try {
    final res = await c.get(Uri.parse(updateFeed)).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      vlog.info('update', 'feed answered ${res.statusCode}');
      return null;
    }
    final u = updateFrom(jsonDecode(res.body), platform: platform ?? updatePlatform, current: current ?? runningVersion);
    lastCheckReached = true;
    if (!await updateEarly()) return u;
    final t = await _testUpdate(c, platform: platform ?? updatePlatform, current: u?.version ?? current ?? runningVersion);
    return t ?? u;
  } catch (e) {
    vlog.info('update', 'check failed: ${e.runtimeType}');
    return null;
  } finally {
    if (client == null) c.close();
  }
}

// The version being tried, when it is past [current]. None there, or an answer it can't read: nothing.
Future<Update?> _testUpdate(http.Client c, {required String platform, required String current}) async {
  try {
    final res = await c.get(Uri.parse(updateFeedTest)).timeout(const Duration(seconds: 15));
    return res.statusCode == 200 ? updateFrom(jsonDecode(res.body), platform: platform, current: current) : null;
  } on Object {
    return null;
  }
}

class UpdateFailed implements Exception {
  const UpdateFailed(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloads [u] into [dir] and checks it is exactly the file the feed named.
/// A file that does not match is deleted, never run.
Future<File> downloadUpdate(Update u, Directory dir, {http.Client? client, void Function(double done)? progress}) async {
  if (!u.installable) throw const UpdateFailed('This device updates by hand.');
  final c = client ?? http.Client();
  await dir.create(recursive: true);
  final file = File(p.join(dir.path, Platform.isAndroid ? 'Vesper-${u.version}.apk' : 'Vesper-Setup-${u.version}.exe'));
  try {
    final res = await c.send(http.Request('GET', Uri.parse(u.url!))).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw UpdateFailed('The download answered ${res.statusCode}.');
    final total = res.contentLength ?? u.size;
    final sink = file.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        got += chunk.length;
        if (total != null && total > 0) progress?.call(got / total);
      }
    } finally {
      await sink.close();
    }
    if ((await sha256.bind(file.openRead()).first).toString() != u.sha256) {
      await file.delete();
      throw const UpdateFailed('The download was damaged. Try again.');
    }
    return file;
  } on UpdateFailed {
    rethrow;
  } on TimeoutException {
    if (file.existsSync()) await file.delete();
    throw const UpdateFailed('The download stalled. Check the connection and try again.');
  } on Exception {
    if (file.existsSync()) await file.delete();
    throw const UpdateFailed('The download did not finish. Check the connection and try again.');
  } finally {
    if (client == null) c.close();
  }
}

const _android = MethodChannel('vesper/update');

/// Hands a checked download to the system. On Windows the installer runs over
/// this copy and opens the new one, so Vesper closes. On Android the system
/// asks the person to confirm, and the first time to allow Vesper to install.
/// Returns 'permission' when Android sent them to allow it first.
Future<String> installUpdate(File file) async {
  if (Platform.isWindows) {
    await Process.start(file.path, const ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'], mode: ProcessStartMode.detached);
    vlog.info('update', 'installer started, closing');
    exit(0);
  }
  if (Platform.isAndroid) return (await _android.invokeMethod<String>('install', file.path)) ?? 'started';
  throw const UpdateFailed('This device updates by hand.');
}

/// The update waiting for this device, for any screen that wants to show it.
final updateAvailable = ValueNotifier<Update?>(null);

/// The version whose line was put away with its ✕, until Vesper next opens or
/// the person checks again.
final updateDismissed = ValueNotifier<String?>(null);

/// Check for updates, pressed: looks now, and brings the line back on top if
/// there is one, even after its ✕. Null when this is the newest, or GitHub
/// could not be reached.
Future<Update?> checkForUpdateNow({http.Client? client}) async {
  final u = await checkForUpdate(client: client);
  if (u != null) {
    updateAvailable.value = u;
    updateDismissed.value = null;
  }
  return u;
}

enum UpdateStage { ready, downloading, installing, confirm, allow, failed }

/// The one update being installed, shared by the strip at the top and About.
/// It only starts when the person presses Update now.
class UpdateRun extends ChangeNotifier {
  UpdateStage stage = UpdateStage.ready;

  /// Saves a whole copy of what the person set up, just before installing.
  /// If it throws, the update stops: nothing installs without a way back.
  Future<void> Function(Update u)? beforeInstall;

  /// How much has arrived, 0 to 1, or null while that is not yet known.
  double? done;
  String? problem;

  bool get busy => stage == UpdateStage.downloading || stage == UpdateStage.installing;

  Future<void> start(Update u, {Directory? into, http.Client? client}) async {
    if (busy) return;
    _set(UpdateStage.downloading);
    try {
      final dir = into ?? Directory(p.join((await getTemporaryDirectory()).path, 'vesper-update'));
      final file = await downloadUpdate(u, dir, client: client, progress: (d) {
        done = d;
        notifyListeners();
      });
      _set(UpdateStage.installing);
      try {
        await beforeInstall?.call(u);
      } catch (_) {
        vlog.info('update', 'the copy before updating failed, so the update stopped');
        throw const UpdateFailed('Lumen could not save a copy of your settings first, so it did not update. Nothing changed.');
      }
      // Windows closes Vesper here. Android shows its own screen to confirm on.
      final r = await installUpdate(file);
      _set(r == 'permission' ? UpdateStage.allow : UpdateStage.confirm);
    } catch (e) {
      _set(UpdateStage.failed, problem: e is UpdateFailed ? e.message : 'The update could not start. Try again.');
    }
  }

  void _set(UpdateStage s, {String? problem}) {
    stage = s;
    this.problem = problem;
    done = s == UpdateStage.installing ? 1 : null;
    notifyListeners();
  }
}

final updateRun = UpdateRun();

/// Looks now and then every [updateEvery], while [enabled] says so. The timer
/// is kept so the app can stop it.
Timer? _updateTimer;
void watchForUpdates(bool Function() enabled) {
  Future<void> look() async {
    if (!enabled()) return;
    final u = await checkForUpdate();
    if (u != null && (updateAvailable.value == null || compareVersions(u.version, updateAvailable.value!.version) > 0)) updateAvailable.value = u;
  }

  _updateTimer?.cancel();
  unawaited(look());
  _updateTimer = Timer.periodic(updateEvery, (_) => unawaited(look()));
}
