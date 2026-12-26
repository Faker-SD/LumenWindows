import 'dart:async';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/brain/feed_cleanup.dart';
import '../core/brain/finder.dart';
import '../core/brain/scores.dart';
import '../core/data/channel_data.dart';
import '../core/data/sports_layout_data.dart' show orderedLike;
import '../core/data/sports_data.dart';
import '../core/data/title_data.dart';
import '../core/db.dart';
import '../core/sources/normalize.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart' show TvField, isTv;

/// What the user chose about a game's feeds: channels pinned to its
/// competition, the order they were moved into, and the ones removed. Quick
/// to read, so it is read here and the slow search can run on another isolate.
class FeedChoices {
  FeedChoices.of(Store s, Row0 g)
    : league = '${g['league'] ?? ''}',
      pins = s.pinnedChannels('${g['league'] ?? ''}'),
      order = s.feedOrder('${g['league'] ?? ''}'),
      droppedIds = {...removedFeeds(s), ...removedIn(s, '${g['league'] ?? ''}')},
      droppedKeys = {...removedKeys(s), if (builtInCleanup(s)) ...builtInRemoved};
  final String league;
  final List<String> pins;
  final List<String> order;
  final Set<String> droppedIds;
  final Set<String> droppedKeys;
}

/// Every feed of game [g], in the order the game's page lists them: what the
/// brain found, channels naming both teams, pins, and without removed ones.
/// It searches every channel, which takes long enough to drop frames on a
/// large account, so a page asks [gameFeedsAway] instead.
List<Feed> gameFeeds(Store s, Row0 g) => gameFeedsOn(s.db, g, FeedChoices.of(s, g), s.scout);

/// [gameFeeds] on any connection.
List<Feed> gameFeedsOn(Database db, Row0 g, FeedChoices mine, [Scout? scout]) =>
    // the order moved on another device leads until this PC moves this competition's feeds itself: then
    // this PC's own order holds (the owner, 2026-12-03: a channel moved up went back down by itself)
    gameFirst(_ordered(mine, withoutRemoved(db, mine, withPins(db, g, mine, withTeamSearch(db, g, (scout ?? Scout(db)).feeds(g, gameKeys(g)))))));

List<Feed> _ordered(FeedChoices mine, List<Feed> list) {
  if (mine.order.isEmpty) return picksFirst(list);
  for (final f in list) {
    f.pick = null;
  }
  return list;
}

/// Widget tests read feeds in place: their clock cannot wait on another isolate.
@visibleForTesting
bool feedsInPlace = false;

/// [gameFeeds] off the UI isolate.
Future<List<Feed>> gameFeedsAway(Store s, Row0 g) async {
  if (feedsInPlace) return gameFeeds(s, g);
  return _feedsAway(s.dbPath, {...g}, FeedChoices.of(s, g));
}

Future<List<Feed>> _feedsAway(String path, Row0 g, FeedChoices mine) => Isolate.run(() {
  final db = openReader(path);
  try {
    return gameFeedsOn(db, g, mine);
  } finally {
    db.close();
  }
});

// Finding feeds searches every channel, so it is not repeated on each rebuild.
const _feedsKeepS = 60;

/// A game page's feeds as last read. Asking never waits: a list older than a
/// minute starts a new search on another isolate, the old one stays on screen
/// meanwhile, and [onChanged] is called when the new one is in.
class FeedKeeper {
  FeedKeeper(this.onChanged);
  final VoidCallback onChanged;

  /// Null until the first search comes back.
  List<Feed>? list;
  int _at = 0;

  // Each search is numbered, so the answer to one made moot is dropped.
  int _search = 0;
  bool _busy = false;
  bool _gone = false;

  List<Feed> load(Store s, Row0 g) {
    final now = nowS();
    final due = list == null || now - _at >= _feedsKeepS;
    if (due && feedsInPlace) {
      list = gameFeeds(s, g);
      _at = now;
    } else if (due && !_busy) {
      _busy = true;
      final n = ++_search;
      void done(List<Feed> feeds) {
        if (_gone || n != _search) return;
        list = feeds;
        _at = nowS();
        _busy = false;
        onChanged();
      }

      // A search that fails leaves the feeds as they were, tried again in a minute.
      gameFeedsAway(s, g).then(done, onError: (Object _) => done(list ?? const []));
    }
    return list ?? const [];
  }

