import 'package:flutter/material.dart';

import '../../core/sync/vesper_account.dart';
import '../../core/sync/vesper_sync.dart';
import '../../core/device.dart' show isTv;
import '../../ui/look.dart';
import '../../core/data/upkeep_data.dart';
import '../settings_device.dart' show closeAppNow;
import '../source_page.dart' show askFirst;
import '../../ui/tv.dart' show TvField;
import '../../ui/watch_look.dart';
import 'watch_edit_profile.dart' show watchCard, watchField, watchSubHead;

// Settings, You, Account (the owner's ask, 2026-11-10): sign in to a Vesper
// account, and every device signed in to it keeps the same profiles,
// settings, addons, Library, Continue watching and Live TV sources. Also
// opened from the first screen (welcome.dart), so a new TV can start from it.

/// A text box a remote passes over until OK, on a TV.
Widget _box(TextField f) => isTv ? TvField(child: f) : f;

class WatchAccount extends StatefulWidget {
  const WatchAccount({super.key, required this.onBack});

  /// Null inside Live TV's Settings (settings_sections.dart), whose own page
  /// already carries the title and the way back: the account shows as a part
  /// of that page rather than a page of its own.
  final VoidCallback? onBack;
  @override
  State<WatchAccount> createState() => _WatchAccountState();
}

class _WatchAccountState extends State<WatchAccount> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _url = TextEditingController();
  final _key = TextEditingController();
  bool _busy = false;
  bool _read = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    context.storeOnce.accountSession().then((_) {
      if (mounted) setState(() => _read = true);
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _go(Future<String?> Function() work) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    final said = await work();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = said;
    });
    if (said == null) {
      _password.clear();
      // Everything here goes up, and what the account has comes down.
      await VesperSync.running?.syncNow();
    }
  }

  String _when(DateTime? t) {
    if (t == null) return 'Not yet';
    final ago = DateTime.now().difference(t);
    if (ago.inSeconds < 60) return 'Just now';
    if (ago.inMinutes < 60) return '${ago.inMinutes} min ago';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Widget _line(String a, Widget b) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Text(a, style: wt(15, c: W0.text2)),
        const Spacer(),
        b,
      ],
    ),
  );

  Widget _big(String label, VoidCallback? onTap, {bool quiet = false}) => SizedBox(
    width: double.infinity,
    height: 56,
    child: quiet
        ? OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: Text(label, style: wt(16, w: FontWeight.w700)),
          )
        : FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: Text(
              label,
              style: wt(16, w: FontWeight.w700, c: W0.onAccent),
            ),
          ),
  );

  List<Widget> _server() => [
    watchCard(
      title: 'Account server',
      about: 'Vesper accounts live on your own Supabase project. Paste its Project URL and its anon public key, from Project Settings, API. Every device needs the same two.',
      children: [
        _box(TextField(controller: _url, style: wt(15), decoration: watchField('https://xxxx.supabase.co'))),
        const SizedBox(height: 10),
        _box(TextField(controller: _key, style: wt(15), decoration: watchField('anon public key'))),
      ],
    ),
    _big('Save', () {
      final u = _url.text.trim();
      if (!u.startsWith('https://') || _key.text.trim().length < 20) {
        setState(() => _note = 'Paste the whole Project URL, starting with https://, and the whole key.');
        return;
      }
      context.storeOnce.setSyncServer(u, _key.text);
      setState(() => _note = null);
    }),
  ];

  List<Widget> _signIn() => [
    watchCard(
      title: 'Vesper account',
      about: 'Sign in on your computer, phone and TV, and each keeps the same profiles, settings, addons, Library, Continue watching and Live TV sources.',
      children: [
        _box(TextField(controller: _email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], style: wt(15), decoration: watchField('Email'))),
        const SizedBox(height: 10),
        _box(
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            style: wt(15),
            decoration: watchField('Password'),
            onSubmitted: (_) => _go(() => context.storeOnce.signIn(_email.text, _password.text)),
          ),
        ),
      ],
    ),
    _big(_busy ? 'Signing in…' : 'Sign in', _busy ? null : () => _go(() => context.storeOnce.signIn(_email.text, _password.text))),
    const SizedBox(height: 10),
    _big('Create an account', _busy ? null : () => _go(() => context.storeOnce.signUp(_email.text, _password.text)), quiet: true),
  ];

  List<Widget> _signedIn(AccountSession a) => [
    ValueListenableBuilder<SyncState>(
      valueListenable: syncState,
      builder: (_, st, _) => watchCard(
        title: 'Account',
        children: [
          _line(
            'Status',
            Text(
              'Signed in',
              style: wt(15, w: FontWeight.w600, c: W0.accent),
            ),
          ),
          _line('Email', Text(a.email, style: wt(15, w: FontWeight.w600))),
          _line('Last synced', Text(st.busy ? 'Syncing…' : _when(st.at), style: wt(15, w: FontWeight.w600))),
          if (st.problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(st.problem!, style: wt(13.5, c: W0.text2)),
            ),
          const SizedBox(height: 14),
          WPill(st.busy ? 'Syncing' : 'Sync now', icon: Icons.sync_rounded, onTap: st.busy ? null : () => VesperSync.running?.syncNow()),
        ],
      ),
    ),
    _big('Sign out', _busy ? null : _signOut),
    const SizedBox(height: 10),
    Text('Signing out clears this device, so Vesper starts as new. Everything stays in your account for the next sign-in.', style: wt(13, c: W0.text3)),
  ];

  // Signing out leaves the device as a fresh install, at the welcome (the
  // owner, 2026-11-17). What is here reaches the account first, then the
  // sign-out, so the account never sees the empty device; then the same
  // clearing as Privacy's Reset Vesper, which closes Vesper.
  Future<void> _signOut() async {
    final s = context.storeOnce;
    final here = isTv ? 'device' : 'PC';
    final go = await askFirst(
      context,
      'Sign out and clear this $here?',
      'Vesper keeps your account up to date, signs out, and deletes your sources, profiles and settings on this $here. They all stay in your account and come back when you sign in. Recorded videos stay in their folder. Vesper closes; open it again to start as new.',
      'Sign out and clear',
    );
    if (!go || !mounted) return;
    setState(() => _busy = true);
    try {
      await VesperSync.running?.syncNow();
    } on Object {
      // Signing out still goes ahead; the account keeps its last copy.
    }
    await s.signOut();
    if (!mounted) return;
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const AlertDialog(content: Text('Signing out. Vesper will close.')));
    await s.resetEverything();
    await closeAppNow();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final a = s.accountNow;
    final back = widget.onBack;
    final parts = <Widget>[
        if (!_read) const SizedBox.shrink() else if (!s.syncReady) ..._server() else if (a == null) ..._signIn() else ..._signedIn(a),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_note!, style: wt(14, c: W0.text2)),
          ),
        if (s.syncReady && !s.syncBuiltIn && a == null)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: TextButton(onPressed: () => setState(() => s.setSyncServer('', '')), child: const Text('Change the account server')),
          ),
    ];
    if (back == null) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts);
    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [watchSubHead('Account', back), ...parts],
    );
  }
}
