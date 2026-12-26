import 'package:flutter/foundation.dart' show LicenseEntry, LicenseRegistry;
import 'package:flutter/material.dart';

import '../core/data/settings_data.dart';
import '../core/sources/tmdb.dart' show tmdbCredit;
import '../core/store.dart';
import '../core/sync/vesper_account.dart';
import '../core/updates.dart';
import '../ui/look.dart';
import 'settings.dart' show showAddSource;
import 'settings_sections.dart';
import 'source_page.dart' show SettingLine, tell;
import 'update_prompt.dart' show CheckForUpdates;
import 'whats_changed.dart' show changeNotes, showChanges;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

const seenVersionPref = 'about.seen';
const showNewPref = 'about.show_new';
const enginePref = 'about.engine';

/// The highlights of each version, newest first. A small fix needs no entry, and
/// a version with none never shows a card.
const releaseNotes = <String, List<(String, String)>>{
  '1.0.0': [
    ('Movies & Shows', 'A new place for films and shows, with its own look. Add the add-ons you use, then browse, search, keep a library and pick up where you left off.'),
    ('Pop out', 'Keep a film or show playing in a small window that stays on top while you do other things.'),
    ('Subtitles your way', 'Pick a subtitle font, size and style. Anime gets its own font unless you turn that off.'),
    ('Who is in it', 'Pause a film or episode to see its cast. Click someone to find what else they are in.'),
    ('Movies and Series start hidden', 'Your TV source\'s own Movies and Series are out of the way at first. Turn them on in Settings, Appearance.'),
  ],
  '0.1.16': [
    ('For You', 'A new group at the top of Live: your local stations first, then your sports channels, the big national channels, and stations from nearby cities. Tell Lumen where you live and it does the rest, from your own channels.'),
    ('Your sports and teams', 'A short setup asks where you live, the sports you follow and your teams. Run it again any time from Settings, For You.'),
    ('Add anything to For You', 'Add one channel from its menu, ticked channels from Edit channels, a whole group from its menu, or search from the Add channels button in For You.'),
    ('A clearer channel menu', 'The menu on a channel is now solid, so it is easy to read.'),
  ],
  '0.1.15': [
    ('Full screen at once', 'Going full screen from a preview carries on the same picture, with no new connection and no wait.'),
    ('Volume on previews', 'Previews have a volume bar in the corner, and the sound key now really mutes and unmutes.'),
    ('Arrange your groups', 'On Live, Arrange groups lets you drag channel groups into any order, or sort them in one press. Edit channels now sits over the channel list.'),
    ('Customize Sports', 'Choose the order of Your teams, Live now, Today, Coming up and the rest, and hide the ones you don\'t want.'),
    ('More logos show', 'Logos from sites whose security certificate has lapsed now load.'),
  ],
  '0.1.14': [
    ('Preview a game\'s feeds', 'A game\'s page opens with its preview at the top, beside the score and what else is on. Press Preview on any feed to see it playing there. Full screen, sound and close sit in its corner.'),
    ('Closes at once', 'Lumen leaves the screen the moment you close it, instead of lingering while streams wind down.'),
  ],
  '0.1.13': [
    ('Sound on any preview', 'Previews on Live, the Guide and a game page have a sound key in the corner. Turn it on once and the next previews keep it, until Lumen closes.'),
    ('Logos on Live', 'The preview on Live shows the channel\'s logo beside its name.'),
  ],
  '0.1.11': [
    ('Your setup, where you left it', 'Since 0.1.1, an update could open Lumen on an empty setup. Lumen now opens on the setup you first made, with its accounts, settings, teams and history.'),
  ],
  '0.1.10': [
    ('Clip what you just watched', 'On a live channel, press the scissors to keep the last 30 seconds, minute or five minutes. Clips sit under Recordings, in Clips.'),
    ('Move the window by the picture', 'While something plays, drag anywhere on the picture to move the window, even when it is maximized.'),
    ('Controls clear sooner', 'The player\'s controls now step out of the way a little faster.'),
  ],
  '0.1.8': [
    ('Recordings, even with Lumen closed', 'Schedule a show from the Guide and close Lumen. On a PC that is on or asleep, it starts by itself, out of sight, records the show and closes again.'),
    ('Clips are now Recordings', 'Shows and games you record live under Recordings.'),
  ],
  '0.1.7': [
    ('A roomier player bar', 'Taller, with bigger buttons, a bigger title and a thicker timeline, so it is easy to read and hit.'),
    ('LIVE takes you back', 'Gone back in a live channel? The LIVE tag turns grey. Press it to jump back to live.'),
  ],
  '0.1.6': [
    ('Check for updates', 'In Settings, right where it opens. If an update is out, the line at the top comes back, ready to install.'),
    ('Your setup is safe in every update', 'Just before an update installs, Lumen saves a whole copy of your sources, settings and profiles. If it cannot, it does not update.'),
  ],
  '0.1.4': [
    ('Updates wait at the top', 'A new version shows as a slim line at the top instead of a window in your way. Update now installs it there and then.'),
  ],
  '0.1.3': [
    ('Lumen\'s own colors', 'Gold on a warm evening black, from the logo. The old looks are still under Appearance.'),
    ('Adding a source fits on one screen', 'Every way in, from a link to a login, shows all its boxes at once, with nothing to scroll on a TV or a PC.'),
  ],
  '0.1.1': [
    ('Updates come to you', 'Lumen tells you the moment a new version is out. On a PC or an Android TV box, one press installs it, and everything you set up stays.'),
    ('A logo of its own', 'The evening star, on the app, its icon and the TV home screen.'),
  ],
  '0.1.0': [
    ('Settings grew up', 'Themes, interface size, keys you can change, and a far deeper Playback page. Search finds all of it.'),
    ('Scores that wait for your stream', 'Delay scores under Sports, so nothing spoils a game before you see it.'),
    ('Daily backups', 'Lumen keeps a week of copies under Advanced, so you can go back after a mistake.'),
  ],
};

