part of 'watch_settings.dart';

// Movies & Shows settings: Playback, and the Home rows it arranges. Split from
// watch_settings.dart.

// Movies & Shows settings, in three tabs (the owner's ask, 2026-11-10, to
// find things more easily): Playing, Sources, and Subtitles & ratings, each
// in short sections.

class _Section extends StatelessWidget {
  const _Section(this.text, {this.first = false});
  final String text;
  final bool first;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(0, first ? 4 : 30, 0, 8),
    child: Text(text.toUpperCase(), style: wt(13, w: FontWeight.w800, c: W0.text3).copyWith(letterSpacing: 1.2)),
  );
}

Widget _page(String title, String about, List<Widget> rows) => ListView(
  padding: const EdgeInsets.only(bottom: 48),
  children: [
    Text(title, style: wt(28, w: FontWeight.w800, spacing: -0.6)),
    const SizedBox(height: 6),
    Text(about, style: wt(14.5, c: W0.text2)),
    const SizedBox(height: 18),
    ...rows,
  ],
);

class _Playing extends StatelessWidget {
  const _Playing();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final auto = watchAutoplayChoices.containsKey(s.watchPref(watchAutoplayPref)) ? s.watchPref(watchAutoplayPref)! : 'first';
    final p = StreamPrefs.read(s.watchPref);
    return _page('Playing', 'What happens when you press Play, and what is kept.', [
        _Section('Starting', first: true),
        _Row(
          'Autoplay',
          about: 'What Play does: start the best ready stream, or let you pick',
          child: _Choices<String>(items: watchAutoplayChoices, value: auto, onPick: (v) => s.setWatchPref(watchAutoplayPref, v)),
        ),
        _Row(
          'Clicking a film',
          about: 'Open its page, or play it straight away the way Autoplay says',
          child: _Choices<String>(items: watchClickChoices, value: s.watchPref(watchClickPref) == 'play' ? 'play' : 'page', onPick: (v) => s.setWatchPref(watchClickPref, v)),
        ),
        _Section('Picking a stream'),
        _Row(
          'Best quality up to',
          about: 'Autoplay never picks sharper than this',
          child: _Choices<int>(items: const {2160: '4K', 1080: '1080p', 720: '720p'}, value: p.maxQuality, onPick: (v) => s.setWatchPref(StreamPrefs.maxKey, '$v')),
        ),
        _Row(
          'Prefer audio language',
          about: 'Read from what each stream says about itself',
          child: _Choices<String>(items: {'': 'Any', for (final n in watchLanguages.keys) n: n}, value: p.language ?? '', onPick: (v) => s.setWatchPref(StreamPrefs.languageKey, v)),
        ),
        _Row(
          'Prefer smaller files',
          about: 'Of the same quality, the smaller file first. Starts sooner on a slow connection',
          child: _Switch(label: 'Prefer smaller files', on: p.smaller, onChanged: (v) => s.setWatchPref(StreamPrefs.smallerKey, v ? '1' : '0')),
        ),
        _Section('Continue watching'),
        _Row(
          'Continue watching after',
          about: 'How far into a film or episode it goes on Continue watching',
          child: _Choices<int>(items: watchKeepFromChoices, value: int.tryParse(s.watchPref(watchKeepFromPref) ?? '') ?? watchKeepFrom.inSeconds, onPick: (v) => s.setWatchPref(watchKeepFromPref, '$v')),
        ),
    ]);
  }
}

