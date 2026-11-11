import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/addons/watch_collections.dart';
import '../../core/data/addon_data.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';
import 'watch_edit_profile.dart' show watchCard, watchField, watchSubHead;

/// Settings → Look → Collections: every collection on Home, made, edited,
/// ordered and removed here, and copied to or pasted from the clipboard.
class WatchCollectionsPage extends StatefulWidget {
  const WatchCollectionsPage({super.key, required this.onBack});
  final VoidCallback onBack;
  @override
  State<WatchCollectionsPage> createState() => _WatchCollectionsPageState();
}

const _red = Color(0xFFFF6B6B);

String _plural(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

class _WatchCollectionsPageState extends State<WatchCollectionsPage> {
  WatchCollection? _draft; // the collection being edited
  bool _isNew = false;
  int? _folder; // the folder of the draft being edited
  String? _note;

  List<WatchCollection> get _list => context.storeOnce.watchCollections;
  void _save(List<WatchCollection> l) {
    context.storeOnce.setWatchCollections(l);
    setState(() {});
  }

  void _say(String t) => setState(() => _note = t);

  void _move(int i, int by) {
    final l = [..._list];
    final j = i + by;
    if (j < 0 || j >= l.length) return;
    l.insert(j, l.removeAt(i));
    _save(l);
  }

  Future<bool> _sure(String title, String about, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: W0.raised,
          title: Text(title, style: wt(20, w: FontWeight.w700)),
          content: Text(about, style: wt(14.5, c: W0.text2)),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(
        text: jsonEncode({
          'v': 1,
          'list': [for (final c in _list) c.toJson()],
        }),
      ),
    );
    _say('Copied ${_plural(_list.length, 'collection')}. Paste them into another profile or the Vesper Setup page.');
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    List<WatchCollection> got;
    try {
      final j = jsonDecode(t);
      got = [for (final x in watchCollectionList(j) ?? const []) ?WatchCollection.fromJson(x)];
    } on Object {
      got = [];
    }
    if (got.isEmpty) return _say('The clipboard holds no collections. Copy them first, here or on the Vesper Setup page.');
    if (!mounted || !await _sure('Paste ${_plural(got.length, 'collection')}?', 'Collections with the same ID are replaced; the others are added at the end.', 'Paste')) return;
    final l = [..._list];
    for (final c in got) {
      final at = l.indexWhere((x) => x.id == c.id);
      at < 0 ? l.add(c) : l[at] = c;
    }
    _save(l);
    _say('Pasted ${_plural(got.length, 'collection')}.');
  }

  Future<void> _reset() async {
    if (!await _sure('Start over?', 'Your collections go, and Discover, Platform Streaming and Genres come back.', 'Start over')) return;
    _save(defaultCollections);
    _say('Back to the collections Vesper starts with.');
  }

  void _new() => setState(() {
    final n = _list.length + 1;
    _draft = WatchCollection(id: 'collection-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}', title: 'Collection $n');
    _isNew = true;
    _folder = null;
  });

  void _keep() {
    final d = _draft!;
    if (d.title.trim().isEmpty) return _say('Give the collection a title.');
    final l = [..._list];
    final at = l.indexWhere((x) => x.id == d.id);
    at < 0 ? l.add(d) : l[at] = d;
    _draft = null;
    _save(l);
    _say('Saved ${d.title}.');
  }

  @override
  Widget build(BuildContext context) {
    context.store; // rebuild when the profile's settings change
    if (_draft != null && _folder != null) {
      return _FolderEditor(
        key: ValueKey('folder ${_draft!.id} $_folder'),
        folder: _draft!.folders[_folder!],
        update: (fn) => setState(() => _draft = _draft!.copyWith(folders: [..._draft!.folders]..[_folder!] = fn(_draft!.folders[_folder!]))),
        onBack: () => setState(() => _folder = null),
      );
    }
    if (_draft != null) return _collectionEditor(_draft!);
    final l = _list;
    final folders = l.fold<int>(0, (n, c) => n + c.folders.length);
    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        Row(
          children: [
            Expanded(child: watchSubHead('Collections', widget.onBack)),
            _Icon(Icons.copy_rounded, 'Copy all', _copy),
            _Icon(Icons.content_paste_rounded, 'Paste', _paste),
            _Icon(Icons.restart_alt_rounded, 'Start over', _reset),
          ],
        ),
        watchCard(
          children: [Text('${_plural(l.length, 'collection')}, ${_plural(folders, 'folder')}', style: wt(15, c: W0.text2))],
        ),
        _Big('New collection', Icons.add_rounded, _new),
        const SizedBox(height: 22),
        Text(
          'YOUR COLLECTIONS',
          style: wt(12.5, w: FontWeight.w700, c: W0.text3, spacing: 1.6),
        ),
        const SizedBox(height: 10),
        if (l.isEmpty) Text('None yet. Make one, or start over to get Vesper\'s.', style: wt(14, c: W0.text3)),
        for (final (i, c) in l.indexed)
          _ListCard(
            key: ValueKey('collection ${c.id}'),
            title: c.title.isEmpty ? 'Untitled' : c.title,
            about: '${_plural(c.folders.length, 'folder')}${c.hidden ? '  ·  Hidden on Home' : ''}',
            dim: c.hidden,
            actions: [
              _Icon(Icons.arrow_upward_rounded, 'Move up', i == 0 ? null : () => _move(i, -1)),
              _Icon(Icons.arrow_downward_rounded, 'Move down', i == l.length - 1 ? null : () => _move(i, 1)),
              _Icon(c.hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded, c.hidden ? 'Show on Home' : 'Hide on Home', () => _save([...l]..[i] = c.copyWith(hidden: !c.hidden))),
              _Icon(
                Icons.edit_rounded,
                'Edit',
                () => setState(() {
                  _draft = c;
                  _isNew = false;
                }),
                color: W0.accent,
              ),
              _Icon(Icons.delete_rounded, 'Delete', () async {
                if (await _sure('Delete ${c.title}?', 'Its folders leave Home. The lists they came from stay.', 'Delete')) _save([...l]..removeAt(i));
              }, color: _red),
            ],
          ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_note!, style: wt(13.5, c: W0.text2)),
          ),
      ],
    );
  }

  Widget _collectionEditor(WatchCollection d) {
    void set(WatchCollection Function(WatchCollection now) fn) => setState(() => _draft = fn(_draft!));
    void moveFolder(int i, int by) {
      final f = [..._draft!.folders];
      final j = i + by;
      if (j < 0 || j >= f.length) return;
      f.insert(j, f.removeAt(i));
      set((d) => d.copyWith(folders: f));
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        Row(
          children: [
            Expanded(child: watchSubHead(_isNew ? 'New collection' : 'Edit collection', () => setState(() => _draft = null))),
            WPill('Save', icon: Icons.check_rounded, on: true, onTap: _keep),
          ],
        ),
        watchCard(
          title: 'Basics',
          children: [
            _Field(
              key: ValueKey('title ${d.id}'),
              label: 'Title',
              value: d.title,
              hint: 'Shown above the row on Home',
              onChanged: (v) => set((d) => d.copyWith(title: v)),
            ),
            _Field(
              key: ValueKey('backdrop ${d.id}'),
              label: 'Backdrop link',
              value: d.backdrop ?? '',
              hint: 'https://…/backdrop.jpg  (optional)',
              onChanged: (v) => set((d) => v.trim().isEmpty ? d.copyWith(clearBackdrop: true) : d.copyWith(backdrop: v.trim())),
            ),
            _SwitchRow('Show on Home', 'Off keeps it here without a row on Home', !d.hidden, (v) => set((d) => d.copyWith(hidden: !v))),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'FOLDERS  ·  ${d.folders.length}',
                style: wt(12.5, w: FontWeight.w700, c: W0.text3, spacing: 1.6),
              ),
            ),
            WPill(
              'Add folder',
              icon: Icons.create_new_folder_rounded,
              onTap: () => setState(() {
                final d = _draft!;
                final n = d.folders.length + 1;
                _draft = d.copyWith(
                  folders: [
                    ...d.folders,
                    CollectionFolder(id: 'folder-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}', title: 'Folder $n'),
                  ],
                );
                _folder = d.folders.length;
              }),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (d.folders.isEmpty) Text('No folders yet. Each folder is a card on Home that opens its titles.', style: wt(14, c: W0.text3)),
        for (final (i, f) in d.folders.indexed)
          _ListCard(
            key: ValueKey('folder ${f.id}'),
            title: '${f.emoji == null ? '' : '${f.emoji} '}${f.title.isEmpty ? 'Untitled' : f.title}',
            about: '${_plural(f.sources.length, 'list')}  ·  ${_shapes[f.shape]}',
            swatch: _color(f.color),
            onTap: () => setState(() => _folder = i),
            actions: [
              _Icon(Icons.arrow_upward_rounded, 'Move up', i == 0 ? null : () => moveFolder(i, -1)),
              _Icon(Icons.arrow_downward_rounded, 'Move down', i == d.folders.length - 1 ? null : () => moveFolder(i, 1)),
              _Icon(Icons.edit_rounded, 'Edit', () => setState(() => _folder = i), color: W0.accent),
              _Icon(Icons.delete_rounded, 'Remove', () => set((d) => d.copyWith(folders: [...d.folders]..removeAt(i))), color: _red),
            ],
          ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_note!, style: wt(13.5, c: W0.text2)),
          ),
      ],
    );
  }
}

