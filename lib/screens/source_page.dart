import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/data/multi_try_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/source_data.dart';
import '../core/db.dart';
import '../ui/back_key.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_edit.dart';
import 'source_guide.dart';

/// One row of a settings panel: what it is, what it does, and its control.
class SettingLine extends StatelessWidget {
  const SettingLine(this.title, {super.key, this.note, this.trailing, this.below});
  final String title;
  final String? note;
  final Widget? trailing;

  /// For controls too wide to sit beside the text, such as a row of choices.
  final Widget? below;
  @override
  Widget build(BuildContext context) {
    final line = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ts(15)),
                    if (note != null) ...[const SizedBox(height: 2), Text(note!, style: ts(13, c: Ink0.dim).copyWith(height: 1.35))],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 16), trailing!],
            ],
          ),
          if (below != null) ...[const SizedBox(height: 10), below!],
        ],
      ),
    );
    // Inside a group the plate is already there. Alone, it brings its own.
    return OnPlate.of(context) ? line : Padding(padding: const EdgeInsets.only(bottom: 10), child: Group0(children: [line]));
  }
}

/// A yes or no question before anything that cannot be undone.
Future<bool> askFirst(BuildContext context, String title, String body, String yes) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title, style: ts(20, w: FontWeight.w600)),
      content: SizedBox(width: 420, child: Text(body, style: ts(15, c: Ink0.dim))),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
        Action0(yes, main: true, onTap: () => Navigator.of(d).pop(true)),
      ],
    ),
  );
  return ok ?? false;
}

void tell(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text, style: ts(14.5)), backgroundColor: Ink0.raised));

/// A file browser drawn by Vesper, since Flutter has no system file dialog and
/// the app takes no new dependencies. Returns the chosen path.
Future<String?> pickLocalFile(BuildContext context, {required String title, required Set<String> ends}) =>
    showDialog<String>(context: context, builder: (_) => _FilePick(title, ends));

class _FilePick extends StatefulWidget {
  const _FilePick(this.title, this.ends);
  final String title;
  final Set<String> ends;
  @override
  State<_FilePick> createState() => _FilePickState();
}

class _FilePickState extends State<_FilePick> {
  late Directory _dir = _start();
  List<FileSystemEntity>? _rows;
  String? _error;

