# 0020. The Lumen account in place of the Vesper account

Date: 2026-12-01. Status: accepted (the owner).

## Decision

This branch (`lumen`) is Lumen for Windows: the Vesper app, renamed Lumen, with Lumen's logo, signing in with
the owner's Lumen account (the same Supabase project as Lumen on the TV, the phone and the iPad). Everything
else in Vesper stays as it is for now.

- Sign-in: Vesper's own account code, pointed at Lumen's project and its username domain
  (`users.lumentv.app`). The publishable key ships in the app, as on the phone.
- Sync: `lib/core/sync/lumen_sync.dart` replaces Vesper's sync. It reads and writes Lumen's `lumen_state`
  rows both ways, as the TV and the phone do: `addons`, `library`, `progress` and `lists`, plus a
  `device:<id>` row. Each part takes this PC's change since its last sync onto the account's copy, so
  nothing the PC can't show is taken from the other devices.
- The Live TV lists hold provider logins: they travel locked with the owner's sync code, AES-GCM with a
  PBKDF2-SHA256 key (120,000 rounds), the same format as the TV and the phone. The code stays in the
  keystore; the server never reads the lists.
- New dependency: `cryptography` ^2.7.0 (Apache 2.0), the same as Lumen's phone app. The owner approved it.
- The data folder is `%APPDATA%\com.lumentv\Lumen`, apart from Vesper's, so both can be on one PC.

## What leaves the device, beyond SECURITY.md

The Lumen account's rows above, to the owner's own Supabase project, only while signed in.