  /// Read again at the next build. [now] shows meanwhile, for a change the
  /// page makes at once, such as a feed taken out.
  void stale([List<Feed>? now]) {
    if (now != null) list = now;
    _at = 0;
    _busy = false;
    _search++;
  }

  /// Another game: nothing of this one's shows while its feeds are found.
  void reset() {
    list = null;
    stale();
  }

  List<Feed>? without(String id) => list?.where((f) => f.id != id).toList();

  /// The feeds in the order of [ids].
  List<Feed>? inOrder(List<String> ids) {
    final byId = {for (final f in list ?? const <Feed>[]) f.id: f};
    return list == null ? null : [for (final id in ids) ?byId[id]];
  }

  void dispose() => _gone = true;
}

/// A game's feeds with the channels pinned to its competition added at the
/// end, then in any order the user moved them into for that competition. A
/// pinned channel the brain also found stays where it was, marked as pinned.
List<Feed> withPins(Database db, Row0 g, FeedChoices mine, List<Feed> found) {
  final league = mine.league;
  final pins = mine.pins;
  final extra = pins.where((id) => !found.any((f) => f.id == id)).toList();
  final rows = extra.isEmpty ? const <String, Row0>{} : {for (final r in channelRowsOn(db, extra)) '${r['id']}': r};
  final out = [
    for (final f in found) pins.contains(f.id) ? (f..why = 'Pinned to $league') : f,
    for (final id in extra)
      if (rows[id] case final r?) Feed(id, '${r['title'] ?? ''}', r['logo'] as String?, r['quality'] as String?, Score.likely, 'Pinned to $league'),
  ];
  // the ones pinned and not yet moved: first, above the order moved (the owner, 2026-12-03: pinned from Live TV,
  // they came far down); once moved, the move holds
  final saved = [for (final id in pins) if (!mine.order.contains(id)) id, ...mine.order];
  if (mine.order.isEmpty) return out;
  final byId = {for (final f in out) f.id: f};
  return [for (final id in orderedLike([for (final f in out) f.id], saved)) ?byId[id]];
}

// How many channels each team's name is searched for, before keeping only
// those that name the other team too. When the brain found only a few,
// channels naming either team are added as well, as before.
const _fewFeeds = 6;
const _perTeam = 8;
const _perWord = 60;

// Words in a team's name that do not tell one team from another.
const _commonWords = {'real', 'club', 'city', 'united', 'sporting', 'athletic', 'deportivo', 'olympique', 'borussia', 'internacional', 'saint', 'santa', 'union', 'calcio', 'football', 'soccer', 'the'};

String _fold(String s) => norm(s);

/// The words of a team's name that say which team it is, longest first.
List<String> teamWords(String team) =>
    [for (final w in _fold(team).split(' ')) if (w.length >= 4 && !_commonWords.contains(w)) w]..sort((a, b) => b.length.compareTo(a.length));

/// A game's feeds, with every channel whose name holds both teams added
/// after what the brain found, as the search under the best feed would find
/// them: a provider often names a game's channel without the competition or
/// the time, so the brain passes it by. With few feeds, channels naming
/// either team are added too, as worth a try.
List<Feed> withTeamSearch(Database db, Row0 g, List<Feed> found) {
  if (g['state'] == 'post' || (g['kind'] != null && g['kind'] != 'team')) return found;
  final out = [...found];
  final have = {for (final f in found) f.id};
  final home = teamWords('${g['home'] ?? ''}');
  final away = teamWords('${g['away'] ?? ''}');
  bool names(String title, List<String> words) {
    final t = ' ${_fold(title)} ';
    return words.any((w) => t.contains(' $w '));
  }

  List<Row0> search(String text, int limit) => channelRowsOn(db, searchChannelIdsOn(db, text, limit: limit));

  // Both teams: search by the clearest word of one, keep those naming the other.
  if (home.isNotEmpty && away.isNotEmpty) {
    for (final (by, other) in [(home.first, away), (away.first, home)]) {
      for (final r in search(by, _perWord)) {
        final id = '${r['id']}';
        final title = '${r['title'] ?? ''}';
        if (!names(title, other) || !have.add(id)) continue;
        out.add(Feed(id, title, r['logo'] as String?, r['quality'] as String?, Score.likely, 'Its name has both teams')..own = !otherDay(title, g['start_at'] as int? ?? nowS()));
      }
    }
  }
  if (found.length >= _fewFeeds) return out;
  for (final side in ['home', 'away']) {
    final name = '${g[side] ?? ''}'.trim();
    if (name.length < 3) continue;
    for (final r in search(name, _perTeam)) {
      final id = '${r['id']}';
      if (!have.add(id)) continue;
      out.add(Feed(id, '${r['title'] ?? ''}', r['logo'] as String?, r['quality'] as String?, 0, 'Its name has $name'));
    }
  }
  return out;
}

