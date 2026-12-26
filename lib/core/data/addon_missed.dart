import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../addons/addon_client.dart';
import '../log.dart';
import '../sources/failure.dart';
import '../store.dart';
import 'addon_data.dart';
import 'profile_data.dart';

/// An addon on the Lumen account that this device could not install.
class MissedAddon {
  const MissedAddon(this.link, this.problem);

  /// It may hold a key: never log, save or show it.
  final String link;
  final AddonProblem problem;

  /// The site it lives on, the only part of the link a screen may show.
  String get site => Uri.tryParse(link)?.host ?? '';
}

// Links in memory only, by the addon's base address; each sync fills them again.
final _missed = <String, MissedAddon>{};

// Taken off by the person, until the account no longer carries them.
final _dropped = <String>{};

// When a link last answered "not an addon", by its hash.
const _askedPref = 'addons.not_addon_at';
const _rest = Duration(days: 1);

/// The account's addons that would not install here. The owner's report of
/// 2026-12-25 showed one asked again every 2 minutes, with nothing on screen
/// to say which. One that isn't an addon now rests a day, as on the TV.
extension AddonMissed on Store {
  List<MissedAddon> get missedAddons => kidsMode ? const [] : _missed.values.toList();

  Map<String, int> _asked() {
    try {
      final j = jsonDecode(pref(_askedPref) ?? '{}');
      if (j is Map) return {for (final e in j.entries) if (e.value is int) '${e.key}': e.value as int};
    } on FormatException {
      // A spoiled note is simply written again.
    }
    return {};
  }

  void _noteAsked(String base, bool bad) {
    final all = _asked();
    final had = all.length;
    final old = DateTime.now().subtract(_rest).millisecondsSinceEpoch;
    all.removeWhere((_, at) => at < old);
    final key = sha256.convert(utf8.encode(base)).toString();
    final was = all.remove(key) != null;
    if (bad) all[key] = DateTime.now().millisecondsSinceEpoch;
    if (bad || was || had != all.length) setPref(_askedPref, jsonEncode(all));
  }

  /// Before the account's addons are put here: what the person took off leaves
  /// [want], so it leaves the account too, and what is gone from there is forgotten.
  void settleMissed(Map<String, Object?> want, Map<String, Object?> have) {
    _dropped.removeWhere((k) => have.containsKey(k) || !want.containsKey(k));
    want.removeWhere((k, _) => _dropped.contains(k));
    _missed.removeWhere((k, _) => have.containsKey(k) || !want.containsKey(k));
  }

  /// Installs one addon of the account's, or notes why it couldn't be.
  Future<void> addFromAccount(String base, String link) async {
    final at = _asked()[sha256.convert(utf8.encode(base)).toString()];
    if (at != null && DateTime.now().millisecondsSinceEpoch - at < _rest.inMilliseconds) {
      _missed[base] = MissedAddon(link, AddonProblem.notAddon);
      return;
    }
    try {
      await addAddon(link);
      _missed.remove(base);
    } on AddonFailure catch (e) {
      _missed[base] = MissedAddon(link, e.problem);
      _noteAsked(base, e.problem == AddonProblem.notAddon);
      vlog.info('account', 'An addon from Lumen could not be added: ${e.problem.name}');
    } on Object catch (e) {
      // why, in a word: never its link, which can hold a key
      vlog.info('account', 'An addon from Lumen could not be added: ${e.runtimeType}');
    }
  }

  /// Asked again now, at the person's word. Null when it installed, else why not.
  Future<AddonProblem?> retryMissed(MissedAddon m) async {
    final base = addonBase(m.link) ?? m.link;
    _noteAsked(base, false);
    await addFromAccount(base, m.link);
    changed();
    return _missed[base]?.problem;
  }

  /// Off the account, and so off every device, at the next sync.
  void dropMissed(MissedAddon m) {
    final base = addonBase(m.link) ?? m.link;
    _dropped.add(base);
    _missed.remove(base);
    _noteAsked(base, false);
    changed();
  }
}