/// What to show at launch, if anything. The first launch only takes note, because
/// nothing has changed for someone who has just arrived. After an update it is the
/// newest highlights since the version last seen, so a small fix that skipped a
/// bigger one still brings that one's card.
String? versionToAnnounce(Store s) {
  final seen = s.pref(seenVersionPref);
  if (seen == vesperVersion) return null;
  s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [seenVersionPref, vesperVersion]);
  if (seen == null || s.pref(showNewPref) == '0') return null;
  final unseen = releaseNotes.keys.where((v) => compareVersions(v, seen) > 0 && compareVersions(v, vesperVersion) <= 0);
  return unseen.isEmpty ? null : unseen.reduce((a, b) => compareVersions(a, b) >= 0 ? a : b);
}

Future<void> showWhatsNew(BuildContext context, String version) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    title: Text('New in Lumen $version', style: ts(21, w: FontWeight.w600)),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (title, body) in releaseNotes[version] ?? const <(String, String)>[])
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(title, style: ts(16, w: FontWeight.w600)), const SizedBox(height: 2), Text(body, style: ts(14.5, c: Ink0.dim))],
              ),
            ),
        ],
      ),
    ),
    actions: [Action0('Got it', main: true, onTap: () => Navigator.of(d).pop())],
  ),
);

/// Every package Vesper is built on and the license it came with, gathered from
/// what the build itself registered.
Future<Map<String, List<LicenseEntry>>> readLicenses() async {
  final out = <String, List<LicenseEntry>>{};
  await for (final l in LicenseRegistry.licenses) {
    for (final p in l.packages) {
      (out[p] ??= []).add(l);
    }
  }
  return Map.fromEntries(out.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
}

class _Licenses extends StatefulWidget {
  const _Licenses();
  @override
  State<_Licenses> createState() => _LicensesState();
}

class _LicensesState extends State<_Licenses> {
  Map<String, List<LicenseEntry>>? _all;
  String? _open;

  @override
  void initState() {
    super.initState();
    readLicenses().then((m) {
      if (mounted) setState(() => _all = m);
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final open = _open;
    return AlertDialog(
      title: Text(open ?? 'Open-source licenses', style: ts(21, w: FontWeight.w600)),
      content: SizedBox(
        width: 620,
        height: 420,
        child: all == null
            ? const Center(child: CircularProgressIndicator())
            : open != null
            ? SingleChildScrollView(child: SelectableText(all[open]!.expand((l) => l.paragraphs).map((p) => p.text).join('\n\n'), style: ts(13, c: Ink0.dim)))
            : ListView(
                children: [
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Video plays through libmpv and FFmpeg, under the LGPL, bundled by media_kit. Everything else Lumen is built on is listed here.', style: ts(14, c: Ink0.dim))),
                  for (final name in all.keys)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Card0(onTap: () => setState(() => _open = name), radius: 9, color: Colors.transparent, pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), child: Text(name, style: ts(14.5))),
                    ),
                ],
              ),
      ),
      actions: [
        if (open != null) TextButton(onPressed: () => setState(() => _open = null), child: const Text('Back to the list')),
        Action0('Close', main: true, onTap: () => Navigator.of(context).pop()),
      ],
    );
  }
}

/// Shows a waiting update, or looks for one when asked.
class _UpdateLine extends StatefulWidget {
  const _UpdateLine();
  @override
  State<_UpdateLine> createState() => _UpdateLineState();
}

class _UpdateLineState extends State<_UpdateLine> {
  String? _said;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([updateAvailable, updateRun]),
    builder: (context, _) {
      final u = updateAvailable.value;
      final note = u == null
          ? (_said ?? 'Lumen checks for a newer version when it opens and every hour.')
          : !u.installable
          ? 'Lumen ${u.version} is out. Update this TV from a computer.'
          : updateRun.busy
          ? 'Updating to Lumen ${u.version}. Its progress shows at the top.'
          : 'Lumen ${u.version} is ready.';
      return SettingLine(
        'Updates',
        note: note,
        trailing: u != null && u.installable && !updateRun.busy
            ? Action0('Update now', main: true, onTap: () => updateRun.start(u))
            // Also when one is known: checking again brings back a line put away with its ✕.
            : CheckForUpdates(onResult: (said) => setState(() => _said = said)),
      );
    },
  );
}

