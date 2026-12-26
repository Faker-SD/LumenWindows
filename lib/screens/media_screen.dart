import 'package:flutter/material.dart';

import '../core/data/profile_data.dart';
import '../core/data/title_data.dart';
import '../core/library.dart' show copiesLabel;
import '../core/db.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'add_source.dart';
import 'home_spotlight.dart' show openTitle;
import 'page_search.dart';
import 'source_page.dart' show tell;
import 'versions.dart';
import 'vod_languages.dart';

const _pageSize = 400;

/// The TV source's own movies and series in one place (the owner, 2026-12-23: one "Movies", not two): Movies or
/// Series on top, the source's categories, and keys as the phone has them: search, Grid or List, the order,
/// choosing several, the languages kept.
class MediaScreen extends StatefulWidget {
  const MediaScreen({super.key, required this.kind});
  final String kind;
  @override
  State<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends State<MediaScreen> {
  late String _kind = widget.kind;
  int? _cat;
  List<Row0> _rows = const [];
  String? _read;
  bool _atEnd = false;
  final _scroll = ScrollController();
  final _find = TextEditingController();
  String _q = '';
  /// Grid, List, or Rows: a row of posters for each of the source's categories (the owner, 2026-12-23: the phone's third).
  String _view = 'grid';
  bool get _list => _view == 'list';

  /// What each category's row shows in Rows, read once for the catalog as it is.
  final _rowsOf = <int, List<Row0>>{};
  String? _rowsRead;

  /// Choosing several (the checklist key): their ids.
  Set<String>? _picked;

  void _search(String text) => setState(() {
    _q = text;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_more);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = switch (context.storeOnce.pref('ui.media_view')) { 'list' => 'list', 'rows' => 'rows', _ => 'grid' };
  }

  // The list grows as it scrolls, so sorting by title reaches past the first page.
  void _more() {
    if (_atEnd || _q.isNotEmpty || _scroll.position.extentAfter >= 900) return;
    final s = context.storeOnce;
    final next = s.mediaPage(_kind, category: _cat, sort: s.mediaSort(_kind), limit: _pageSize, offset: _rows.length);
    setState(() {
      _rows = [..._rows, ...next];
      _atEnd = next.length < _pageSize;
    });
  }

  void _pick(int? cat) => setState(() {
    _cat = cat;
    _read = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  void _setKind(String k) => setState(() {
    _kind = k;
    _cat = null;
    _read = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  // Reads again only when the catalog, the sort or the category moved.
  void _refresh(String sort) {
    final s = context.storeOnce;
    final mark = '$_kind|$_cat|$sort|$_q|${s.shelfStamp()}';
    if (mark == _read) return;
    final keep = _read != null && _read!.startsWith('$_kind|$_cat|$sort|$_q|');
    _read = mark;
    if (_q.isNotEmpty) {
      _rows = s.mediaFind(_kind, _q, category: _cat);
      _atEnd = true;
      return;
    }
    final want = keep ? _rows.length.clamp(_pageSize, 1 << 31) : _pageSize;
    _rows = s.mediaPage(_kind, category: _cat, sort: sort, limit: want);
    _atEnd = _rows.length < want;
  }

  void _sort(String sort) {
    context.storeOnce.setPref('${_kind}_sort', sort);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _setView(String v) {
    setState(() => _view = v);
    context.storeOnce.setPref('ui.media_view', v);
  }

  /// The source's categories as pills: off until turned on (the owner, 2026-12-23: all the films first).
  // On the TV build they stay on: the remote reaches the keys above through them.
  bool get _catsOn => (context.storeOnce.pref('ui.media_cats') ?? (isTv ? '1' : '0')) == '1';

  Widget _catRows(List<Row0> cats, String sort) {
    final s = context.storeOnce;
    final mark = '$_kind|$sort|${s.shelfStamp()}';
    if (mark != _rowsRead) {
      _rowsRead = mark;
      _rowsOf.clear();
    }
    return ListView.builder(
      controller: _scroll,
      clipBehavior: tvClip,
      padding: tvListPad,
      itemCount: cats.length,
      itemBuilder: (_, i) {
        final c = cats[i];
        final id = c['id'] as int;
        final got = _rowsOf[id] ??= s.mediaPage(_kind, category: id, sort: sort, limit: 30);
        if (got.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('${c['name']}', style: ts(17, w: FontWeight.w600)),
              const SizedBox(width: 10),
              Text('${c['n']}', style: ts(13, c: Ink0.faint)),
              const Spacer(),
              TextButton(onPressed: () => setState(() {
                _view = 'grid';
                _cat = id;
                _read = null;
              }), child: const Text('See all')),
            ]),
            const SizedBox(height: 6),
            SizedBox(
              height: 250 * rowScale,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                itemCount: got.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, k) => SizedBox(width: 150 * rowScale, child: _tile(got[k])),
              ),
            ),
          ]),
        );
      },
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _find.dispose();
    super.dispose();
  }

  /// A round key with its name under the mouse.
  Widget _key(IconData icon, String tip, VoidCallback go, {bool on = false}) => Padding(
    padding: const EdgeInsets.only(left: 8),
    child: Tooltip(
      message: tip,
      child: Card0(
        radius: 22,
        pad: const EdgeInsets.all(10),
        color: on ? context.accent.withValues(alpha: 0.22) : Ink0.panel,
        onTap: go,
        child: Icon(icon, size: 20, color: on ? context.accent : Ink0.text),
      ),
    ),
  );

  Future<void> _menu<T>(BuildContext from, List<(T, IconData, String, String)> items, T now, void Function(T) set) async {
    final box = from.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 6));
    final got = await showMenu<T>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx - 220, at.dy, at.dx + box.size.width, 0),
      color: const Color(0xF0222228),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        for (final (v, icon, name, note) in items)
          PopupMenuItem<T>(
            value: v,
            child: SizedBox(
              width: 260,
              child: Row(children: [
                Icon(icon, size: 20, color: v == now ? context.accent : Ink0.dim),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: ts(15, w: FontWeight.w600)),
                    if (note.isNotEmpty) Text(note, style: ts(12.5, c: Ink0.dim)),
                  ]),
                ),
                if (v == now) Icon(Icons.check_rounded, size: 18, color: context.accent),
              ]),
            ),
          ),
      ],
    );
    if (got != null) set(got);
  }

  void _savePicked() {
    final s = context.storeOnce;
    final l = _picked ?? const <String>{};
    for (final id in l) {
      if (s.item(id)?['starred'] == null) s.toggleStar(id);
    }
    tell(context, '${l.length} saved: they are in Saved.');
    setState(() => _picked = null);
  }

  Widget _row(Row0 r) {
    final id = r['id'] as String;
    final on = _picked?.contains(id) ?? false;
    final year = r['year'];
    return Card0(
      radius: 12,
      color: on ? context.accent.withValues(alpha: 0.16) : Colors.transparent,
      pad: const EdgeInsets.all(8),
      onTap: _picked != null ? () => setState(() => on ? _picked!.remove(id) : _picked!.add(id)) : () => openTitle(context, id),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(width: 54, height: 80, child: Art('${r['logo'] ?? ''}', cache: 160, fit: BoxFit.cover, fallback: Container(color: Ink0.panel))),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600)),
            const SizedBox(height: 3),
            Text([if (year != null) '$year', if ((r['rating'] as num?) != null && (r['rating'] as num) > 0) '★ ${(r['rating'] as num).toStringAsFixed(1)}', ?copiesLabel(r)].join('  ·  '),
                style: ts(13, c: Ink0.dim)),
          ]),
        ),
        if (_picked != null) Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: on ? context.accent : Ink0.dim),
      ]),
    );
  }

  Widget _tile(Row0 r) {
    if (_picked == null) return Poster(r);
    final id = r['id'] as String;
    final on = _picked!.contains(id);
    return GestureDetector(
      onTap: () => setState(() => on ? _picked!.remove(id) : _picked!.add(id)),
      child: Stack(children: [
        IgnorePointer(child: Poster(r)),
        Positioned(
          right: 8,
          top: 8,
          child: Container(
            decoration: BoxDecoration(color: on ? context.accent : Colors.black54, borderRadius: BorderRadius.circular(7)),
            child: Icon(on ? Icons.check_rounded : Icons.check_box_outline_blank_rounded, size: 22, color: on ? Colors.black : Colors.white70),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final sort = s.mediaSort(_kind);
    _refresh(sort);
    final items = _rows;
    final counts = s.shelfCounts(_kind);
    final cats = counts?.groups ?? const <Row0>[];
    final picking = _picked != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (picking) ...[
                Text('${_picked!.length} selected', style: titleStyle),
                const SizedBox(width: 16),
                Action0('Save them', main: true, icon: Icons.bookmark_add_rounded, onTap: _picked!.isEmpty ? null : _savePicked),
                const SizedBox(width: 8),
                Action0('All on screen', onTap: () => setState(() => _picked = {..._picked!, for (final r in items) r['id'] as String})),
                const Spacer(),
                _key(Icons.close_rounded, 'Stop choosing', () => setState(() => _picked = null), on: true),
              ] else ...[
                // a small window: the two keys beside it say it already
                if (MediaQuery.sizeOf(context).width >= 720) ...[Text('Movies', style: titleStyle), const SizedBox(width: 14)],
                // Movies or Series, in the one place
                Tag('Movies', on: _kind == 'movie', onTap: () => _setKind('movie')),
                const SizedBox(width: 6),
                Tag('Series', on: _kind == 'series', onTap: () => _setKind('series')),
                const SizedBox(width: 12),
                if (_q.isNotEmpty)
                  Text('${items.length}${items.length == mediaFindMost ? '+' : ''}', style: ts(15, c: Ink0.faint))
                else if (counts != null)
                  Text('${counts.of(_cat)}', style: ts(15, c: Ink0.faint)),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: PageSearch(hint: _kind == 'series' ? 'Find a series' : 'Find a movie', controller: _find, onSearch: _search),
                    ),
                  ),
                ),
                Builder(
                  builder: (b) => _key(
                    switch (_view) { 'list' => Icons.view_list_rounded, 'rows' => Icons.view_agenda_rounded, _ => Icons.grid_view_rounded },
                    'How to show them',
                    () => _menu<String>(b, const [
                      ('grid', Icons.grid_view_rounded, 'Grid', 'All titles as posters'),
                      ('list', Icons.view_list_rounded, 'List', 'All titles one under another'),
                      ('rows', Icons.view_agenda_rounded, 'Rows', 'A row for each of your source\'s categories'),
                    ], _view, _setView),
                  ),
                ),
                Builder(
                  builder: (b) => _key(Icons.sort_rounded, 'Order: ${mediaSorts[sort] ?? sort}', () => _menu<String>(b, [
                    for (final e in mediaSorts.entries) (e.key, Icons.sort_rounded, e.value, ''),
                  ], sort, _sort)),
                ),
                _key(Icons.category_rounded, _catsOn ? 'Hide your source\'s categories' : 'Show your source\'s categories', () {
                  final on = !_catsOn;
                  s.setPref('ui.media_cats', on ? '1' : '0');
                  if (!on) _pick(null);
                }, on: _catsOn),
                _key(Icons.checklist_rounded, 'Choose several', () => setState(() => _picked = {})),
                _key(Icons.translate_rounded, 'Languages: ${vodLangsLabel(s.vodLangs)}', () => showVodLanguages(context), on: s.vodLangs.isNotEmpty),
              ],
            ],
          ),
          if (_catsOn && _view != 'rows') ...[
          const SizedBox(height: 12),
          SizedBox(
            // Tall enough that a lit pill and its rim are not cut off.
            height: 42 + tvListPad.vertical,
            child: Strip0.list(
              builder: (c) => ListView.separated(
                controller: c,
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                padding: tvListPad,
                itemCount: cats.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => i == 0 ? Tag('All', on: _cat == null, onTap: () => _pick(null)) : Tag('${cats[i - 1]['name']}', note: '${cats[i - 1]['n']}', on: _cat == cats[i - 1]['id'], onTap: () => _pick(cats[i - 1]['id'] as int)),
              ),
            ),
          ),
          ],
          const SizedBox(height: 14),
          Expanded(
            child: items.isEmpty && _q.isNotEmpty
                ? Blank(_kind == 'movie' ? 'No movies match "$_q"' : 'No series match "$_q"', _cat == null ? 'Try other words, or look everywhere.' : 'Try All, or look everywhere.', action: SearchEverything(_q))
                : items.isEmpty
                ? Blank(
                    _kind == 'movie' ? 'No movies here' : 'No series here',
                    s.stage != null ? 'Still loading from your source.' : 'Your sources do not include any. Many live-only accounts don\'t.',
                    action: s.hasSource || s.kidsMode ? null : Action0('Add a source', onTap: () => showAddSource(context)),
                  )
                : TvStart(
                    child: _view == 'rows' && _q.isEmpty
                        ? _catRows(cats, sort)
                        : _list
                        ? ListView.builder(controller: _scroll, clipBehavior: tvClip, padding: tvListPad, itemCount: items.length, itemExtent: 98, itemBuilder: (_, i) => _row(items[i]))
                        : GridView.builder(
                            controller: _scroll,
                            clipBehavior: tvClip,
                            padding: tvListPad,
                            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190 * rowScale, childAspectRatio: 0.6, mainAxisSpacing: 12, crossAxisSpacing: 12),
                            itemCount: items.length,
                            itemBuilder: (_, i) => _tile(items[i]),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