const _shapes = {FolderShape.landscape: 'Landscape', FolderShape.poster: 'Poster', FolderShape.square: 'Square'};
const _arts = {FolderArt.backdrop: 'Its first title\'s wide picture', FolderArt.posters: 'Its first titles\' posters'};

Color? _color(String? hex) {
  final h = (hex ?? '').replaceFirst('#', '');
  final n = h.length == 6 ? int.tryParse('FF$h', radix: 16) : null;
  return n == null ? null : Color(n);
}

/// One folder: its name, card and where its titles come from.
class _FolderEditor extends StatelessWidget {
  const _FolderEditor({super.key, required this.folder, required this.update, required this.onBack});
  final CollectionFolder folder;
  final void Function(CollectionFolder Function(CollectionFolder now)) update;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final f = folder;
    final s = context.store;
    void set(String k, Object? v) => update((f) => f.edit({k: v}));
    final addons = s.watchAddons(enabledOnly: true);
    String nameOf(CollectionSource x) {
      for (final a in addons.where((a) => a.manifest.id == x.addon)) {
        for (final c in a.manifest.catalogs.where((c) => c.id == x.catalog && c.type == x.type)) {
          return '${a.manifest.name}  ·  ${c.name}';
        }
        return '${a.manifest.name}  ·  ${x.catalog == 'vc.discover' ? 'TMDB discover' : x.catalog}';
      }
      return '${x.addon}  ·  ${x.catalog}';
    }

