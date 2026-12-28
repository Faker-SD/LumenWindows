import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/data/alert_data.dart';
import '../core/data/capture_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/sports_data.dart';
import '../core/data/watch_data.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'game_addon_events.dart' show addonFullPref;
import 'highlights_settings.dart';
import 'photos_settings.dart';
import 'settings_look.dart' show SettingHead;
import 'settings_playback.dart' show languageChoices;
import 'source_page.dart' show SettingLine, askFirst, tell;
import 'sports.dart' show gameWhen;

/// Folders on this PC, drawn by Vesper as files are, because Flutter has no
/// system folder dialog and the app takes no new dependencies.
Future<String?> pickFolder(BuildContext context, String start) => showDialog<String>(context: context, builder: (_) => _FolderPick(start));

class _FolderPick extends StatefulWidget {
  const _FolderPick(this.start);
  final String start;
  @override
  State<_FolderPick> createState() => _FolderPickState();
}

class _FolderPickState extends State<_FolderPick> {
  late String _at = Directory(widget.start).existsSync() ? widget.start : (Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? Directory.current.path);
  List<String>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _rows = null);
    List<String> rows;
    try {
      rows = [
        await for (final e in Directory(_at).list(followLinks: false))
          if (e is Directory && !p.basename(e.path).startsWith('.') && !p.basename(e.path).startsWith(r'$')) e.path,
      ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    } on FileSystemException {
      rows = const [];
    }
    if (mounted) setState(() => _rows = rows);
  }

  void _go(String path) {
    _at = path;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final up = p.dirname(_at);
    final rows = _rows;
    return AlertDialog(
      title: Text('Choose a folder', style: ts(21, w: FontWeight.w600)),
      content: SizedBox(
        width: 480,
        height: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_at, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim)),
            const SizedBox(height: 10),
            Expanded(
              child: rows == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      children: [
                        if (up != _at) ListTile(dense: true, leading: const Icon(Icons.arrow_upward_rounded, size: 18), title: Text('Up a level', style: ts(14.5)), onTap: () => _go(up)),
                        for (final r in rows) ListTile(dense: true, leading: const Icon(Icons.folder_outlined, size: 18), title: Text(p.basename(r), style: ts(14.5)), onTap: () => _go(r)),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        Action0('Use this folder', main: true, onTap: () => Navigator.of(context).pop(_at)),
      ],
    );
  }
}

class RecordingSection extends StatelessWidget {
  const RecordingSection({super.key});

  String _minutes(int s) => s == 0 ? 'None' : '${s ~/ 60} min';

  Future<void> _choose(BuildContext context) async {
    final s = context.storeOnce;
    final picked = await pickFolder(context, s.recordingsDir);
    if (picked == null) return;
    final ok = await s.setRecordingsDir(picked);
    if (context.mounted) tell(context, ok ? 'New recordings go to that folder. Older ones stay where they are.' : 'Lumen can\'t save to that folder. Choose another.');
  }

  Widget _pad(Store s, String title, String note, String pref, int now) => SettingLine(
    title,
    note: note,
    trailing: Stepper0(label: _minutes(now), onDown: now <= 0 ? null : () => s.setPref(pref, '${now - padStepS}'), onUp: now >= padMostS ? null : () => s.setPref(pref, '${now + padStepS}')),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final pads = s.capturePads;
    final moved = s.pref(recordingDirPref) != null;
    return Group0(
      children: [
        SettingLine(
          'Recordings folder',
          note: s.recordingsDir,
          below: !hasWindow
              ? null
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Action0('Choose folder', onTap: () => _choose(context)),
                    if (canRevealFiles) Action0('Open folder', onTap: () => openFolder(s.recordingsDir)),
                    if (moved) Action0('Use the first folder', onTap: () => s.setRecordingsDir(null)),
                  ],
                ),
        ),
        _pad(s, 'Start early', 'Scheduled recordings begin this long before the listed time.', startEarlyPref, pads.early),
        _pad(s, 'End late', 'Scheduled recordings run this long past the listed end.', endLatePref, pads.late),
      ],
    );
  }
}

