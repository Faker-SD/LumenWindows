import 'package:flutter/material.dart';

import '../core/data/settings_data.dart' show SettingsData;
import '../core/sync/lumen_sync.dart' show LumenSync;
import '../core/sync/vesper_account.dart';
import '../core/sync/vesper_sync.dart' show SyncState, syncState;
import '../ui/look.dart';

/// By the window's keys: "Bringing your things…" while the first sync since Lumen opened runs (signed in
/// again, it can take a while: the owner, 2026-12-21), and the Lumen password asked for once when the account's
/// Live TV lists are locked and this PC has no key for them (no sync code since 2026-12-22).
class SyncCorner extends StatefulWidget {
  const SyncCorner({super.key});
  @override
  State<SyncCorner> createState() => _SyncCornerState();
}

class _SyncCornerState extends State<SyncCorner> {
  static bool _asked = false;

  bool _locked(SyncState st) => (st.problem ?? '').contains('Lumen password');

  @override
  void initState() {
    super.initState();
    syncState.addListener(_heard);
  }

  @override
  void dispose() {
    syncState.removeListener(_heard);
    super.dispose();
  }

  void _heard() {
    if (!mounted) return;
    setState(() {});
    // once a run: asked by itself when the lists turn out locked
    if (!_asked && _locked(syncState.value)) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _ask() : null);
    }
  }

  Future<void> _ask() async {
    final box = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Your Lumen password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your Live TV lists are on your account, locked. Type your Lumen password once to bring them here.', style: ts(14, c: Ink0.dim)),
            const SizedBox(height: 12),
            TextField(controller: box, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Password'), onSubmitted: (v) => Navigator.of(d).pop(v)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Later')),
          FilledButton(onPressed: () => Navigator.of(d).pop(box.text), child: const Text('Bring my lists')),
        ],
      ),
    );
    box.dispose();
    final c = code ?? '';
    final s = context.storeOnce, who = s.accountNow?.email;
    if (c.isEmpty || who == null || !mounted) return;
    // signed in again with it, which keeps the lists' key from it (vesper_account.dart)
    final problem = await s.signIn(who, c);
    if (problem != null) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    if (mounted) setState(() => _bringing = true);
    await LumenSync.running?.syncNow();
    // the lists come, then their channels are read: said until they're in, then that they are, for a moment
    for (var i = 0; i < 600 && mounted; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      final rows = context.storeOnce.sourceList();
      if (i > 3 && !syncState.value.busy && rows.isNotEmpty && rows.every((r) => r['synced_at'] != null)) break;
      setState(() {});
    }
    if (!mounted) return;
    setState(() {
      _bringing = false;
      _ready = true;
    });
    await Future<void>.delayed(const Duration(seconds: 6));
    if (mounted) setState(() => _ready = false);
  }

  bool _bringing = false, _ready = false;

  @override
  Widget build(BuildContext context) {
    final st = syncState.value;
    if (_locked(st)) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: TextButton.icon(onPressed: _ask, icon: const Icon(Icons.lock_rounded, size: 15), label: Text('Type your Lumen password', style: ts(12.5))),
      );
    }
    if (_ready) return _say('Your Live TV list is here.', done: true);
    if (_bringing) {
      final reading = context.storeOnce.sourceList().any((r) => r['synced_at'] == null);
      return _say(reading ? 'Reading your list\'s channels…' : 'Bringing your Live TV lists…');
    }
    if (!st.busy || st.at != null) return const SizedBox.shrink();
    return _say('Bringing your things from your account…');
  }

  Widget _say(String text, {bool done = false}) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (done) const Icon(Icons.check_circle_rounded, size: 15, color: Ink0.dim) else const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8)),
        const SizedBox(width: 8),
        Text(text, style: ts(12.5, c: Ink0.dim)),
      ],
    ),
  );
}