    List<String> genresOf(CollectionSource x) => [
      for (final a in addons.where((a) => a.manifest.id == x.addon))
        for (final c in a.manifest.catalogs.where((c) => c.id == x.catalog && c.type == x.type))
          for (final e in c.extra.where((e) => e.name == 'genre')) ...e.options,
    ];
    bool here(CollectionSource x) => addons.any((a) => a.manifest.id == x.addon && (x.catalog == 'vc.discover' || a.manifest.catalogs.any((c) => c.id == x.catalog && c.type == x.type)));
    void setSources(List<CollectionSource> Function(List<CollectionSource> now) fn) => update(
      (f) => f.edit({
        'sources': [for (final x in fn(f.sources)) x.toJson()],
      }),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        watchSubHead('Edit folder', onBack),
        watchCard(
          title: 'Folder',
          children: [
            _Field(label: 'Title', value: f.title, hint: 'The name on the card', onChanged: (v) => set('title', v)),
            const SizedBox(height: 4),
            Text('Card shape', style: wt(14, w: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final e in _shapes.entries) WPill(e.value, on: f.shape == e.key, onTap: () => set('shape', e.key.name))],
            ),
          ],
        ),
        watchCard(
          title: 'Lists',
          about: 'Where this folder\'s titles come from. Several lists are shown together.',
          children: [
            for (final (i, x) in f.sources.indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                decoration: BoxDecoration(
                  color: W0.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: W0.line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(nameOf(x), style: wt(14.5, w: FontWeight.w600)),
                          const SizedBox(height: 3),
                          Text(
                            '${x.type == 'series'
                                ? 'Shows'
                                : x.type == 'movie'
                                ? 'Movies'
                                : x.type}${x.genre == null ? '' : '  ·  ${x.genre}'}${here(x) ? '' : '  ·  Not on this profile'}',
                            style: wt(12.5, c: here(x) ? W0.text3 : _red),
                          ),
                        ],
                      ),
                    ),
                    if (genresOf(x).isNotEmpty)
                      PopupMenuButton<String>(
                        tooltip: 'Genre',
                        color: W0.raised,
                        onSelected: (g) => setSources((l) => [...l]..[i] = CollectionSource(addon: x.addon, type: x.type, catalog: x.catalog, genre: g.isEmpty ? null : g)),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: '',
                            child: Text('Any genre', style: wt(14)),
                          ),
                          for (final g in genresOf(x))
                            PopupMenuItem(
                              value: g,
                              child: Text(g, style: wt(14)),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            x.genre ?? 'Any genre',
                            style: wt(13.5, c: W0.accent, w: FontWeight.w600),
                          ),
                        ),
                      ),
                    _Icon(Icons.close_rounded, 'Remove', () => setSources((l) => [...l]..removeAt(i))),
                  ],
                ),
              ),
            WPill(
              'Add a list',
              icon: Icons.playlist_add_rounded,
              onTap: () async {
                final got = await _pickList(context);
                if (got != null) setSources((l) => [...l, got]);
              },
            ),
          ],
        ),
        watchCard(
          title: 'Artwork',
          about: 'All optional. With none, the card uses the color, or pictures from its titles.',
          children: [
            _Field(label: 'Cover picture link', value: f.cover ?? '', hint: 'https://…/cover.jpg', onChanged: (v) => set('cover', v)),
            _Field(label: 'Title logo link', value: f.logo ?? '', hint: 'https://…/logo.png  (shown instead of the name)', onChanged: (v) => set('logo', v)),
            _Field(label: 'Background link', value: f.background ?? '', hint: 'https://…/background.jpg  (top of the folder\'s page)', onChanged: (v) => set('background', v)),
            _Field(label: 'Focus GIF link', value: f.gif ?? '', hint: 'https://…/focus.gif  (plays while the card is focused)', onChanged: (v) => set('gif', v)),
            Row(
              children: [
                Expanded(
                  child: _Field(label: 'Card color', value: f.color ?? '', hint: '#141414', onChanged: (v) => set('color', v)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Field(label: 'Emoji', value: f.emoji ?? '', hint: 'Before the name', onChanged: (v) => set('emoji', v)),
                ),
              ],
            ),
            Text('With no picture', style: wt(14, w: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final e in _arts.entries) WPill(e.value, on: f.art == e.key, onTap: () => set('art', e.key.name))],
            ),
            const SizedBox(height: 8),
            _SwitchRow('Hide the folder\'s name', 'When the picture already shows it', f.hideName, (v) => set('hideName', v)),
          ],
        ),
      ],
    );
  }

  /// Every list the profile's add-ons offer, to add one.
  Future<CollectionSource?> _pickList(BuildContext context) {
    final addons = context.storeOnce.watchAddons(enabledOnly: true);
    return showDialog<CollectionSource>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: W0.raised,
        title: Text('Add a list', style: wt(20, w: FontWeight.w700)),
        content: SizedBox(
          width: 520,
          height: 520,
          child: addons.isEmpty
              ? Text('No add-ons with lists on this profile yet.', style: wt(14.5, c: W0.text2))
              : ListView(
                  children: [
                    for (final a in addons)
                      if (a.manifest.catalogs.any((c) => !c.needsExtra || c.extra.every((e) => !e.isRequired || e.name == 'genre'))) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                          child: Text(
                            a.manifest.name.toUpperCase(),
                            style: wt(12, w: FontWeight.w700, c: W0.text3, spacing: 1.4),
                          ),
                        ),
                        for (final c in a.manifest.catalogs)
                          if (c.extra.every((e) => !e.isRequired || e.name == 'genre'))
                            ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              title: Text(c.name, style: wt(14.5)),
                              subtitle: Text(
                                c.type == 'series'
                                    ? 'Shows'
                                    : c.type == 'movie'
                                    ? 'Movies'
                                    : c.type,
                                style: wt(12.5, c: W0.text3),
                              ),
                              onTap: () => Navigator.of(d).pop(CollectionSource(addon: a.manifest.id, type: c.type, catalog: c.id)),
                            ),
                      ],
                  ],
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel'))],
      ),
    );
  }
}