/// Typed text for one setting, in its own small sheet.
Future<String?> askText(BuildContext context, String title, String note, String label, String start) {
  final c = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title, style: ts(21, w: FontWeight.w600)),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(note, style: ts(14.5, c: Ink0.dim)),
            const SizedBox(height: 12),
            TvField(open: true, child: TextField(controller: c, autofocus: !isTv, style: ts(15), onSubmitted: (v) => Navigator.of(d).pop(v), decoration: InputDecoration(labelText: label))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel')),
        Action0('Save', main: true, onTap: () => Navigator.of(d).pop(c.text)),
      ],
    ),
  );
}

class _AddTeam extends StatefulWidget {
  const _AddTeam();
  @override
  State<_AddTeam> createState() => _AddTeamState();
}

class _AddTeamState extends State<_AddTeam> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final mine = s.followed;
    final hits = s.findTeams(_text, limit: 12);
    return AlertDialog(
      title: Text('Add a team', style: ts(21, w: FontWeight.w600)),
      content: SizedBox(
        width: 440,
        height: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TvField(open: true, child: TextField(autofocus: !isTv, style: ts(15), onChanged: (v) => setState(() => _text = v), decoration: const InputDecoration(hintText: 'A team, city or nickname', prefixIcon: Icon(Icons.search_rounded, size: 18)))),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: [
                  for (final t in hits)
                    SettingLine(t.name, note: t.league, trailing: Action0(mine.contains(t.key) ? 'Following' : 'Follow', onTap: () => s.toggleFollow(t.key))),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [Action0('Done', main: true, onTap: () => Navigator.of(context).pop())],
    );
  }
}

class SportsSection extends StatelessWidget {
  const SportsSection({super.key, this.onOpenSection});
  final ValueChanged<String>? onOpenSection;

