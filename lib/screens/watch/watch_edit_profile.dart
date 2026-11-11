import 'package:flutter/material.dart';

import '../../core/data/profile_data.dart';
import '../../core/data/profile_look_data.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import '../profiles.dart' show askPin, choosePin;
import 'watch_profiles.dart' show WatchProfileFace;

// Edit profile, as Nuvio's (the owner's ask, 2026-11-10): the name, a picture
// from the built-in set or a web address, Kids, and a PIN lock.

/// A page title with a back arrow, for a page inside Settings.
Widget watchSubHead(String title, VoidCallback onBack) => Padding(
  padding: const EdgeInsets.only(bottom: 18),
  child: Row(
    children: [
      IconButton(
        tooltip: 'Back',
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back_rounded, color: W0.text),
      ),
      const SizedBox(width: 8),
      Text(title, style: wt(28, w: FontWeight.w800, spacing: -0.6)),
    ],
  ),
);

/// A card of the page, with a heading and a line under it.
Widget watchCard({String? title, String? about, required List<Widget> children}) => Container(
  margin: const EdgeInsets.only(bottom: 14),
  padding: const EdgeInsets.all(20),
  decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(18)),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (title != null) Text(title, style: wt(18, w: FontWeight.w700)),
      if (about != null) ...[const SizedBox(height: 6), Text(about, style: wt(13.5, c: W0.text3))],
      if (title != null || about != null) const SizedBox(height: 14),
      ...children,
    ],
  ),
);

InputDecoration watchField(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: wt(14.5, c: W0.text3),
  filled: true,
  fillColor: W0.surface,
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: W0.line),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: W0.line),
  ),
);

/// Opens Edit profile over everything, for Who's watching.
Future<void> showEditProfile(BuildContext context, int id) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (c) => Scaffold(
      backgroundColor: W0.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: WatchEditProfile(id: id, onBack: () => Navigator.of(c).pop()),
        ),
      ),
    ),
  ),
);

class WatchEditProfile extends StatefulWidget {
  const WatchEditProfile({super.key, required this.id, required this.onBack});
  final int id;
  final VoidCallback onBack;
  @override
  State<WatchEditProfile> createState() => _WatchEditProfileState();
}

class _WatchEditProfileState extends State<WatchEditProfile> {
  late final _name = TextEditingController(text: _p?.name ?? '');
  late final _url = TextEditingController(text: _urlNow ?? '');
  String? _note;