  Directory _start() {
    // A TV only lets an app read its own storage, which is where backups land.
    if (Platform.isAndroid || isTizen) return Directory(context.storeOnce.recordingsDir);
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? Directory.current.path;
    final downloads = Directory(p.join(home, 'Downloads'));
    return downloads.existsSync() ? downloads : Directory(home);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final all = await _dir.list(followLinks: false).toList();
      bool shown(FileSystemEntity e) {
        final name = p.basename(e.path);
        if (name.startsWith('.') || name.startsWith(r'$')) return false;
        return e is Directory || (e is File && widget.ends.contains(p.extension(name).toLowerCase()));
      }

      final rows = all.where(shown).toList()
        ..sort((a, b) {
          final kind = (a is Directory ? 0 : 1).compareTo(b is Directory ? 0 : 1);
          return kind != 0 ? kind : p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase());
        });
      if (mounted) setState(() => _rows = rows);
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _rows = const [];
          _error = 'Vesper cannot open this folder.';
        });
      }
    }
  }

  void _open(Directory d) {
    _dir = d;
    _load();
  }

  List<Directory> get _drives => !Platform.isWindows ? [Directory('/')] : [for (final l in 'CDEFGH'.split('')) if (Directory('$l:\\').existsSync()) Directory('$l:\\')];

  @override
  Widget build(BuildContext context) {
    final up = _dir.parent.path != _dir.path;
    return AlertDialog(
      title: Text(widget.title, style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!Platform.isAndroid && !isTizen) Wrap(spacing: 8, children: [for (final d in _drives) Tag(d.path, onTap: () => _open(d))]),
            const SizedBox(height: 10),
            Text(_dir.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: Ink0.dim)),
            const SizedBox(height: 8),
            if (up) _FileRow(Icons.arrow_upward_rounded, 'Up one folder', () => _open(_dir.parent)),
            if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: ts(14, c: Ink0.live))),
            Expanded(
              child: _rows == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      itemCount: _rows!.length,
                      itemBuilder: (_, i) {
                        final e = _rows![i];
                        return e is Directory
                            ? _FileRow(Icons.folder_rounded, p.basename(e.path), () => _open(e))
                            : _FileRow(Icons.description_rounded, p.basename(e.path), () => Navigator.of(context).pop(e.path));
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(dense: true, leading: Icon(icon, size: 20, color: Ink0.dim), title: Text(label, overflow: TextOverflow.ellipsis, style: ts(14.5)), onTap: onTap);
}

String _many(int n, String thing) => '$n $thing${n == 1 ? '' : 's'}';

const _refreshChoices = {6: '6 hours', 12: '12 hours', 24: 'Daily', 72: '3 days', 0: 'By hand'};

/// A field that saves when you press Enter or click away.
class _SaveField extends StatefulWidget {
  const _SaveField({super.key, required this.value, required this.onSave, this.width, this.hint, this.digits = false});
  final String value;
  final ValueChanged<String> onSave;
  final double? width;
  final String? hint;
  final bool digits;
  @override
  State<_SaveField> createState() => _SaveFieldState();
}

class _SaveFieldState extends State<_SaveField> {
  late final _c = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void didUpdateWidget(_SaveField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) _c.text = widget.value;
  }

  void _save() {
    if (_c.text.trim() != widget.value) widget.onSave(_c.text.trim());
  }

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    child: TvField(
      child: TextField(
        controller: _c,
        focusNode: _focus,
        onSubmitted: (_) => _save(),
        keyboardType: widget.digits ? TextInputType.number : null,
        style: ts(15),
        decoration: InputDecoration(isDense: true, hintText: widget.hint, filled: true, fillColor: Ink0.raised, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none)),
      ),
    ),
  );
}

/// Everything about one source. Lives in the Settings detail pane.
class SourcePage extends StatefulWidget {
  const SourcePage({super.key, required this.id, required this.onBack});
  final int id;
  final VoidCallback onBack;
  @override
  State<SourcePage> createState() => _SourcePageState();
}

class _SourcePageState extends State<SourcePage> {
  bool _checking = false;
  bool _refreshing = false;
  SourceCheck? _check;