  Future<void> _area(BuildContext context) async {
    final s = context.storeOnce;
    final v = await askText(context, 'Home area', 'A station with this city or state in its name comes first when a game airs on it. Leave it empty for none.', 'A city or state', s.pref(homeAreaPref) ?? '');
    if (v != null) s.setPref(homeAreaPref, v.trim());
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final following = s.followedTeams();
    final reminders = s.upcomingReminders();
    final area = s.pref(homeAreaPref) ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Group0(
          children: [
            SettingLine('Hide scores', note: 'Keeps results off Sports, game pages, search and alerts, so nothing is spoiled.', trailing: Switch(value: s.hideScores, onChanged: s.setHideScores)),
            SettingLine(
              'Delay scores to match my stream',
              note: 'A stream runs behind the real game. This holds scores back by the same amount on Sports, Home, game pages, search and alerts.',
              below: Strip0(wheel: false, child: Picker0<int>(items: scoreDelays, value: scoreDelays.containsKey(s.scoreDelayS) ? s.scoreDelayS : 0, onPick: (v) => s.setPref(scoreDelayPref, '$v'))),
            ),
            SettingLine(
              'Update live scores every',
              note: 'Only leagues with a game on are asked. Faster updates may be turned away by the score feed.',
              below: Wrap(spacing: 6, runSpacing: 6, children: [for (final e in liveEvery.entries) Tag(e.value, on: e.key == s.liveEveryS, onTap: () => s.setPref(liveEveryPref, '${e.key}'))]),
            ),
            SettingLine('Preview games automatically', note: 'Two seconds after you open a game that is on, or starts within 15 minutes, its best feed plays muted on the game page.', trailing: Switch(value: s.autoPreview, onChanged: (v) => s.setPref(autoPreviewPref, v ? '1' : '0'))),
            SettingLine('Addons open full screen', note: 'Off: a game\'s addon plays in its preview, and opens full screen when you click it again. On: straight to full screen.', trailing: Switch(value: s.pref(addonFullPref) == '1', onChanged: (v) => s.setPref(addonFullPref, v ? '1' : '0'))),
            SettingLine('Open a game\'s addon at once', note: 'Click a game being played and its first addon opens full screen. Back shows the game\'s page.', trailing: Switch(value: s.gameAddonAuto, onChanged: (v) => s.setPref(gameAddonAutoPref, v ? '1' : '0'))),
            SettingLine('Back goes straight to Sports', note: 'After a game opened that way, Back skips the game\'s page.', trailing: Switch(value: s.gameBackSports, onChanged: (v) => s.setPref(gameBackSportsPref, v ? '1' : '0'))),
            SettingLine(
              'Scores and schedules',
              note: 'Fetches public game data for the Sports screen and team search. Turn it off and Lumen sends no score requests.',
              trailing: Switch(value: s.sportsEnabled, onChanged: (on) => s.setPref(sportsEnabledPref, on ? '1' : '0')),
              below: Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => onOpenSection?.call('Privacy'), child: Text('What leaves this ${isTv ? 'device' : 'PC'}', style: ts(14, c: context.accent)))),
            ),
            SettingLine('Game alerts', note: 'A small note when a team you follow scores, starts or finishes. Off at first, because the score feed is usually ahead of your stream: set Delay scores above so alerts wait for it. With scores hidden, you only hear that a game started or finished.', trailing: Switch(value: s.alertsOn, onChanged: s.setAlertsOn)),
            SettingLine('Preferred feed language', note: 'Feeds in this language list first and become Best feed. Other languages stay in the list. Automatic uses your device language.', trailing: Choose0<String>(items: languageChoices(stream: false), value: s.pref(feedLanguagePref) ?? 'auto', onPick: (v) => s.setPref(feedLanguagePref, v))),
            SettingLine('Home area', note: 'Stations in your area come first when a game airs on one.', trailing: Action0(area.isEmpty ? 'Not set' : area, onTap: () => _area(context))),
          ],
        ),
        if (reminders.isNotEmpty) ...[
          const SettingHead('Upcoming reminders'),
          for (final r in reminders)
            SettingLine(
              '${r['title']}',
              note: [?r['channel'] as String?, gameWhen(reminderStart(r))].join(', '),
              trailing: TextButton(onPressed: () => s.cancelReminder(r['id'] as int), child: Text('Cancel', style: ts(14, w: FontWeight.w500, c: context.accent))),
            ),
        ],
        const SettingHead('Followed teams'),
        if (following.isEmpty) Text('Teams you follow sit at the top of Sports and rank first in search.', style: ts(15, c: Ink0.dim)),
        for (final t in following)
          SettingLine(t.name, trailing: TextButton(onPressed: () => s.toggleFollow(t.key), child: Text('Unfollow', style: ts(14, w: FontWeight.w500, c: context.accent)))),
        const SizedBox(height: 10),
        Action0('Add a team', icon: Icons.add_rounded, onTap: () => showDialog<void>(context: context, builder: (_) => const _AddTeam())),
        // in Sports, not pages of their own (the owner, 2026-12-22)
        const SettingHead('Highlights'),
        const HighlightsSection(),
        const SettingHead('Player photos'),
        const PhotosSection(),
      ],
    );
  }
}

class HistorySection extends StatelessWidget {
  const HistorySection({super.key});

  Widget _line(BuildContext context, String title, String what, int n, HistoryPart part) {
    final s = context.store;
    return SettingLine(
      title,
      note: n == 0 ? 'Nothing recorded.' : '$n ${n == 1 ? 'entry' : 'entries'}',
      trailing: Action0('Clear', onTap: n == 0 ? null : () async {
        if (await askFirst(context, 'Clear $what?', 'This cannot be undone. Your sources and stars stay.', 'Clear')) s.clearHistory(part);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = context.store.historyCounts();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('History stays on this ${isTv ? 'device' : 'PC'}. Channel history also helps Lumen rank feeds for your teams.', style: ts(14.5, c: Ink0.dim)),
        const SizedBox(height: 14),
        Group0(
          children: [
            _line(context, 'Channels', 'channel history', n[HistoryPart.channels]!, HistoryPart.channels),
            _line(context, 'Movies', 'movie history and resume points', n[HistoryPart.movies]!, HistoryPart.movies),
            _line(context, 'Episodes', 'episode history and resume points', n[HistoryPart.episodes]!, HistoryPart.episodes),
            _line(context, 'Everything', 'all watch history', n[HistoryPart.all]!, HistoryPart.all),
          ],
        ),
      ],
    );
  }
}
