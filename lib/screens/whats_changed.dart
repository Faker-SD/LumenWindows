import 'package:flutter/material.dart';

import '../core/store.dart';
import '../ui/look.dart';
import 'settings_about.dart' show showNewPref;

// A short card at launch with what changed since the person last opened
// Vesper (the owner's ask, 2026-11-17), apart from the version's own notes:
// the owner builds and installs changes between versions, and wants each
// batch summed up. Every batch of changes adds an entry here, newest first.

const changesSeenPref = 'about.changes_seen';

/// Each batch of changes, newest first. An id is a date with a letter after it
/// for a second batch that day, so ids sort in order.
const changeNotes = <String, List<(String, String)>>{
  '2026-11-24': [
    ('Username and password', 'Your Vesper account signs in with a username and password, no email needed. An account made with an email still signs in with it.'),
    ('Sign in with your phone', 'On the welcome, QR code now signs in to your Vesper account: scan it and type your username and password on the phone. Account has the same button.'),
    ('No outside updates', 'Vesper no longer offers updates from somewhere else, so an Update can never replace your copy with another one.'),
  ],
  '2026-11-17b': [
    ('Sign out opens as new', 'Signing out clears this device and Vesper opens again by itself at the welcome, instead of closing.'),
    ('Sign in comes first', 'On the welcome, Sign in sits first beside Paste a link, QR code and Xtream login.'),
    ('Remember this device', 'Untick it when signing in on a device that is not yours: the next time Vesper starts, it signs out and clears it.'),
    ('Tab to Password', 'In Account, Tab goes from Email to Password, and Enter moves on too.'),
  ],
  '2026-11-17': [
    ('Arrange the sports bar', 'On Sports, press a sport (Fighting, Basketball…) and drag it left or right. All stays first.'),
    ('Account in Live TV', 'Settings now has Account: the same Vesper account as Movies & Shows. Sign in, and your sources, with their sign-ins, follow you to every device.'),
    ('Sign out starts over', 'Signing out of your Vesper account clears this device, so Vesper opens as new. Everything stays in your account for the next sign-in.'),
    ('What changed', 'This card, after each batch of changes. See it again in Settings, About.'),
  ],
  '2026-11-11b': [
    ('Smoother on a TV', 'Android TV draws video straight to the screen, and films start at up to 1080p, so a TV box keeps up.'),
    ('The remote everywhere', 'Movies player keys, Settings row by row, Back to the list, and the first Down in a channel shows its controls.'),
    ('Steadier rows', 'Moving along a row of posters no longer makes the page bob, and the arrow beside each row\'s name is gone.'),
  ],
  '2026-11-11': [
    ('Continue watching, your way', 'Wide pictures or posters like the rows below: Movies Settings, Look.'),
    ('Trailer that tells you', 'The Trailer window says when it is still looking, or when no copy is ready.'),
    ('Fewer pink pictures', 'A Dolby Vision-only copy is spotted sooner and gives way to the next source.'),
    ('A cleaner mini player', 'Its volume is a slim bar, and the "Removed" note leaves after 3 seconds.'),
  ],
};

/// The batches to show at launch, newest first, and notes the newest as seen.
/// With nothing set up yet (a first run, before the welcome is done), it waits
/// and shows the newest once there is a source.
List<String> changesToAnnounce(Store s) {
  final newest = changeNotes.keys.reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  final seen = s.pref(changesSeenPref);
  if (seen == newest) return const [];
  if (seen == null && !s.hasSource) return const [];
  s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [changesSeenPref, newest]);
  if (s.pref(showNewPref) == '0') return const [];
  if (seen == null) return [newest];
  return [for (final k in changeNotes.keys) if (k.compareTo(seen) > 0) k];
}

/// "Nov 17", from an id like '2026-11-17b'.
String changeDay(String id) {
  final d = DateTime.tryParse(id.substring(0, 10));
  if (d == null) return id;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[d.month - 1]} ${d.day}';
}

Future<void> showChanges(BuildContext context, List<String> ids) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    title: Text('What changed', style: ts(21, w: FontWeight.w600)),
    content: SizedBox(
      width: 460,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(d).height * 0.6),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final id in ids) ...[
                if (ids.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(changeDay(id), style: ts(13, c: Ink0.dim, w: FontWeight.w600)),
                  ),
                for (final (title, body) in changeNotes[id] ?? const <(String, String)>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(title, style: ts(16, w: FontWeight.w600)), const SizedBox(height: 2), Text(body, style: ts(14.5, c: Ink0.dim))],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [Action0('Got it', main: true, onTap: () => Navigator.of(d).pop())],
  ),
);