/// Channels the user removed from game feeds with a right click. They stay
/// out of every game's feeds, though Find another channel still finds them.
/// Each is kept by id, and by [feedKey] so the cleanup can go to other
/// computers through [builtInRemoved].
List<String> removedFeeds(Store s) => _lines(s, 'sports.feed_removed');
List<String> removedKeys(Store s) => _lines(s, 'sports.feed_removed_keys');

/// Channels removed from one competition's feeds only (the owner, 2026-12-03: "Remove" took them off every game).
List<String> removedIn(Store s, String league) => _lines(s, 'sports.feed_removed_in.$league');

void setFeedRemovedIn(Store s, String league, String id, bool on) {
  final ids = removedIn(s, league)..remove(id);
  if (on) ids.add(id);
  s.setPref('sports.feed_removed_in.$league', ids.join('\n'));
}

List<String> _lines(Store s, String pref) => [for (final x in (s.pref(pref) ?? '').split('\n')) if (x.isNotEmpty) x];

/// A channel by what any copy of the same list calls it: its name, and the
/// provider's number for it when there is one.
String feedKey(Row0 r) => '${norm('${r['name'] ?? r['title'] ?? ''}')}#${r['remote_id'] ?? ''}';

Map<String, String> _keysOf(Database db, Iterable<String> ids) {
  final list = ids.toList();
  if (list.isEmpty) return const {};
  final rows = q(db, 'SELECT id, name, title, remote_id FROM item WHERE id IN (${List.filled(list.length, '?').join(',')})', list);
  return {for (final r in rows) '${r['id']}': feedKey(r)};
}

void setFeedRemoved(Store s, String id, bool on) {
  final ids = removedFeeds(s)..remove(id);
  final keys = removedKeys(s);
  final key = _keysOf(s.db, [id])[id];
  if (key != null) keys.remove(key);
  if (on) {
    ids.add(id);
    if (key != null) keys.add(key);
  }
  s.setPref('sports.feed_removed', ids.join('\n'));
  s.setPref('sports.feed_removed_keys', keys.join('\n'));
}

/// Whether the cleanup that comes with Vesper is in use. Bring back turns it off.
bool builtInCleanup(Store s) => s.pref('sports.feed_builtin_off') != '1';

/// [found] without the channels removed here or by the cleanup that comes with Vesper.
List<Feed> withoutRemoved(Database db, FeedChoices mine, List<Feed> found) {
  final ids = mine.droppedIds;
  final keys = mine.droppedKeys;
  if (ids.isEmpty && keys.isEmpty) return found;
  final keyed = keys.isEmpty ? const <String, String>{} : _keysOf(db, found.map((f) => f.id));
  // one pinned to this competition comes even when taken off before (the owner pinned one back, 2026-12-03)
  final pinned = mine.pins.toSet();
  return found.where((f) => pinned.contains(f.id) || !ids.contains(f.id) && !keys.contains(keyed[f.id])).toList();
}

/// Under a game's feeds, once channels were removed: bring them all back, or
/// copy the cleanup to send on, so it can come with Vesper for everyone.
class RemovedFeedsBar extends StatelessWidget {
  const RemovedFeedsBar({super.key, required this.onChanged, this.league = ''});
  final VoidCallback onChanged;

