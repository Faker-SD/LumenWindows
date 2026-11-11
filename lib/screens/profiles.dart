import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/data/profile_data.dart';
import '../core/data/profile_look_data.dart';
import '../core/db.dart';
import '../core/kids.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_page.dart' show SettingLine, askFirst, tell;

const _keepOneOrdinary = 'Keep one profile that is not Kids, so someone can always reach Settings.';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar(this.p, {super.key, this.size = 26});
  final Profile p;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: ShapeDecoration(color: p.active ? context.accent : Ink0.hover, shape: squircle(size * 0.3)),
    child: Text(p.letter, style: ts(size * 0.46, w: FontWeight.w600, c: p.active ? onAccent(context.accent) : Ink0.text)),
  );
}

/// One masked box for four digits. [check] returns what to show when it refuses.
class _PinBox extends StatefulWidget {
  const _PinBox({required this.title, required this.note, required this.check});
  final String title;
  final String note;
  final String? Function(String pin) check;
  @override
  State<_PinBox> createState() => _PinBoxState();
}

class _PinBoxState extends State<_PinBox> {
  final _text = TextEditingController();
  Timer? _tick;
  String? _error;

  // The lockout counts down on screen, and the box stays shut until it ends.
  int get _wait => context.storeOnce.hasPin ? context.storeOnce.pinWait() : 0;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  void _typed(String v) {
    if (v.length < 4) return;
    final problem = widget.check(v);
    if (problem == null) {
      Navigator.of(context).pop(v);
      return;
    }
    _text.clear();
    setState(() => _error = problem);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wait = _wait;
    final shown = wait > 0 ? 'Too many tries. Try again in $wait seconds.' : _error;
    return AlertDialog(
      title: Text(widget.title, style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.note, style: ts(14.5, c: Ink0.dim)),
            const SizedBox(height: 14),
            TvField(
              open: true,
              child: TextField(
                controller: _text,
                enabled: wait == 0,
                autofocus: true,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                onChanged: _typed,
                style: ts(20),
                decoration: const InputDecoration(fillColor: Ink0.raised, hintText: '4 digits'),
              ),
            ),
            if (shown != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(shown, style: ts(14, c: Ink0.live))),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

Future<String?> _pinBox(BuildContext context, String title, String note, String? Function(String) check) => showDialog<String>(
  context: context,
  builder: (_) => _PinBox(title: title, note: note, check: check),
);

/// Asks for the PIN. True once it is right.
Future<bool> askPin(BuildContext context, {String note = 'This is a Kids profile. The PIN is needed to go further.'}) async {
  final s = context.storeOnce;
  final pin = await _pinBox(context, 'Enter the PIN', note, (v) {
    final r = s.checkPin(v);
    if (r == PinCheck.right) return null;
    if (r == PinCheck.locked) return 'Too many tries.';
    final left = s.pinTriesLeft;
    return s.pinWait() > 0 ? 'Too many tries.' : 'That PIN is not right. $left ${left == 1 ? 'try' : 'tries'} left.';
  });
  return pin != null;
}

Future<bool> _unlocked(BuildContext context) async => !context.storeOnce.kidsLocked || await askPin(context);

/// Picks a new PIN, entered twice. Changing one asks for the current one first.
Future<bool> choosePin(BuildContext context) async {
  final s = context.storeOnce;
  String? current;
  if (s.hasPin) {
    current = await _pinBox(context, 'Current PIN', 'Enter the PIN you have now.', (v) {
      // Checked by setPin below, where a wrong one counts against the lockout.
      return null;
    });
    if (current == null || !context.mounted) return false;
  }
  final first = await _pinBox(context, 'Choose a PIN', 'Four digits. It keeps a Kids profile inside its own space.', (_) => null);
  if (first == null || !context.mounted) return false;
  final second = await _pinBox(context, 'Enter it again', 'Just to be sure.', (v) => v == first ? null : 'That does not match.');
  if (second == null || !context.mounted) return false;
  final ok = s.setPin(first, current: current);
  if (context.mounted) tell(context, ok ? 'PIN saved.' : 'That current PIN is not right.');
  return ok;
}

/// Makes a profile Kids, setting the PIN first if there is none.
Future<void> _setKids(BuildContext context, Profile p, bool on) async {
  final s = context.storeOnce;
  if (!await _unlocked(context) || !context.mounted) return;
  if (on && !s.hasPin && !await choosePin(context)) return;
  if (!s.setProfileKids(p.id, on)) {
    if (context.mounted) tell(context, _keepOneOrdinary);
  } else if (on && p.active && context.mounted) {
    // Whatever was open was chosen before the filter applied.
    GoRouter.maybeOf(context)?.go('/home');
  }
}

Future<String?> _askName(BuildContext context, String title, String yes, {String start = ''}) {
  final c = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title, style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 340,
        child: TvField(
          open: true,
          child: TextField(
            controller: c,
            autofocus: true,
            maxLength: 30,
            onSubmitted: (v) => Navigator.of(d).pop(v),
            style: ts(16),
            decoration: const InputDecoration(fillColor: Ink0.raised, hintText: 'Name', counterText: ''),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel')),
        Action0(yes, main: true, onTap: () => Navigator.of(d).pop(c.text)),
      ],
    ),
  ).whenComplete(c.dispose);
}

Future<void> _create(BuildContext context) async {
  final s = context.storeOnce;
  if (!await _unlocked(context) || !context.mounted) return;
  final name = await _askName(context, 'New profile', 'Create');
  if (name == null || !context.mounted) return;
  if (s.createProfile(name) == null) tell(context, 'Use a name no other profile has.');
}

Future<void> _rename(BuildContext context, Profile p) async {
  final s = context.storeOnce;
  if (!await _unlocked(context) || !context.mounted) return;
  final name = await _askName(context, 'Rename profile', 'Save', start: p.name);
  if (name == null || !context.mounted) return;
  if (!s.renameProfile(p.id, name)) tell(context, 'Use a name no other profile has.');
}

Future<void> _delete(BuildContext context, Profile p) async {
  final s = context.storeOnce;
  if (!await _unlocked(context) || !context.mounted) return;
  final ok = await askFirst(context, 'Delete ${p.name}?', 'Their saved titles, watch history, resume points and followed teams go too. This cannot be undone. Sources and everything else stay.', 'Delete');
  if (!ok || !context.mounted) return;
  if (!s.deleteProfile(p.id)) tell(context, s.profiles().length < 2 ? 'Vesper needs at least one profile.' : _keepOneOrdinary);
}

/// Moves to [p], asking for the PIN when a Kids profile is being left.
Future<bool> enterProfile(BuildContext context, Profile p) async {
  final s = context.storeOnce;
  if (p.active) return true;
  final asked = s.kidsLocked;
  if (asked && !await askPin(context)) return false;
  // Locked in Edit profile: the PIN opens it, unless it was just entered.
  if (!asked && s.hasPin && s.profileLocked(p.id) && context.mounted && !await askPin(context, note: '${p.name} is locked. The PIN opens it.')) return false;
  return s.switchProfile(p.id);
}

class _Menu extends StatelessWidget {
  const _Menu(this.p);
  final Profile p;
  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Options for ${p.name}',
    icon: const Icon(Icons.more_horiz_rounded, size: 20, color: Ink0.dim),
    onSelected: (run) => run(),
    itemBuilder: (_) => [
      PopupMenuItem(value: () => _rename(context, p), child: const Text('Rename')),
      PopupMenuItem(value: () => _setKids(context, p, !p.kids), child: Text(p.kids ? 'Turn off Kids' : 'Make this a Kids profile')),
      PopupMenuItem(value: () => _delete(context, p), child: const Text('Delete')),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row(this.p, {required this.onTap});
  final Profile p;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Card0(
      onTap: onTap,
      color: Colors.transparent,
      hoverColor: Ink0.hover,
      radius: 12,
      pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          ProfileAvatar(p, size: 34),
          const SizedBox(width: 12),
          Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, w: p.active ? FontWeight.w600 : FontWeight.w400))),
          if (p.kids) Padding(padding: const EdgeInsets.only(right: 4), child: Text('Kids', style: ts(13, c: Ink0.dim))),
          _Menu(p),
        ],
      ),
    ),
  );
}

