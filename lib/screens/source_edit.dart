import 'package:flutter/material.dart';

import '../core/data/settings_data.dart';
import '../core/data/source_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

Future<void> showEditSignIn(BuildContext context, Row0 source) => showDialog(context: context, builder: (_) => _EditSignIn(source));

Future<void> showNameAndColor(BuildContext context, Row0 source) => showDialog(context: context, builder: (_) => _NameAndColor(source));

Future<void> showChooseGroups(BuildContext context, int sourceId) => showDialog(context: context, builder: (_) => _ChooseGroups(sourceId));

/// Changes where a source signs in, in place. Its channels and stars stay. A
/// password or MAC address is never shown: blank keeps the one saved.
class _EditSignIn extends StatefulWidget {
  const _EditSignIn(this.source);
  final Row0 source;
  @override
  State<_EditSignIn> createState() => _EditSignInState();
}

class _EditSignInState extends State<_EditSignIn> {
  late final _was = context.storeOnce.currentSignIn(widget.source);
  late final _address = TextEditingController(text: _was.host ?? _was.url);
  late final _user = TextEditingController(text: _was.username);
  final _secret = TextEditingController();
  bool _busy = false;
  String? _error;

  String get _type => widget.source['type'] as String;
  int get _id => widget.source['id'] as int;

  @override
  void dispose() {
    _address.dispose();
    _user.dispose();
    _secret.dispose();
    super.dispose();
  }

  SourceGuess _built() {
    switch (_type) {
      case 'xtream':
        // The password check comes after the saved one is filled in.
        return loginGuess(_address.text, _user.text, _secret.text.isEmpty ? '-' : _secret.text);
      case 'portal':
        return _secret.text.isEmpty ? portalGuess(_address.text, '00:00:00:00:00:00') : portalGuess(_address.text, _secret.text);
      case 'tuner':
        return tunerGuess(_address.text);
      case 'file':
        return fileGuess(_address.text);
      default:
        final g = guessSource(_address.text);
        if (g.kind == GuessKind.account) return const SourceGuess(GuessKind.unknown, problem: 'That link has a login in it, which would be stored as typed. Add it as a new source instead.');
        if (g.kind == GuessKind.playlist || g.kind == GuessKind.server) return SourceGuess(GuessKind.playlist, url: g.url ?? g.host);
        return g.problem == null ? const SourceGuess(GuessKind.unknown, problem: 'That does not look like a playlist link.') : g;
    }
  }

  Future<void> _save() async {
    final s = context.storeOnce;
    var g = _built();
    if (g.kind == GuessKind.unknown) return setState(() => _error = g.problem);
    if (_secret.text.isEmpty) g = SourceGuess(g.kind, host: g.host, username: g.username, url: g.url);
    setState(() {
      _busy = true;
      _error = null;
    });
    void stop(String why) => setState(() {
      _busy = false;
      _error = why;
    });
    g = await s.withSavedSecret(_id, g);
    if (!mounted) return;
    if ((g.kind == GuessKind.account || g.kind == GuessKind.portal) && (g.password ?? '').isEmpty) return stop(g.kind == GuessKind.portal ? 'Enter your MAC address.' : 'Enter your password.');
    if (await s.sameSourceNow(g, except: _id) != null) {
      if (mounted) stop('Another source already uses this sign-in.');
      return;
    }
    final check = await checkGuess(g);
    if (!mounted) return;
    if (!check.ok) return stop(check.message);
    // It goes on refreshing after this closes, and the source page shows how it went.
    s.changeSignIn(_id, g, check);
    Navigator.of(context).pop();
  }

  Widget _field(String label, TextEditingController c, {bool secret = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TvField(
      child: TextField(controller: c, obscureText: secret, enableSuggestions: !secret, autocorrect: false, onSubmitted: (_) => _busy ? null : _save(), style: ts(15), decoration: InputDecoration(labelText: label, fillColor: Ink0.raised)),
    ),
  );

  List<Widget> _fields() => switch (_type) {
    'xtream' => [_field('Server', _address), _field('Username', _user), _field('Password. Leave blank to keep it', _secret, secret: true)],
    'portal' => [_field('Portal address', _address), _field('MAC address. Leave blank to keep it', _secret, secret: true)],
    'tuner' => [_field('Tuner address', _address)],
    'file' => [_field('Playlist file', _address)],
    _ => [_field('Playlist link', _address)],
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Edit sign-in', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('Vesper checks the new details first. Your channels and stars stay.', style: ts(14.5, c: Ink0.dim))),
            ..._fields(),
            if (_error != null) Text(_error!, style: ts(14, c: Ink0.live)),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      Action0(_busy ? 'Checking' : 'Check and save', main: true, onTap: _busy ? () {} : _save),
    ],
  );
}

class _NameAndColor extends StatefulWidget {
  const _NameAndColor(this.source);
  final Row0 source;
  @override
  State<_NameAndColor> createState() => _NameAndColorState();
}