  /// The competition on screen: the channels removed from it alone come back too.
  final String league;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final count = removedFeeds(s).length + removedIn(s, league).length;
    if (count == 0 && !(builtInCleanup(s) && builtInRemoved.isNotEmpty)) return const SizedBox.shrink();
    return Wrap(
      spacing: 4,
      children: [
        TextButton(
          onPressed: () {
            for (final id in removedFeeds(s)) {
              setFeedRemoved(s, id, false);
            }
            s.setPref('sports.feed_removed_in.$league', '');
            s.setPref('sports.feed_removed_keys', '');
            s.setPref('sports.feed_builtin_off', '1');
            onChanged();
          },
          child: Text(count == 0 ? 'Bring back removed channels' : 'Bring back $count removed channels', style: ts(13.5, c: Ink0.faint)),
        ),
        // A TV has nowhere to paste the copy, so it does not offer one.
        if (count > 0 && !isTv)
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: {...removedKeys(s), ..._keysOf(s.db, removedFeeds(s)).values}.join('\n')));
              if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Copied $count removed channels')));
            },
            child: Text('Copy cleanup', style: ts(13.5, c: Ink0.faint)),
          ),
      ],
    );
  }
}

/// Under the best feed: search every channel, as Live's filter does (by name,
/// or by what the guide shows now), to watch or preview another one. [row] draws each result like the other feeds, and
/// [onFound] hands the results to the page so a preview can play one.
class FeedSearch extends StatefulWidget {
  const FeedSearch({super.key, required this.row, required this.onFound});
  final Widget Function(Feed f) row;
  final ValueChanged<List<Feed>> onFound;
  @override
  State<FeedSearch> createState() => _FeedSearchState();
}

// As many as Live would list, within reason; eight show at once and the rest
// scroll inside the box, so the score and the preview stay in sight.
const _most = 300;
const _shown = 8;
const _rowH = 71.0;

class _FeedSearchState extends State<FeedSearch> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _wait;
  List<Feed> _found = const [];

  // Each keystroke waits a moment, so a fast typist runs one search.
  void _changed(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 180), () => _search(text));
  }

  void _search(String text) {
    if (!mounted) return;
    final t = text.trim();
    final rows = t.length < 2 ? const <Row0>[] : context.storeOnce.channelPage(ChannelView(filter: t), limit: _most);
    final found = [for (final r in rows) Feed('${r['id']}', '${r['title'] ?? ''}', r['logo'] as String?, r['quality'] as String?, 0, 'From your search')];
    setState(() => _found = found);
    widget.onFound(found);
  }

  void _clear() {
    _text.clear();
    _search('');
  }

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 14),
      // A remote passes over the box until OK, and Up, Down or Back leave it.
      TvField(
        child: TextField(
          controller: _text,
          onChanged: _changed,
          style: ts(15),
          decoration: InputDecoration(
            hintText: 'Find another channel',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _text.text.isEmpty || isTv ? null : IconButton(tooltip: 'Clear', onPressed: _clear, icon: const Icon(Icons.close_rounded, size: 18)),
            isDense: true,
          ),
        ),
      ),
      // Inside the box a remote cannot reach the clear key, so a TV has its own.
      if (isTv && _text.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: Tag('Clear search', icon: Icons.close_rounded, onTap: _clear))),
      if (_found.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(_found.length >= _most ? 'The first $_most channels that match' : '${_found.length} ${_found.length == 1 ? 'channel matches' : 'channels match'}', style: ts(13, c: Ink0.faint)),
        const SizedBox(height: 8),
        // Its own scroll: the wheel moves the results, not the page.
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _shown * _rowH),
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: _found.length > _shown,
            child: ListView.builder(controller: _scroll, shrinkWrap: true, itemExtent: _rowH, itemCount: _found.length, itemBuilder: (_, i) => widget.row(_found[i])),
          ),
        ),
      ],
      if (_found.isEmpty && _text.text.trim().length >= 2)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text('No channel matches "${_text.text.trim()}".', style: ts(14, c: Ink0.dim))),
    ],
  );
}
