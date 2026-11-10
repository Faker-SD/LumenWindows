import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/profile_data.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import '../profiles.dart' show askPin, enterProfile;

// Movies & Shows' own profile screen, as Nuvio's "Who's watching?" (the
// owner's ask, 2026-11-10): every profile as a big round picture, a key to
// add one, and Manage Profiles to rename or delete. The profiles are Vesper's
// own, so they are the same ones Live TV uses.

const _colors = [Color(0xFF3D7BD9), Color(0xFFD9583D), Color(0xFF3DB88A), Color(0xFFB04DD6), Color(0xFFE0A93A), Color(0xFF4DB6D6), Color(0xFFD64D7E), Color(0xFF7A8C3D)];

/// A profile's own color, the same every time.
Color watchProfileColor(Profile p) => _colors[p.id % _colors.length];

/// A profile's round picture: its first letter on its own color.
class WatchProfileFace extends StatelessWidget {
  const WatchProfileFace(this.p, {super.key, this.size = 120, this.lit = false});
  final Profile p;
  final double size;
  final bool lit;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: motion(context, W0.focus),
    width: size,
    height: size,
    padding: EdgeInsets.all(size * 0.045),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: lit ? W0.text : W0.line, width: size * 0.03),
    ),
    child: Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [watchProfileColor(p), Color.lerp(watchProfileColor(p), Colors.black, 0.45)!]),
      ),
      child: Text(p.letter, style: wt(size * 0.4, w: FontWeight.w800)),
    ),
  );
}

/// Opens Who's watching over everything. With [manage], it opens ready to
/// rename and delete.
Future<void> showWhoIsWatching(BuildContext context, {bool manage = false}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: motion(context, const Duration(milliseconds: 260)),
    pageBuilder: (_, _, _) => _WhoIsWatching(manage: manage, router: GoRouter.maybeOf(context)),
    transitionsBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: c),
  ),
);

class _WhoIsWatching extends StatefulWidget {
  const _WhoIsWatching({required this.manage, required this.router});
  final bool manage;
  final GoRouter? router;
  @override
  State<_WhoIsWatching> createState() => _WhoIsWatchingState();
}

class _WhoIsWatchingState extends State<_WhoIsWatching> {
  late bool _manage = widget.manage;

  Future<String?> _name(String title, String yes, {String start = ''}) {
    final c = TextEditingController(text: start);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: W0.raised,
        title: Text(title, style: wt(20, w: FontWeight.w700)),
        content: SizedBox(
          width: 340,
          child: TextField(
            controller: c,
            autofocus: true,
            maxLength: 30,
            onSubmitted: (v) => Navigator.of(d).pop(v),
            style: wt(16),
            decoration: InputDecoration(
              hintText: 'Name',
              counterText: '',
              filled: true,
              fillColor: W0.variant,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(d).pop(c.text), child: Text(yes)),
        ],
      ),
    ).whenComplete(c.dispose);
  }

  void _say(String t) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<bool> _open() async => !context.storeOnce.kidsLocked || await askPin(context);

  Future<void> _add() async {
    final s = context.storeOnce;
    if (!await _open() || !mounted) return;
    final n = await _name('New profile', 'Create');
    if (n == null || !mounted) return;
    if (s.createProfile(n) == null) _say('Use a name no other profile has.');
    setState(() {});
  }

  Future<void> _edit(Profile p) async {
    final s = context.storeOnce;
    if (!await _open() || !mounted) return;
    final what = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        backgroundColor: W0.raised,
        title: Text(p.name, style: wt(20, w: FontWeight.w700)),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(d).pop('rename'),
            child: Text('Rename', style: wt(15)),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(d).pop('delete'),
            child: Text('Delete', style: wt(15, c: const Color(0xFFFF6B6B))),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (what == 'rename') {
      final n = await _name('Rename profile', 'Save', start: p.name);
      if (n != null && mounted && !s.renameProfile(p.id, n)) _say('Use a name no other profile has.');
    } else if (what == 'delete') {
      final sure = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: W0.raised,
          title: Text('Delete ${p.name}?', style: wt(20, w: FontWeight.w700)),
          content: Text('Their Library, Continue watching, settings and history go too. This cannot be undone.', style: wt(14.5, c: W0.text2)),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Delete')),
          ],
        ),
      );
      if (sure == true && mounted && !s.deleteProfile(p.id)) _say(s.profiles().length < 2 ? 'Vesper needs at least one profile.' : 'That profile cannot be deleted now.');
    }
    if (mounted) setState(() {});
  }

  Future<void> _pick(Profile p) async {
    if (_manage) return _edit(p);
    final nav = Navigator.of(context);
    if (!await enterProfile(context, p)) return;
    if (!mounted) return;
    context.storeOnce.profilePicked();
    nav.pop();
    widget.router?.go('/watch');
  }

  Widget _tile({required Widget face, required String name, String? note, required VoidCallback onTap, String? semantics}) => SizedBox(
    width: 150,
    child: WFocus(
      onTap: onTap,
      radius: 999,
      grow: 1.06,
      builder: (_, lit) => Semantics(
        button: true,
        label: semantics ?? name,
        excludeSemantics: true,
        child: Column(
          children: [
            face,
            const SizedBox(height: 14),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: wt(18, w: FontWeight.w700, c: lit ? W0.text : W0.text2),
            ),
            if (note != null) Text(note, style: wt(12.5, c: W0.text3)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final list = s.profiles();
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: Alignment(-0.6, -0.6), radius: 1.3, colors: [Color(0xFF1E262E), Colors.black]),
              ),
            ),
          ),
          Positioned(
            top: 12,
            left: 12,
            child: IconButton(
              tooltip: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, color: W0.text),
            ),
          ),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_manage ? 'Manage profiles' : "Who's watching?", style: wt(40, w: FontWeight.w800, spacing: -0.8)),
                  const SizedBox(height: 44),
                  Wrap(
                    spacing: 28,
                    runSpacing: 28,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final p in list)
                        Builder(
                          builder: (_) => _tile(
                            face: Stack(
                              children: [
                                WatchProfileFace(p, lit: p.active && !_manage),
                                if (_manage)
                                  Positioned.fill(
                                    child: Container(
                                      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x88000000)),
                                      child: const Icon(Icons.edit_rounded, size: 34, color: W0.text),
                                    ),
                                  ),
                              ],
                            ),
                            name: p.name,
                            note: p.kids ? 'Kids' : null,
                            semantics: _manage ? 'Edit ${p.name}' : p.name,
                            onTap: () => _pick(p),
                          ),
                        ),
                      _tile(
                        face: Container(
                          width: 120,
                          height: 120,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: W0.line, width: 3.6),
                          ),
                          child: const Icon(Icons.add_rounded, size: 46, color: W0.text2),
                        ),
                        name: 'Add profile',
                        onTap: _add,
                      ),
                    ],
                  ),
                  const SizedBox(height: 44),
                  WFocus(
                    onTap: () => setState(() => _manage = !_manage),
                    radius: 999,
                    builder: (_, lit) => AnimatedContainer(
                      duration: motion(context, W0.focus),
                      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
                      decoration: BoxDecoration(
                        color: lit ? W0.hover : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: lit ? W0.text2 : W0.line, width: 1.5),
                      ),
                      child: Text(
                        _manage ? 'Done' : 'Manage Profiles',
                        style: wt(16, w: FontWeight.w600, c: W0.text2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
