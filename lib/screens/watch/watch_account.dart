import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/sync/vesper_account.dart';
import '../../core/sync/lumen_sync.dart';
import '../../core/sync/vesper_sync.dart';
import '../../core/device.dart' show isTv;
import '../../ui/look.dart';
import '../../core/data/upkeep_data.dart';
import '../settings_device.dart' show reopenAppNow;
import '../source_page.dart' show askFirst;
import '../../ui/tv.dart' show TvField;
import '../../ui/watch_look.dart';
import 'watch_edit_profile.dart' show watchCard, watchField, watchSubHead;
import '../pair_screen.dart' show showAccountPairScreen;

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
  // Tab from Email lands on Password, and Shift+Tab goes back (the owner,
  // 2026-11-17); Enter in Email moves on too.
  final _emailNode = FocusNode(debugLabel: 'account email');
  final _passwordNode = FocusNode(debugLabel: 'account password');
  final _url = TextEditingController();
  final _key = TextEditingController();
  // The sync code that locks the Live TV lists on the account, as on the TV and the phone.
  final _code = TextEditingController();
  bool _hasCode = false;
  bool _busy = false;
  bool _read = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    context.storeOnce.accountSession().then((_) {
      if (mounted) setState(() => _read = true);
    });
    context.storeOnce.readSecret(lumenCodeSecret).then((c) {
      if (mounted) setState(() => _hasCode = (c ?? '').trim().length >= 6);
    }, onError: (Object _) {
      // no keystore (tests): no code yet
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _emailNode.dispose();
    _passwordNode.dispose();
    _url.dispose();
    _key.dispose();
    _code.dispose();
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
      await LumenSync.running?.syncNow();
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
      about: 'Lumen accounts live on your own Supabase project. Paste its Project URL and its anon public key, from Project Settings, API. Every device needs the same two.',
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
      title: 'Lumen account',
      about: 'Sign in on your computer, phone and TV, and each keeps the same profiles, settings, addons, Library, Continue watching and Live TV sources.',
      children: [
        CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.tab): _passwordNode.requestFocus},
          child: _box(
            TextField(
              controller: _email,
              focusNode: _emailNode,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              style: wt(15),
              decoration: watchField('Username'),
              onSubmitted: (_) => _passwordNode.requestFocus(),
            ),
          ),
        ),
        const SizedBox(height: 10),
        CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.tab, shift: true): _emailNode.requestFocus},
          child: _box(
          TextField(
            controller: _password,
            focusNode: _passwordNode,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            style: wt(15),
            decoration: watchField('Password'),
            onSubmitted: (_) => _go(() => context.storeOnce.signIn(_email.text, _password.text)),
          ),
          ),
        ),
        const SizedBox(height: 12),
        _rememberRow(),
      ],
    ),
    _big(_busy ? 'Signing in…' : 'Sign in', _busy ? null : () => _go(() => context.storeOnce.signIn(_email.text, _password.text))),
    const SizedBox(height: 10),
    // Sign in with your phone taken off on a PC: the phone often couldn't reach it (the owner, 2026-12-21)
    if (isTv) ...[
      _big('Sign in with your phone', _busy ? null : () => showAccountPairScreen(context, onSignedIn: () => mounted ? setState(() {}) : null), quiet: true),
      const SizedBox(height: 10),
    ],
    _big('Create an account', _busy ? null : () => _go(() => context.storeOnce.signUp(_email.text, _password.text)), quiet: true),
  ];

  // Remember this device (the owner, 2026-11-17), on unless turned off. Off,
  // for a device that is not yours: the next time Vesper starts it signs out
  // and clears the device, as Sign out does (main.dart, forgetThisDevice).
  Widget _rememberRow() {
    final s = context.store;
    final on = s.pref(rememberDevicePref) != '0';
    return Semantics(
      checked: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => s.setPref(rememberDevicePref, on ? '0' : '1'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeFocus(child: Checkbox(value: on, onChanged: (v) => s.setPref(rememberDevicePref, v == false ? '0' : '1'))),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Remember this device', style: wt(15, w: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      on ? 'Stays signed in when Lumen closes.' : 'Signs out and clears this device the next time Lumen starts. For a device that is not yours.',
                      style: wt(13, c: W0.text3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
          _line(a.email.contains('@$usernameDomain') ? 'Username' : 'Email', Text(accountName(a.email), style: wt(15, w: FontWeight.w600))),
          _line('Last synced', Text(st.busy ? 'Syncing…' : _when(st.at), style: wt(15, w: FontWeight.w600))),
          if (st.problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(st.problem!, style: wt(13.5, c: W0.text2)),
            ),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 10, children: [
            WPill(st.busy ? 'Syncing' : 'Sync now', icon: Icons.sync_rounded, onTap: st.busy ? null : () => LumenSync.running?.syncNow()),
            // another device's things, whole, here (as on the phone and the TV: the owner, 2026-12-02)
            WPill('Sync from…', icon: Icons.devices_rounded, onTap: st.busy ? null : _takeFrom),
          ]),
        ],
      ),
    ),
    watchCard(
      title: 'Sync code',
      about: _hasCode
          ? 'Set. Your Live TV lists come locked with it from your TV and phone, and go back the same way.'
          : 'Your Live TV lists travel locked with the sync code you chose on your TV or phone. Type the same code here to bring them.',
      children: [
        _box(TextField(controller: _code, obscureText: true, style: wt(15), decoration: watchField(_hasCode ? 'A new sync code' : 'Sync code'))),
        const SizedBox(height: 10),
        WPill('Save code', icon: Icons.lock_rounded, onTap: () async {
          final c = _code.text.trim();
          if (c.length < 6) {
            setState(() => _note = 'The sync code has at least 6 characters, as on your TV or phone.');
            return;
          }
          await context.storeOnce.writeSecret(lumenCodeSecret, c);
          _code.clear();
          if (!mounted) return;
          setState(() {
            _hasCode = true;
            _note = null;
          });
          await LumenSync.running?.syncNow();
        }),
      ],
    ),
    const SizedBox(height: 10),
    _big('Sign out', _busy ? null : _signOut),
    const SizedBox(height: 10),
    Text('Signing out clears this device, so Lumen starts as new. Everything stays in your account for the next sign-in.', style: wt(13, c: W0.text3)),
  ];

  // Signing out leaves the device as a fresh install, at the welcome (the
  // owner, 2026-11-17). What is here reaches the account first, then the
  // sign-out, so the account never sees the empty device; then the same
  // clearing as Privacy's Reset Vesper, and Vesper opens again by itself at
  // the welcome (closing for good was not wanted, 2026-11-17).
  Future<void> _signOut() async {
    final s = context.storeOnce;
    final here = isTv ? 'device' : 'PC';
    final go = await askFirst(
      context,
      'Sign out and clear this $here?',
      'Lumen keeps your account up to date, signs out, and deletes your sources, profiles and settings on this $here. They all stay in your account and come back when you sign in. Recorded videos stay in their folder. Lumen then opens again, as new.',
      'Sign out and clear',
    );
    if (!go || !mounted) return;
    setState(() => _busy = true);
    try {
      await LumenSync.running?.syncNow();
    } on Object {
      // Signing out still goes ahead; the account keeps its last copy.
    }
    await s.signOut();
    if (!mounted) return;
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const AlertDialog(content: Text('Signing out. Lumen opens again in a moment, as new.')));
    await s.resetEverything();
    await reopenAppNow();
  }

  Future<void> _takeFrom() async {
    final sync = LumenSync.running;
    if (sync == null) return;
    final devices = await sync.otherDevices();
    if (!mounted) return;
    if (devices == null || devices.isEmpty) {
      _tell(devices == null ? 'Couldn\'t reach the Lumen server. Check the connection.' : 'No other device has synced yet. Sync it once, then try again.');
      return;
    }
    final pick = await showDialog<LumenDevice>(
      context: context,
      builder: (d) => SimpleDialog(
        title: Text('Sync from…', style: ts(20, w: FontWeight.w600)),
        children: [
          for (final x in devices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, x),
              child: Row(children: [
                Icon(x.kind == 'tv' ? Icons.tv_rounded : x.kind == 'pc' ? Icons.computer_rounded : Icons.phone_iphone_rounded, size: 22),
                const SizedBox(width: 14),
                Expanded(child: Text(x.name, style: ts(15.5, w: FontWeight.w600))),
                Text(_when(x.at <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(x.at)), style: ts(13, c: Ink0.dim)),
              ]),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final go = await askFirst(
      context,
      'Sync from ${pick.name}?',
      'Continue watching, addons, Live TV lists, My list and settings become that device\'s, as it had them at its last sync. What\'s only on this PC goes. Your other devices take it at their next sync.',
      'Sync',
    );
    if (!go || !mounted) return;
    final said = await sync.takeFrom(pick.id);
    if (!mounted) return;
    _tell(said ?? 'Done: this PC is the same as ${pick.name} now.');
  }

  void _tell(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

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
