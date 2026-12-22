import 'package:flutter/material.dart';

import '../core/sync/lumen_sync.dart' show LumenSync, lumenCodeSecret;
import '../core/sync/vesper_sync.dart' show SyncState, syncState;
import '../ui/look.dart';

/// By the window's keys: "Bringing your things…" while the first sync since Lumen opened runs (signed in
/// again, it can take a while: the owner, 2026-12-21), and the sync code asked for when the account's Live
/// TV lists are locked and this PC has no code (signing out clears it with the rest).
class SyncCorner extends StatefulWidget {
  const SyncCorner({super.key});
  @override
  State<SyncCorner> createState() => _SyncCornerState();
}

class _SyncCornerState extends State<SyncCorner> {
  static bool _asked = false;

  bool _locked(SyncState st) => (st.problem ?? '').contains('sync code');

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
        title: const Text('Your sync code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your Live TV lists are on your account, locked with the sync code you chose on your TV or phone. Type it to bring them here.', style: ts(14, c: Ink0.dim)),
            const SizedBox(height: 12),
            TextField(controller: box, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Sync code'), onSubmitted: (v) => Navigator.of(d).pop(v)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Later')),
          FilledButton(onPressed: () => Navigator.of(d).pop(box.text), child: const Text('Bring my lists')),
        ],
      ),
    );
    box.dispose();
    final c = code?.trim() ?? '';
    if (c.length < 6 || !mounted) return;
    await context.storeOnce.writeSecret(lumenCodeSecret, c);
    await LumenSync.running?.syncNow();
  }

  @override
  Widget build(BuildContext context) {
    final st = syncState.value;
    if (_locked(st)) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: TextButton.icon(onPressed: _ask, icon: const Icon(Icons.lock_rounded, size: 15), label: Text('Type your sync code', style: ts(12.5))),
      );
    }
    if (!st.busy || st.at != null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8)),
          const SizedBox(width: 8),
          Text('Bringing your things from your account…', style: ts(12.5, c: Ink0.dim)),
        ],
      ),
    );
  }
}
