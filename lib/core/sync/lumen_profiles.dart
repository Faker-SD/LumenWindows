part of 'lumen_sync.dart';

/// The profiles, the same on every device (the owner, 2026-12-03): each one's name and picture, place by
/// place. The account's are taken when they changed there, this PC's sent when they changed here; the
/// first time with both, the account's lead. None is removed, a missing one is added as a grown-up's, and
/// PINs and Kids stay each device's own.
extension LumenProfiles on LumenSync {
  List<Map<String, Object?>> _profilesHere() => [
    for (final p in s.profiles())
      {
        'name': p.name,
        // a web picture stays on this PC: the TV and the phone show only the built-in ones
        'avatar': switch (s.profileAvatar(p.id)) { final a? when !a.startsWith('http') => a, _ => '' },
      },
  ];

  void _profiles(Object? theirs, List<Map<String, Object?>> up) {
    if (s.kidsMode) return;
    final theirText = theirs is List ? jsonEncode(theirs) : null;
    var mine = jsonEncode(_profilesHere());
    final seen = s.pref('lumen.profiles_seen'), sent = s.pref('lumen.profiles_sent');
    if (theirs is List && theirText != seen && theirText != mine) {
      final here = s.profiles();
      for (var i = 0; i < theirs.length && i < 5; i++) {
        final o = theirs[i];
        if (o is! Map) continue;
        final name = '${o['name'] ?? ''}'.trim();
        final avatar = '${o['avatar'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        final id = i < here.length ? here[i].id : s.createProfile(name);
        if (id == null) continue;
        if (i < here.length && here[i].name != name) s.renameProfile(id, name);
        if (avatar.isNotEmpty && profileAvatars.contains(avatar)) s.setProfileAvatar(id, avatar);
      }
      mine = jsonEncode(_profilesHere());
      s.setPref('lumen.profiles_seen', theirText!);
      s.setPref('lumen.profiles_sent', mine);
      return;
    }
    if (mine == sent) return;
    if (theirs is! List || sent != null) up.add({'key': 'profiles', 'value': jsonDecode(mine)});
    s.setPref('lumen.profiles_sent', mine);
    s.setPref('lumen.profiles_seen', theirText ?? mine);
  }
}