class _NameAndColorState extends State<_NameAndColor> {
  late final _name = TextEditingController(text: '${widget.source['name']}');
  late String? _color = widget.source['color'] as String?;
  late String? _icon = widget.source['icon'] as String?;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    context.storeOnce.setSourceLook(widget.source['id'] as int, name: _name.text, color: _color, icon: _icon);
    Navigator.of(context).pop();
  }

  Widget _swatch(String? name) => Card0(
    onTap: () => setState(() => _color = name),
    radius: 9,
    color: _color == name ? Ink0.hover : Ink0.raised,
    pad: const EdgeInsets.all(8),
    child: name == null ? const SizedBox.square(dimension: 18, child: Icon(Icons.block_rounded, size: 16, color: Ink0.dim)) : SourceDot(name, size: 18),
  );

  Widget _iconKey(String? name) => Card0(
    onTap: () => setState(() => _icon = name),
    radius: 9,
    color: _icon == name ? Ink0.hover : Ink0.raised,
    pad: const EdgeInsets.all(8),
    child: Icon(name == null ? Icons.block_rounded : sourceIcons[name], size: 18, color: _icon == name ? Ink0.text : Ink0.dim),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Name and color', style: ts(20, w: FontWeight.w600)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('The color marks this source in lists, on its channels and in search.', style: ts(14.5, c: Ink0.dim)),
          const SizedBox(height: 14),
          TvField(child: TextField(controller: _name, autocorrect: false, style: ts(15), decoration: const InputDecoration(labelText: 'Name', fillColor: Ink0.raised))),
          const SizedBox(height: 14),
          Text('Color', style: ts(13.5, c: Ink0.dim)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [_swatch(null), for (final name in sourceMarks.keys) _swatch(name)]),
          const SizedBox(height: 14),
          Text('Icon', style: ts(13.5, c: Ink0.dim)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [_iconKey(null), for (final name in sourceIcons.keys) _iconKey(name)]),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      Action0('Save', main: true, onTap: _save),
    ],
  );
}

const _groupKinds = {'live': 'Channels', 'movie': 'Movies', 'series': 'Series'};

/// Which of a source's groups show. Hidden ones leave Live, Guide, Movies, Series
/// and Search, and come back here at any time.
class _ChooseGroups extends StatefulWidget {
  const _ChooseGroups(this.sourceId);
  final int sourceId;
  @override
  State<_ChooseGroups> createState() => _ChooseGroupsState();
}

class _ChooseGroupsState extends State<_ChooseGroups> {
  String _kind = 'live';
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final id = widget.sourceId;
    final t = s.groupTotals(id, _kind);
    final word = _groupKinds[_kind]!.toLowerCase();
    final needle = _filter.toLowerCase();
    final groups = s.sourceGroups(id, _kind).where((g) => needle.isEmpty || '${g['name']}'.toLowerCase().contains(needle)).toList();
    return AlertDialog(
      title: Text('Choose groups', style: ts(20, w: FontWeight.w600)),
      content: SizedBox(
        width: 560,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Showing ${manyText(t['shown']!)} of ${manyText(t['channels']!)} $word in ${manyText(t['shown_groups']!)} of ${manyText(t['groups']!)} groups.', style: ts(14.5, c: Ink0.dim)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final e in _groupKinds.entries) Tag(e.value, on: _kind == e.key, onTap: () => setState(() => _kind = e.key)),
                TextButton(onPressed: () => s.setAllGroupsHidden(id, _kind, false), child: Text('Show all', style: ts(13.5, w: FontWeight.w500, c: context.accent))),
                TextButton(onPressed: () => s.setAllGroupsHidden(id, _kind, true), child: Text('Hide all', style: ts(13.5, w: FontWeight.w500, c: context.accent))),
              ],
            ),
            const SizedBox(height: 8),
            TvField(
              child: TextField(
                onChanged: (v) => setState(() => _filter = v),
                style: ts(15),
                decoration: InputDecoration(isDense: true, hintText: 'Find a group', prefixIcon: const Icon(Icons.search_rounded, size: 19), filled: true, fillColor: Ink0.raised, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: groups.isEmpty
                  ? Text(needle.isEmpty ? 'This source has no groups here.' : 'No group matches.', style: ts(14.5, c: Ink0.dim))
                  : ListView.builder(
                      padding: tvListPad,
                      itemExtent: 46,
                      itemCount: groups.length,
                      itemBuilder: (_, i) {
                        final g = groups[i];
                        final on = g['hidden'] == 0;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Card0(
                            onTap: () => s.setGroupHidden(g['id'] as int, on),
                            radius: 10,
                            color: on ? Ink0.raised : Ink0.panel,
                            pad: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              children: [
                                Icon(on ? Icons.check_circle_rounded : Icons.circle_outlined, size: 18, color: on ? Ink0.text : Ink0.faint),
                                const SizedBox(width: 10),
                                Expanded(child: Text('${g['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: on ? Ink0.text : Ink0.dim))),
                                Text('${g['n']}', style: ts(13, c: Ink0.faint)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
    );
  }
}