  Profile? get _p => context.storeOnce.profiles().where((x) => x.id == widget.id).firstOrNull;
  String? get _urlNow {
    final a = context.storeOnce.profileAvatar(widget.id);
    return a != null && a.startsWith('http') ? a : null;
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _say(String t) => setState(() => _note = t);

  Future<bool> _may() async => !context.storeOnce.kidsLocked || await askPin(context);

  Future<void> _rename() async {
    final s = context.storeOnce;
    final p = _p;
    if (p == null || _name.text.trim() == p.name) return;
    if (!await _may() || !mounted) return;
    if (!s.renameProfile(p.id, _name.text)) {
      _name.text = p.name;
      _say('Use a name no other profile has.');
    } else {
      _say('Name saved.');
    }
  }

  void _setUrl(String v) {
    final t = v.trim();
    if (t.isNotEmpty && !t.startsWith('https://') && !t.startsWith('http://')) return _say('Paste a link that starts with https://');
    context.storeOnce.setProfileAvatar(widget.id, t.isEmpty ? null : t);
    setState(() {});
  }

  Future<void> _kids(bool on) async {
    final s = context.storeOnce;
    if (!await _may() || !mounted) return;
    if (on && !s.hasPin && !await choosePin(context)) return;
    if (!s.setProfileKids(widget.id, on)) _say('Keep at least one profile that is not Kids.');
    if (mounted) setState(() {});
  }

  Future<void> _lock(bool on) async {
    final s = context.storeOnce;
    if (!await _may() || !mounted) return;
    if (on && !s.hasPin && !await choosePin(context)) return;
    s.setProfileLocked(widget.id, on);
    if (mounted) setState(() {});
  }

  Future<void> _delete() async {
    final s = context.storeOnce;
    final p = _p;
    if (p == null || !await _may() || !mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: W0.raised,
        title: Text('Delete ${p.name}?', style: wt(20, w: FontWeight.w700)),
        content: Text('Their Library, Continue watching, addons and settings go too. This cannot be undone.', style: wt(14.5, c: W0.text2)),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (s.deleteProfile(p.id)) {
      widget.onBack();
    } else {
      _say(s.profiles().length < 2 ? 'Vesper needs at least one profile.' : 'Keep at least one profile that is not Kids.');
    }
  }

  Widget _switchRow(String name, String about, bool on, ValueChanged<bool> onChanged) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: wt(15.5, w: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(about, style: wt(13, c: W0.text3)),
            ],
          ),
        ),
        Switch(value: on, onChanged: onChanged, key: ValueKey('switch $name')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final p = _p;
    if (p == null) return const SizedBox.shrink();
    final avatar = s.profileAvatar(p.id);
    final number = s.profiles().indexWhere((x) => x.id == p.id) + 1;
    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        watchSubHead('Edit profile', widget.onBack),
        watchCard(
          children: [
            Row(
              children: [
                WatchProfileFace(p, size: 96),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: wt(20, w: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('Profile $number  |  ${p.kids ? 'Kids' : 'Everyone'}${p.active ? '  |  In use now' : ''}', style: wt(14, c: W0.text2)),
                      const SizedBox(height: 4),
                      Text('Picture: ${avatar == null ? 'Letter' : (avatar.startsWith('http') ? 'From a link' : 'Built-in')}', style: wt(14, c: W0.text2)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Focus(
              onFocusChange: (on) {
                if (!on) _rename();
              },
              child: TextField(
                controller: _name,
                maxLength: 30,
                style: wt(16),
                decoration: watchField('Name').copyWith(counterText: ''),
                onSubmitted: (_) => _rename(),
              ),
            ),
            const SizedBox(height: 8),
            _switchRow('Kids profile', 'Only titles for children, and the PIN to leave it', p.kids, _kids),
          ],
        ),
        watchCard(
          title: 'Picture from a link',
          about: 'Paste a picture\'s link, or leave this empty to use the pictures below.',
          children: [
            Focus(
              onFocusChange: (on) {
                if (!on && _url.text.trim() != (_urlNow ?? '')) _setUrl(_url.text);
              },
              child: TextField(controller: _url, style: wt(15), decoration: watchField('https://example.com/picture.png'), onSubmitted: _setUrl),
            ),
          ],
        ),
        watchCard(
          title: 'Choose a picture',
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final a in profileAvatars)
                  WFocus(
                    key: ValueKey('avatar $a'),
                    onTap: () {
                      _url.clear();
                      s.setProfileAvatar(p.id, a);
                      setState(() {});
                    },
                    radius: 999,
                    grow: 1.08,
                    builder: (_, lit) => Container(
                      width: 68,
                      height: 68,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: avatar == a ? W0.accent : (lit ? W0.text2 : Colors.transparent), width: 3),
                      ),
                      child: ClipOval(child: Image.asset(avatarAsset(a), fit: BoxFit.cover, cacheWidth: 136)),
                    ),
                  ),
              ],
            ),
            if (avatar != null) ...[
              const SizedBox(height: 14),
              WPill(
                'Use the letter instead',
                onTap: () {
                  _url.clear();
                  s.setProfileAvatar(p.id, null);
                  setState(() {});
                },
              ),
            ],
          ],
        ),
        watchCard(
          title: 'Security',
          about: 'Ask for the PIN before switching into this profile.',
          children: [
            _switchRow('Lock with the PIN', s.hasPin ? 'Uses the same PIN as Kids profiles' : 'You choose a four-digit PIN first', s.profileLocked(p.id), _lock),
            const SizedBox(height: 12),
            if (s.hasPin) WPill('Change the PIN', icon: Icons.pin_rounded, onTap: () => choosePin(context)),
          ],
        ),
        watchCard(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Delete this profile', style: wt(15.5, w: FontWeight.w600)),
                ),
                TextButton(
                  onPressed: _delete,
                  child: Text(
                    'Delete',
                    style: wt(14.5, w: FontWeight.w700, c: const Color(0xFFFF6B6B)),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (_note != null) Text(_note!, style: wt(13.5, c: W0.text2)),
      ],
    );
  }
}

/// A profile's picture by itself, for anywhere a face is drawn.
Widget watchAvatarImage(String avatar, {required double size, required Widget fallback}) => avatar.startsWith('http')
    ? NetImage(avatar, width: size, height: size, cacheWidth: (size * 2).round(), failed: fallback)
    : Image.asset(avatarAsset(avatar), width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 2).round());