class _Sources extends StatelessWidget {
  const _Sources();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final p = StreamPrefs.read(s.watchPref);
    final t = StreamTrim.read(s.watchPref);
    return _page('Sources', "Vesper's own filters, the same for every addon. To change an addon itself, use Configure in Addons.", [
        _Section('How many', first: true),
        _Row(
          'Most of each quality, per addon',
          about: 'Say 3 keeps three 4K, three 1080p and three 720p from each addon',
          child: _Choices<int>(items: const {0: 'All', 1: '1', 2: '2', 3: '3', 5: '5', 10: '10'}, value: t.perQuality, onPick: (v) => s.setWatchPref(StreamTrim.perKey, '$v')),
        ),
        _Row(
          'Most of each language, per addon',
          about: 'Say 3 keeps three in each language from each addon, when one language fills the list',
          child: _Choices<int>(items: const {0: 'All', 1: '1', 2: '2', 3: '3', 5: '5', 10: '10'}, value: t.perLanguage, onPick: (v) => s.setWatchPref(StreamTrim.langKey, '$v')),
        ),
        _Section('Size'),
        _Row(
          'Smallest file',
          about: 'Leaves out files under this size',
          child: _Choices<double>(items: {0: 'No limit', 0.5: '0.5 GB', 1: '1 GB', 2: '2 GB'}, value: t.minGb, onPick: (v) => s.setWatchPref(StreamTrim.minKey, '$v')),
        ),
        _Row(
          'Biggest file',
          about: 'Leaves out files over this size',
          child: _Choices<double>(items: {0: 'No limit', 5: '5 GB', 10: '10 GB', 20: '20 GB', 40: '40 GB'}, value: t.maxGb, onPick: (v) => s.setWatchPref(StreamTrim.maxKey, '$v')),
        ),
        _Section('Leave out'),
        _Row(
          'Skip CAM and screener copies',
          about: 'Copies filmed in a cinema, or sent out early to reviewers',
          child: _Switch(label: 'Skip CAM and screener copies', on: p.skipCam, onChanged: (v) => s.setWatchPref(StreamPrefs.camKey, v ? '1' : '0')),
        ),
        _Row(
          'Only ready streams',
          about: 'Cached on your debrid service, or direct links: no waiting for a download first',
          child: _Switch(label: 'Only ready streams', on: t.cachedOnly, onChanged: (v) => s.setWatchPref(StreamTrim.cachedKey, v ? '1' : '0')),
        ),
        _Row(
          'Leave out HEVC (x265)',
          about: 'For screens or computers that stutter on it',
          child: _Switch(label: 'Leave out HEVC', on: t.noHevc, onChanged: (v) => s.setWatchPref(StreamTrim.hevcKey, v ? '1' : '0')),
        ),
        _Row(
          'Leave out Dolby Vision',
          about: 'Its colors look wrong on screens without it',
          child: _Switch(label: 'Leave out Dolby Vision', on: t.noDv, onChanged: (v) => s.setWatchPref(StreamTrim.dvKey, v ? '1' : '0')),
        ),
    ]);
  }
}

class _SubsRatings extends StatelessWidget {
  const _SubsRatings();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return _page('Subtitles & ratings', 'Which subtitles the player lists, and the ratings on each title.', [
        _Section('Subtitles', first: true),
        _Row(
          'Subtitle languages',
          about: 'Which languages Subtitles lists, and which come first',
          child: FilledButton.tonal(onPressed: () => arrangeSubLangs(context, s), child: const Text('Arrange')),
        ),
        _Section('Ratings'),
        _Row(
          'Ratings from more sites',
          about: 'IMDb, TMDB, Rotten Tomatoes, Metacritic, Letterboxd and Trakt on each title. Needs a free key from mdblist.com',
          child: const MdbListKeyRow(),
        ),
    ]);
  }
}

/// Home rows: every row the addons give, in order, each shown or hidden.
/// Drag to reorder on a PC; a TV moves them with the up and down keys.
class _HomeRows extends StatelessWidget {
  const _HomeRows();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final rows = s.homeRowChoices();
    if (rows.isEmpty) return const SizedBox.shrink();
    Widget item(int i, HomeRowChoice r) => Container(
      key: ValueKey(r.key),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: W0.surface, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          if (isTv) ...[
            WRound(Icons.arrow_upward_rounded, tip: 'Move ${r.title} up', size: 36, onTap: i == 0 ? null : () => s.moveHomeRow(r.key, -1, skipHidden: false)),
            const SizedBox(width: 6),
            WRound(Icons.arrow_downward_rounded, tip: 'Move ${r.title} down', size: 36, onTap: i == rows.length - 1 ? null : () => s.moveHomeRow(r.key, 1, skipHidden: false)),
          ] else
            ReorderableDragStartListener(
              key: ValueKey('drag ${r.key}'),
              index: i,
              child: const MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Icon(Icons.drag_indicator_rounded, color: W0.text3),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(14.5, w: FontWeight.w600, c: r.hidden ? W0.text3 : W0.text),
                ),
                Text(
                  r.addon,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(12, c: W0.text3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _Switch(label: 'Show ${r.title} from ${r.addon}', on: !r.hidden, onChanged: (v) => s.setHomeRowHidden(r.key, !v)),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 10),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Home rows', style: wt(15, w: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(
            isTv ? 'Move rows with the arrows, and switch off the ones you never watch' : 'Drag rows into the order you like, and switch off the ones you never watch',
            style: wt(12.5, c: W0.text3),
          ),
          const SizedBox(height: 12),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) {
              final keys = [for (final r in rows) r.key];
              keys.insert(to, keys.removeAt(from));
              s.reorderHomeRows(keys);
            },
            children: [for (final (i, r) in rows.indexed) item(i, r)],
          ),
          if (rows.any((r) => r.hidden)) ...[const SizedBox(height: 6), WPill('Show hidden rows', icon: Icons.visibility_rounded, onTap: s.showHiddenHomeRows)],
        ],
      ),
    );
  }
}