// ── Small parts ────────────────────────────────────────────────────

class _Icon extends StatelessWidget {
  const _Icon(this.icon, this.tip, this.onTap, {this.color});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tip,
    onPressed: onTap,
    icon: Icon(icon, size: 21, color: onTap == null ? W0.text3.withValues(alpha: 0.35) : (color ?? W0.text2)),
  );
}

class _Big extends StatelessWidget {
  const _Big(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => WFocus(
    onTap: onTap,
    radius: 16,
    grow: 1.01,
    builder: (_, lit) => Container(
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: lit ? W0.accent.withValues(alpha: 0.9) : W0.accent, borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: W0.onAccent),
          const SizedBox(width: 8),
          Text(
            label,
            style: wt(16, w: FontWeight.w700, c: W0.onAccent),
          ),
        ],
      ),
    ),
  );
}

class _ListCard extends StatelessWidget {
  const _ListCard({super.key, required this.title, required this.about, required this.actions, this.dim = false, this.swatch, this.onTap});
  final String title;
  final String about;
  final List<Widget> actions;
  final bool dim;
  final Color? swatch;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(20, 12, 10, 12),
    decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(18)),
    child: Opacity(
      opacity: dim ? 0.55 : 1,
      child: Row(
        children: [
          if (swatch != null) ...[
            Container(
              width: 14,
              height: 36,
              decoration: BoxDecoration(
                color: swatch,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: W0.line),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: GestureDetector(
              onTap: onTap,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: wt(16, w: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(about, style: wt(13.5, c: W0.text3)),
                ],
              ),
            ),
          ),
          ...actions,
        ],
      ),
    ),
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.name, this.about, this.on, this.onChanged);
  final String name;
  final String about;
  final bool on;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: wt(15, w: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(about, style: wt(13, c: W0.text3)),
            ],
          ),
        ),
        Switch(value: on, onChanged: onChanged, key: ValueKey('switch $name')),
      ],
    ),
  );
}

/// A labelled text field that keeps its own text while it is typed in.
class _Field extends StatefulWidget {
  const _Field({super.key, required this.label, required this.value, required this.onChanged, this.hint = ''});
  final String label;
  final String value;
  final String hint;
  final ValueChanged<String> onChanged;
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  late final _c = TextEditingController(text: widget.value);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: wt(14, w: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(key: ValueKey('field ${widget.label}'), controller: _c, style: wt(15), decoration: watchField(widget.hint), onChanged: widget.onChanged),
      ],
    ),
  );
}