class _Picker extends StatelessWidget {
  const _Picker();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return AlertDialog(
      title: Text('Profiles', style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in s.profiles())
              _Row(p, onTap: () async {
                final go = GoRouter.of(context);
                final nav = Navigator.of(context);
                if (!await enterProfile(context, p)) return;
                nav.pop();
                go.go('/home');
              }),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
        Action0('New profile', icon: Icons.add_rounded, onTap: () => _create(context)),
      ],
    );
  }
}

/// The small control at the foot of the sidebar. Vesper has it only once there
/// is someone to tell apart. New profiles start from Settings until then.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key, this.compact = false});

  /// Only the avatar, for the collapsed side menu.
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final list = s.profiles();
    if (list.length < 2) return const SizedBox.shrink();
    final p = list.firstWhere((x) => x.active, orElse: () => list.first);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Card0(
        onTap: () => showDialog<void>(context: context, builder: (_) => const _Picker()),
        radius: 9,
        color: Colors.transparent,
        hoverColor: Ink0.text.withValues(alpha: 0.07),
        pad: EdgeInsets.symmetric(horizontal: compact ? 0 : 8, vertical: 4),
        child: Row(
          mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
          children: [
            ProfileAvatar(p),
            if (!compact) ...[
              const SizedBox(width: 9),
              Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14))),
              if (p.kids) Text('Kids', style: ts(12, c: Ink0.faint)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shown once at launch when there is more than one profile. Leaving a Kids
/// profile that was open last still takes the PIN, so restarting opens nothing.
class ProfileGate extends StatelessWidget {
  const ProfileGate({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Who is watching?', style: titleStyle),
          const SizedBox(height: 28),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            alignment: WrapAlignment.center,
            children: [
              for (final p in s.profiles())
                SizedBox(
                  width: 132,
                  child: Card0(
                    onTap: () async {
                      if (await enterProfile(context, p)) s.profilePicked();
                    },
                    pad: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                    child: Column(
                      children: [
                        ProfileAvatar(p, size: 60),
                        const SizedBox(height: 12),
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500)),
                        Text(p.kids ? 'Kids' : ' ', style: ts(12.5, c: Ink0.faint)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stands in front of a screen that a Kids profile may not reach. Every way to
/// the route lands here, so no link or shortcut needs its own check.
class PinGate extends StatefulWidget {
  const PinGate({super.key, required this.child});
  final Widget child;
  @override
  State<PinGate> createState() => _PinGateState();
}

class _PinGateState extends State<PinGate> {
  Store? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = context.store;
  }

  // The PIN opens this visit, not the rest of the evening.
  @override
  void dispose() {
    _store?.relock();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!context.store.kidsLocked) return widget.child;
    return Blank(
      'This is locked',
      'A Kids profile needs the PIN to open this.',
      action: Action0('Enter PIN', main: true, onTap: () async {
        await askPin(context);
        if (mounted) setState(() {});
      }),
    );
  }
}

class _GroupPicker extends StatefulWidget {
  const _GroupPicker();
  @override
  State<_GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends State<_GroupPicker> {
  String _filter = '';
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final rows = s.kidsGroups(filter: _filter);
    return AlertDialog(
      title: Text('Groups hidden from Kids', style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 460,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TvField(
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _filter = v),
                style: ts(15),
                decoration: const InputDecoration(fillColor: Ink0.raised, isDense: true, hintText: 'Find a group', prefixIcon: Icon(Icons.search_rounded, size: 18)),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: rows.isEmpty
                  ? Text('No groups match.', style: ts(14.5, c: Ink0.dim))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _GroupRow(rows[i], s),
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow(this.g, this.s);
  final Row0 g;
  final Store s;
  @override
  Widget build(BuildContext context) {
    final auto = g['adult'] == 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${g['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5)),
                Text(const {'live': 'Live', 'movie': 'Movies', 'series': 'Series'}[g['kind']] ?? '', style: ts(12.5, c: Ink0.faint)),
              ],
            ),
          ),
          if (auto) Text('Hidden by name', style: ts(13, c: Ink0.dim)) else Switch(value: g['kids_block'] == 1, onChanged: (on) => s.setKidsGroup(g['id'] as int, on)),
        ],
      ),
    );
  }
}

/// Settings, Profiles. Reached only with the PIN when a Kids profile is open.
class ProfilesSection extends StatelessWidget {
  const ProfilesSection({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final list = s.profiles();
    final kids = list.any((p) => p.kids);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Each profile has its own saved titles, watch history, resume points, followed teams and feed corrections. Sources, settings and recordings are shared.', style: ts(14.5, c: Ink0.dim)),
        const SizedBox(height: 14),
        Group0(children: [for (final p in list) _Row(p, onTap: null)]),
        const SizedBox(height: 12),
        Action0('New profile', icon: Icons.add_rounded, onTap: () => _create(context)),
        const Section('Kids'),
        Text('A Kids profile hides channels, movies and groups with adult words in their names, and any group you mark. Settings, sources and other profiles need the PIN. A word list misses things, so check what is left.', style: ts(14.5, c: Ink0.dim)),
        const SizedBox(height: 12),
        Group0(
          children: [
            SettingLine('PIN', note: s.hasPin ? 'Set. After $pinTries wrong tries it locks for a short while.' : 'Not set. You will be asked for one when you make a Kids profile.', trailing: Action0(s.hasPin ? 'Change' : 'Set', onTap: () => choosePin(context))),
            SettingLine('Groups hidden from Kids', note: 'Mark any group the word list missed.', trailing: Action0('Choose', onTap: () => showDialog<void>(context: context, builder: (_) => const _GroupPicker()))),
          ],
        ),
        if (kids && s.hasPin) ...[const SizedBox(height: 10), Text('Forgot the PIN? From a profile that is not Kids, delete the Kids profiles. The PIN goes with them.', style: ts(13.5, c: Ink0.faint))],
      ],
    );
  }
}
