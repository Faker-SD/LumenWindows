import 'dart:io' show Directory, File, Platform, Process, ProcessStartMode, exit, pid;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../core/data/auto_report_data.dart';
import '../core/data/backup_data.dart';
import '../core/data/look_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/upkeep_data.dart';
import '../core/data/watch_data.dart';
import '../core/log.dart';
import '../core/sync/vesper_account.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'highlights.dart' show highlightsPlayHere;
import 'check_lumen.dart';
import 'send_report.dart';
import 'shortcuts_sheet.dart' show settingsJump;
import 'settings_look.dart' show SettingHead;
import 'source_page.dart' show SettingLine, askFirst, pickLocalFile, tell;

class StorageSection extends StatefulWidget {
  const StorageSection({super.key});
  @override
  State<StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends State<StorageSection> {
  StorageReport? _sizes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  Future<void> _measure() async {
    if (!mounted) return;
    final r = await context.storeOnce.storageReport().catchError((Object _) => const StorageReport(database: 0, guide: 0, schedule: 0, logs: 0, backups: 0));
    if (mounted) setState(() => _sizes = r);
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    await work().catchError((Object _) {});
    if (!mounted) return;
    setState(() => _busy = false);
    await _measure();
  }

  Widget _line(String title, String note, int? bytes, VoidCallback? onClear) => SettingLine(
    title,
    note: note,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(bytes == null ? 'Measuring' : sizeText(bytes), style: ts(14, c: Ink0.dim).copyWith(fontFeatures: tabular)),
        const SizedBox(width: 12),
        Action0('Clear', onTap: _busy ? null : onClear),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final images = PaintingBinding.instance.imageCache;
    final r = _sizes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(r == null ? 'Adding up what Lumen keeps here.' : '${sizeText(r.total)} saved on this ${isTv ? 'device' : 'PC'} in all.', style: ts(15)),
        const SizedBox(height: 12),
        Group0(
          children: [
            _line('Image and poster cache', 'Logos and posters held in memory. Lumen keeps none on disk, so this empties when it closes, and they download again as you browse.', images.currentSizeBytes, () {
              images.clear();
              images.clearLiveImages();
              setState(() {});
            }),
            _line('Guide data', 'Every programme from your guides. Channel matches stay. The guide is empty until the next refresh.', r?.guide, s.stage != null ? null : () async {
              if (await askFirst(context, 'Clear guide data?', 'Programme listings are deleted and the database is compacted. Sources, stars and history stay. The guide returns on the next refresh.', 'Clear guide')) _run(s.clearGuideData);
            }),
            _line('Score schedule', 'Games and scores saved from the public feed. They come back straight away unless score requests are off.', r?.schedule, () => _run(s.clearSchedule)),
            _line('Log files', 'What Lumen wrote down while running, for a problem report.', r?.logs, () => _run(vlog.clear)),
          ],
        ),
        const SizedBox(height: 12),
        Text('Daily backups take ${r == null ? 'a little' : sizeText(r.backups)}. They are managed under Advanced.', style: ts(13.5, c: Ink0.dim)),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 21, color: context.accent),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: ts(15.5, w: FontWeight.w500)),
              const SizedBox(height: 3),
              Text(body, style: ts(14.5, c: Ink0.dim)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Opens Vesper again from the start, as after a fresh install: after signing
/// out, which clears the device (the owner, 2026-11-17: closing for good was
/// not wanted, nor a moment with no window at all). On Windows a new copy
/// starts straight from Vesper's own file with [reopenFlag] and this copy's
/// number; this window stays until the new one is on screen and says so with a
/// small mark ([reopenMark]), then goes, so one window gives way to the other.
/// (Through cmd, it showed a console and Windows' "cannot find", 2026-11-17.)
/// On Android the box opens it again (TvBox `restart`). Anywhere else it
/// closes, as [closeAppNow].
Future<void> reopenAppNow() async {
  if (Platform.isWindows) {
    try {
      final mark = reopenMark(pid);
      if (mark.existsSync()) mark.deleteSync();
      await Process.start(Platform.resolvedExecutable, ['$reopenFlag=$pid'], mode: ProcessStartMode.detached);
      for (var i = 0; i < 60 && !mark.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (mark.existsSync()) mark.deleteSync();
    } on Object {
      // Closes all the same; the person opens it.
    }
  } else if (Platform.isAndroid) {
    try {
      await const MethodChannel('vesper/box').invokeMethod<bool>('restart');
    } on Object {
      // Older box code: it closes, and the person opens it.
    }
  }
  await closeAppNow();
}

/// Tells a Vesper started by [reopenAppNow] that it takes over from the copy
/// whose number follows ('--reopened=1234').
const reopenFlag = '--reopened';

/// Left by the new copy once its window shows, for the copy [before] to go.
File reopenMark(int before) => File(p.join(Directory.systemTemp.path, 'vesper-reopened-$before'));

/// The copy a Vesper started with [reopenFlag] takes over from, if it was.
int? reopenedFrom(List<String> args) {
  for (final a in args) {
    if (a.startsWith('$reopenFlag=')) return int.tryParse(a.substring(reopenFlag.length + 1));
  }
  return null;
}

/// Closes the app for good after a reset, with nothing left to go back to.
Future<void> closeAppNow() async {
  if (hasWindow) {
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }
  exit(0);
}

class PrivacySection extends StatelessWidget {
  const PrivacySection({super.key, this.onOpenSection});
  final ValueChanged<String>? onOpenSection;

  Future<void> _reset(BuildContext context) async {
    final s = context.storeOnce;
    final here = isTv ? 'device' : 'PC';
    final go = await askFirst(
      context,
      'Reset Lumen?',
      'This deletes everything Lumen keeps on this $here: sources and their sign-ins, profiles, stars, history, settings, backups and logs. Recorded videos stay in their folder. Lumen closes when it is done. This cannot be undone.',
      'Delete everything',
    );
    if (!go || !context.mounted) return;
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const AlertDialog(content: Text('Deleting. Lumen will close.')));
    await s.resetEverything();
    await closeAppNow();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What leaves this ${isTv ? 'device' : 'PC'}', style: ts(18, w: FontWeight.w600)),
        const SizedBox(height: 14),
        Card0(
          pad: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Column(
            children: [
              const _Point(Icons.dns_rounded, 'Your own provider', 'Lumen signs in, loads your lists, fetches any guide links you added and plays streams from the sources you added. Your provider sees your internet address and what you play, as with any player.'),
              const _Point(Icons.emoji_events_rounded, 'Public sports scores', 'Lumen asks ESPN\'s public scoreboard for game data by league and date, and loads team logos and player flags from it. Your teams, history and account are not part of the request. If a stream fails, the "why won\'t it play" check also opens a brief connection to that server to test your internet, and sends nothing over it.'),
              const _Point(Icons.image_rounded, 'Channel and poster images', 'Logos and posters load from the addresses your provider lists. Those servers see your internet address.'),
              const _Point(Icons.movie_filter_rounded, 'Movie and series details', 'Movies & Shows asks themoviedb.org for its lists, a title\'s details and pictures, the words you search, who is in the episode or film you play, and when a new film comes to streaming, with a TMDB key built into Lumen or your own. For your provider\'s movies and series, only with your own key, Lumen sends the title and year of the one you open. For an anime series, Movies & Shows also asks Cinemeta, Stremio\'s free public catalog, for its episode list by the show\'s IMDb id, so its seasons are numbered the usual way. Nothing about you or your provider goes with any of these.'),
              const _Point(Icons.label_outline_rounded, 'Filler episodes', 'When you open an anime series, Movies & Shows asks animefillerlist.com which of its episodes are filler. Only the show goes with it.'),
              const _Point(Icons.system_update_rounded, 'Updates', 'Lumen reads a small file from GitHub that names the newest version, when it opens and every hour while it is open, and downloads an update only when you press Update. Nothing about you goes with it. You can turn this off under About.'),
              if (Platform.isWindows)
                const _Point(Icons.smart_display_rounded, 'Game highlights', 'Only when you press Official highlights on a finished game. With your own YouTube key, Lumen sends the two teams\' names and the competition to YouTube\'s search with your key, then plays the first video in YouTube\'s own player, ads included, which YouTube treats like any visit to its site. Without a key, your browser opens the search instead.'),
              if (Platform.isWindows)
                const _Point(Icons.schedule_rounded, 'Recordings while closed', 'When you schedule a recording, Lumen sets one Windows task, "Lumen recordings", that starts it hidden in time to record, even from sleep, while you are signed in. It sends nothing anywhere, and goes when nothing is left to record or when Lumen is uninstalled.'),
              const _Point(Icons.lightbulb_rounded, 'Your lights', 'Only when you set up Lights. Lumen looks for a Lutron box, a Hue bridge or Govee, WiZ and LIFX lights on your own network and tells them how bright to be when a film starts, stops or ends. It talks to them directly, not over the internet. If you connect Alexa there, Lumen tells Voice Monkey, a service you sign up for yourself, which of your own buttons to press. Neither is told what plays.'),
              const _Point(Icons.bug_report_rounded, 'Problem reports', 'Only when you press Send report, after reading it. It goes to Lumen\'s account server, which puts it on GitHub, where anyone can read it. Sign-ins, addresses and channel names are taken out. Only on the account of Lumen\'s own developer does one go by itself.'),
              const _Point(Icons.block_rounded, 'Nothing else', 'No telemetry, analytics, crash reports or accounts. Your watch history, stars and team choices stay here.'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SettingLine('Send score requests', trailing: Switch(value: s.sportsEnabled, onChanged: (on) => s.setPref(sportsEnabledPref, on ? '1' : '0'))),
        const SettingLine('Passwords and keys', note: 'Passwords, portal MAC addresses and keys are kept in your system keystore. Never in the database, logs, backups or exports.'),
        SettingLine('Report a problem', note: 'A report you read first, with sign-ins and addresses taken out. It is sent only if you send it.', trailing: Action0('Open Support', onTap: () => onOpenSection?.call('Support'))),
        const SettingHead('Delete your data'),
        SettingLine('Reset Lumen', note: 'Deletes everything Lumen keeps on this ${isTv ? 'device' : 'PC'}, including sources and sign-ins. Recorded videos stay in their folder.', trailing: Action0('Reset', onTap: () => _reset(context))),
      ],
    );
  }
}

class AdvancedSection extends StatefulWidget {
  const AdvancedSection({super.key});
  @override
  State<AdvancedSection> createState() => _AdvancedSectionState();
}

class _AdvancedSectionState extends State<AdvancedSection> {
  late final _agent = TextEditingController(text: context.storeOnce.userAgentPref ?? '');
  String? _note;
  bool _bad = false;

  @override
  void dispose() {
    _agent.dispose();
    super.dispose();
  }

  void _say(String text, {bool bad = false}) {
    if (mounted) {
      setState(() {
        _note = text;
        _bad = bad;
      });
    }
  }

  Future<void> _save(Future<String> Function() work, String failed) async {
    try {
      _say('Saved to ${await work()}');
    } catch (_) {
      _say(failed, bad: true);
    }
  }

  /// Shows what a file holds, and changes nothing until that is agreed to.
  Future<void> _restore(String path) async {
    final s = context.storeOnce;
    final peek = await s.peekBackupFile(path);
    if (!mounted) return;
    if (peek == null) return _say('That file is not a Lumen backup.', bad: true);
    final when = peek.madeAt == null ? '' : ' Made ${dayText(peek.madeAt!.millisecondsSinceEpoch ~/ 1000)}.';
    if (!await askFirst(context, 'Restore this file?', 'It holds ${peek.summary}$when Preferences in the file replace the current ones, and stars and teams join what is here. A copy of what you have now is kept first.', 'Restore')) return;
    final r = await s.importBackup(path);
    _say(r.summary, bad: r.error != null);
  }

  Future<void> _pickRestore(String title) async {
    final path = await pickLocalFile(context, title: title, ends: const {'.json'});
    if (path != null) await _restore(path);
  }

  Future<void> _daily() async {
    final s = context.storeOnce;
    final list = await s.autoBackups();
    if (!mounted) return;
    if (list.isEmpty) return _say('There is no daily backup yet. The first is made a few minutes after Lumen opens.');
    final pick = await showDialog<AutoBackup>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Go back to a day', style: ts(21, w: FontWeight.w600)),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [for (final b in list) SettingLine(b.day, note: sizeText(b.bytes), trailing: Action0('Choose', onTap: () => Navigator.of(d).pop(b)))],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel'))],
      ),
    );
    if (pick != null) await _restore(pick.path);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card0(
          color: Ink0.hover,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.key_off_rounded, size: 20, color: context.accent),
              const SizedBox(width: 12),
              Expanded(child: Text('Sign-ins are not included. A backup never holds passwords or provider links, so add your sources again on a new PC, then restore.', style: ts(14.5))),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Group0(
          children: [
            SettingLine('Back up', note: 'Preferences, guide matches, and the stars and followed teams of the open profile, as a JSON file in ${s.recordingsDir}.', trailing: Action0('Back up', onTap: () => _save(s.exportBackup, 'The backup could not be saved.'))),
            SettingLine('Restore from a file', note: 'Opens a backup and shows what it holds. Nothing changes until you choose.', trailing: Action0('Choose a file', onTap: () => _pickRestore('Choose a backup'))),
            SettingLine('Daily backups', note: 'A copy is made each day and the last $autoBackupsKept are kept. Go back to one after a mistake.', trailing: Action0('Choose a day', onTap: _daily)),
            SettingLine('Export settings', note: 'Saves only your settings, to keep or move to another PC.', trailing: Action0('Export', onTap: () => _save(s.exportSettings, 'The settings could not be saved.'))),
            SettingLine('Import settings', note: 'Loads settings from an export or a backup. What it replaces is kept as a daily backup.', trailing: Action0('Import', onTap: () => _pickRestore('Choose a settings file'))),
          ],
        ),
        if (_note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_note!, style: ts(14.5, c: _bad ? Ink0.live : Ink0.good))),
        const SettingHead('Logs and connections'),
        Group0(
          children: [
            SettingLine('Detailed logging', note: 'Writes much more to the log file, player messages included. Turn it on while chasing a problem, then off again. Takes effect on the next stream.', trailing: Switch(value: s.pref(detailedLogPref) == '1', onChanged: (v) => s.setPref(detailedLogPref, v ? '1' : '0'))),
            SettingLine('Log files', note: '${vlog.folder ?? 'Not open.'}\nPasswords, stream links and provider addresses are taken out before anything is written. Stays on this ${isTv ? 'device' : 'PC'}.', trailing: canRevealFiles && vlog.folder != null ? Action0('Open folder', onTap: () => openFolder(vlog.folder!)) : null),
            SettingLine(
              'Default user agent',
              note: 'The name Lumen gives your provider for sign-ins, lists, guides and playback. Leave it empty for Lumen\'s usual names.',
              below: Row(
                children: [
                  Expanded(child: TvField(child: TextField(controller: _agent, style: ts(15), decoration: const InputDecoration(isDense: true, hintText: 'Lumen\'s usual names')))),
                  const SizedBox(width: 8),
                  Action0('Save', onTap: () {
                    final text = _agent.text.trim();
                    if (looksSecret(text)) return tell(context, 'A user agent can\'t hold a link or a login.');
                    s.setPref(netAgentPref, text);
                    tell(context, text.isEmpty ? 'Back to the usual names.' : 'Saved. It applies from the next request.');
                  }),
                ],
              ),
            ),
            SettingLine('Copy diagnostics', note: 'Copies recent logs and counts, with sign-ins and addresses taken out, for you to paste where you choose.', trailing: Action0('Copy', onTap: () async {
              await Clipboard.setData(ClipboardData(text: await s.problemReport()));
              if (context.mounted) tell(context, 'Copied.');
            })),
          ],
        ),
      ],
    );
  }
}