  Future<void> _runCheck() async {
    setState(() {
      _checking = true;
      _check = null;
    });
    final c = await context.storeOnce.checkSource(widget.id);
    if (mounted) {
      setState(() {
        _checking = false;
        _check = c;
      });
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final err = await context.storeOnce.refresh(widget.id);
    if (!mounted) return;
    setState(() => _refreshing = false);
    tell(context, err == null ? 'Source refreshed.' : plainErrorText(err));
  }

  Future<void> _remove(Row0 r) async {
    final s = context.storeOnce;
    final ok = await askFirst(context, 'Remove ${r['name']}?', 'Its channels, movies, series, stars and watch history leave Vesper, and its password is deleted from this PC. You can add the source again later.', 'Remove source');
    if (!ok) return;
    await s.forgetSource(widget.id);
    widget.onBack();
  }

  String _about(Row0 r) => switch (r['type']) {
    'xtream' => 'Account ${r['username']} on ${Uri.tryParse('${r['host']}')?.host ?? ''}',
    'file' => 'Playlist file on this PC',
    'portal' => 'MAC portal on ${Uri.tryParse('${r['host']}')?.host ?? ''}',
    'tuner' => 'Antenna tuner at ${Uri.tryParse('${r['host']}')?.host ?? ''}',
    _ => 'Playlist link on ${Uri.tryParse('${r['url']}')?.host ?? ''}',
  };

  Widget _status(Row0 r) {
    final s = context.store;
    final counts = s.sourceCounts(widget.id);
    final error = r['last_error'] as String?;
    final synced = r['synced_at'] as int?;
    final busy = _refreshing || s.stage != null;
    final next = nextRefreshAt(r);
    return Card0(
      pad: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: double.infinity, child: Text(_about(r), style: ts(14.5, c: Ink0.dim))),
          const SizedBox(height: 6),
          Text('${_many(counts['live'] ?? 0, 'channel')}  ·  ${_many(counts['movie'] ?? 0, 'movie')}  ·  ${counts['series'] ?? 0} series', style: ts(17, w: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(synced == null ? 'Not synced yet' : 'Last synced ${agoText(synced)}, ${dayText(synced)} at ${clock(synced)}', style: ts(14, c: Ink0.dim)),
          const SizedBox(height: 2),
          Text(next == null ? 'Refreshes by hand' : 'Next refresh ${untilText(next)}', style: ts(14, c: Ink0.dim)),
          if (error != null) ...[const SizedBox(height: 6), Text(plainErrorText(error), style: ts(14, c: Ink0.live))],
          const SizedBox(height: 6),
          Text(_check?.message ?? 'Connection not checked yet', style: ts(14, c: _check == null ? Ink0.faint : (_check!.ok ? Ink0.good : Ink0.live))),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              Action0(busy ? (s.stage ?? 'Refreshing') : 'Refresh now', icon: Icons.refresh_rounded, onTap: busy ? null : _refresh),
              Action0(_checking ? 'Checking' : 'Check connection', icon: Icons.wifi_tethering_rounded, onTap: _checking ? null : _runCheck),
              Action0('Edit sign-in', icon: Icons.key_rounded, onTap: () => showEditSignIn(context, r)),
              Action0('Name and color', icon: Icons.palette_rounded, onTap: () => showNameAndColor(context, r)),
              Action0('Choose groups', icon: Icons.checklist_rounded, onTap: () => showChooseGroups(context, widget.id)),
              Action0('Remove', icon: Icons.delete_outline_rounded, onTap: () => _remove(r)),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final r = s.sourceRow(widget.id);
    if (r == null) return const Blank('Source removed', 'This source is no longer in Vesper.');
    final expires = r['expires_at'] as int?;
    final limit = r['stream_limit'] as int?;
    final icon = sourceIcons[r['icon']];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(tvListPad.left, tvListPad.top, 8, 30),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: BackKey(onTap: widget.onBack, label: 'All sources'),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (r['color'] != null) ...[SourceDot(r['color'] as String?, size: 12), const SizedBox(width: 8)],
                    if (icon != null) ...[Icon(icon, size: 19, color: Ink0.dim), const SizedBox(width: 8)],
                    Expanded(child: _SaveField(key: ValueKey('name${widget.id}'), value: '${r['name']}', hint: 'Source name', onSave: (v) => s.renameSource(widget.id, v))),
                  ],
                ),
                const SizedBox(height: 14),
                _status(r),
                const Section('Guide'),
                GuidePanel(widget.id),
                const Section('Sync and limits'),
                SettingLine(
                  'Refresh every',
                  note: 'Vesper reloads channels, movies and the guide on this schedule.',
                  below: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final e in _refreshChoices.entries) Tag(e.value, on: r['refresh_hours'] == e.key, onTap: () => s.setRefreshHours(widget.id, e.key))],
                  ),
                ),
                SettingLine(
                  'Stream limit',
                  note: limit == null ? 'How many streams your plan allows at once. Blank means no limit is known.' : 'Multi checks with you before going past ${s.multiLimit(widget.id) ?? limit} at once.',
                  trailing: _SaveField(key: ValueKey('limit${widget.id}'), value: limit == null ? '' : '$limit', width: 90, digits: true, hint: 'None', onSave: (v) => s.setLimitByHand(widget.id, int.tryParse(v))),
                ),
                if (expires != null) SettingLine('Account expires', note: expiryText(expires)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
