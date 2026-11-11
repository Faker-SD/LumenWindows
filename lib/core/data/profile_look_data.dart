import '../store.dart';

// Each profile's picture and lock (the owner's ask, 2026-11-10, as Nuvio's
// Edit Profile). Kept for the whole device, by profile id, beside the
// profile table.

/// The built-in pictures, in assets/avatars. Made with DiceBear from CC0 and
/// free-to-use styles; see assets/avatars/LICENSE.txt.
final profileAvatars = [
  for (var i = 1; i <= 12; i++) 'lorelei_$i',
  for (var i = 1; i <= 12; i++) 'notionists_$i',
  for (var i = 1; i <= 8; i++) 'openpeeps_$i',
  for (var i = 1; i <= 8; i++) 'pixelart_$i',
  for (var i = 1; i <= 4; i++) 'bottts_$i',
  for (var i = 1; i <= 4; i++) 'thumbs_$i',
];

String avatarAsset(String name) => 'assets/avatars/$name.png';

String profileAvatarPref(int id) => 'profile.avatar.$id';
String profileLockedPref(int id) => 'profile.locked.$id';

extension ProfileLook on Store {
  /// A built-in picture's name, a web address, or null for the letter.
  String? profileAvatar(int id) {
    final v = (pref(profileAvatarPref(id)) ?? '').trim();
    if (v.isEmpty) return null;
    if (v.startsWith('https://') || v.startsWith('http://')) return v;
    return profileAvatars.contains(v) ? v : null;
  }

  void setProfileAvatar(int id, String? v) => setPref(profileAvatarPref(id), v?.trim() ?? '');

  /// Whether the PIN is asked before this profile opens.
  bool profileLocked(int id) => pref(profileLockedPref(id)) == '1';
  void setProfileLocked(int id, bool on) => setPref(profileLockedPref(id), on ? '1' : '0');
}