class SupportSection extends StatefulWidget {
  const SupportSection({super.key});
  @override
  State<SupportSection> createState() => _SupportSectionState();
}

class _SupportSectionState extends State<SupportSection> {
  String? _saved;
  late final Future<bool> _mine = context.storeOnce.ownersAccount();

  Future<void> _report() async {
    final s = context.storeOnce;
    final at = DateTime.now();
    final text = await s.problemReport();
    final account = await s.accountSession();
    if (!mounted) return;
    final done = await showDialog<ReportDone>(
      context: context,
      builder: (_) => SendReportDialog(text, version: vesperVersion, signedIn: s.syncReady && account != null, canBrowse: highlightsPlayHere, send: s.sendReport),
    );
    if (done == ReportDone.signIn) settingsJump.value = 'Account';
    if (done == ReportDone.sent) {
      vlog.reportSent(at);
      autoReportUpToNow();
    }
    if (done == ReportDone.sent && mounted) tell(context, 'Report sent. Thank you.');
    if (done != ReportDone.save) return;
    final path = await s.saveReport(text);
    if (mounted) setState(() => _saved = path);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Group0(
        children: [
          SettingLine('Check Lumen', note: 'Asks the internet, your account, your TV sources and your addons, and says which one isn\'t working.', trailing: Action0('Check', onTap: () => CheckLumenDialog.open(context))),
          SettingLine('Report a problem', note: 'A report with recent logs. You read it first, and it goes nowhere on its own.', trailing: Action0('Send report', main: true, onTap: _report)),
          // the owner's account alone: nobody else sees it, nor sends anything by itself (ADR 0022)
          FutureBuilder<bool>(
            future: _mine,
            builder: (context, mine) => mine.data != true
                ? const SizedBox.shrink()
                : SettingLine(
                    'Send reports by itself',
                    note: 'Only on your account: an error, or something that doesn\'t open or keeps stopping. Never while something plays.',
                    trailing: Switch(
                      value: context.store.pref(autoReportPref) != '0',
                      onChanged: (v) {
                        context.storeOnce.setPref(autoReportPref, v ? '1' : '0');
                        autoReportUpToNow();
                      },
                    ),
                  ),
          ),
        ],
      ),
      if (_saved != null) ...[
        const SizedBox(height: 10),
        Text('Saved to $_saved', style: ts(14.5, c: Ink0.good)),
        if (canRevealFiles) ...[const SizedBox(height: 8), Action0('Show in folder', onTap: () => revealFile(_saved!))],
      ],
    ],
  );
}