class AboutSection extends StatelessWidget {
  const AboutSection({super.key, this.onOpenSection});
  final ValueChanged<String>? onOpenSection;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final engine = s.pref(enginePref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Group0(
          children: [
            SettingLine('Version', note: 'The version of Lumen on this device.', trailing: Text(vesperVersion, style: ts(14.5).copyWith(fontFeatures: tabular))),
            const _UpdateLine(),
            SettingLine('Look for updates by itself', note: 'When Lumen opens, and every hour while it is open.', trailing: Switch(value: s.pref(updateCheckPref) != '0', onChanged: (v) => s.setPref(updateCheckPref, v ? '1' : '0'))),
            FutureBuilder<bool>(
              future: s.updatesEarly(),
              builder: (_, on) => SettingLine('New versions first', note: 'Some days before everyone. They may still have something wrong.', trailing: Switch(value: on.data ?? false, onChanged: (v) => s.setPref(updateEarlyPref, v ? '1' : '0'))),
            ),
            SettingLine('What\'s new', note: 'The highlights of this version, whenever you want them.', trailing: Action0('Show', onTap: () => showWhatsNew(context, vesperVersion))),
            SettingLine('What changed lately', note: 'Each batch of changes, newest first.', trailing: Action0('Show', onTap: () => showChanges(context, changeNotes.keys.toList()))),
            SettingLine('Show what\'s new after updates', note: 'A short card the first time you open a bigger update.', trailing: Switch(value: s.pref(showNewPref) != '0', onChanged: (v) => s.setPref(showNewPref, v ? '1' : '0'))),
            SettingLine('Playback engine', note: engine ?? 'Shown once something has played.'),
            SettingLine('Open-source licenses', note: 'The software Lumen is built on, and the license each one comes with.', trailing: Action0('View', onTap: () => showDialog<void>(context: context, builder: (_) => const _Licenses()))),
            SettingLine('Privacy', note: 'What Lumen keeps, what it sends and to whom.', trailing: Action0('Open', onTap: () => onOpenSection?.call('Privacy'))),
          ],
        ),
        const SizedBox(height: 18),
        Text('Lumen is a media player. It includes no channels or content. Add only sources you have the right to use.', style: ts(14.5, c: Ink0.dim)),
        const SizedBox(height: 8),
        Text(tmdbCredit, style: ts(13.5, c: Ink0.faint)),
      ],
    );
  }
}

class OverviewSection extends StatelessWidget {
  const OverviewSection({super.key, required this.onOpenSection, required this.onOpenSource});
  final ValueChanged<String> onOpenSection;
  final ValueChanged<int> onOpenSource;

  Widget _row({required String title, String? note, String? end, required VoidCallback onTap, IconData? icon}) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Card0(
      onTap: onTap,
      radius: 10,
      color: Colors.transparent,
      pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 19, color: Ink0.dim), const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500)),
                if (note != null) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim)),
              ],
            ),
          ),
          if (end != null) Padding(padding: const EdgeInsets.only(right: 6), child: Text(end, style: ts(13.5, c: Ink0.dim))),
          const Icon(Icons.chevron_right_rounded, size: 18, color: Ink0.dim),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final icons = {for (final (name, icon) in settingsSections) name: icon};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sources', style: ts(15, w: FontWeight.w600, c: Ink0.dim)),
        const SizedBox(height: 8),
        Group0(
          children: [
            for (final r in s.sourceList())
              _row(
                title: '${r['name']}',
                note: r['last_error'] != null ? plainErrorText(r['last_error'] as String) : (r['synced_at'] == null ? 'Not synced yet' : '${r['channels']} channels, synced ${agoText(r['synced_at'] as int)}'),
                onTap: () {
                  onOpenSection('Sources');
                  onOpenSource(r['id'] as int);
                },
              ),
            _row(title: 'Add a source', note: 'A playlist link, a file or an account.', icon: Icons.add_rounded, onTap: () => showAddSource(context)),
          ],
        ),
        for (final (group, names) in settingsGroups)
          if (group != null) ...[
            Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: Text(group, style: ts(15, w: FontWeight.w600, c: Ink0.dim))),
            Group0(
              children: [
                for (final n in names.where(sectionHere))
                  _row(title: sectionLabel(n), note: settingsBlurbs[n], icon: icons[n], end: n == 'About' ? vesperVersion : null, onTap: () => onOpenSection(n)),
              ],
            ),
          ],
        const SizedBox(height: 18),
        // Right where Settings opens, for when an update has not shown up by itself.
        const Center(child: CheckForUpdates()),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: 'Lumen $vesperVersion'));
              if (context.mounted) tell(context, 'Copied.');
            },
            child: Text('Lumen $vesperVersion. Click to copy', style: ts(13, c: Ink0.faint)),
          ),
        ),
      ],
    );
  }
}
