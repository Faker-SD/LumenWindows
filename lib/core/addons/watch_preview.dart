import 'dart:math' as math;

import '../data/player_prefs.dart' show ContentLanguage, contentLanguage, contentLanguages, wantedLanguage;
import '../sources/normalize.dart' show norm;
import 'streams.dart';
import 'stremio.dart';
import 'watch_filler.dart' show isAnime;
import 'watch_streams.dart';
import 'watch_subtitles.dart' show languageOf;

// The muted preview a hover card on a PC, or the banner on a TV, plays of a
// title. It only ever plays a stream the person's debrid service already has
// ready. Added 2026-11-05 at the owner's request. See docs/SECURITY.md and
// ADR 0016.

// Tier 2, easy to change here.

/// How long a hover card shows its picture before the preview is asked for.
/// None since 2026-11-06: the card itself already waited for the pointer to
/// rest, and what the preview needs was asked for when the pointer landed.
const previewAfter = Duration.zero;

/// How long a TV banner rests on a title before its preview is asked for. The
/// banner itself already waited for focus to settle, so about a second in all.
const previewTvAfter = Duration(milliseconds: 550);

/// Where a preview starts, as a share of the film or episode, so it lands in
/// the story whatever the length: past the opening titles or an anime's
/// opening song, and far from the end credits, which a 30 second clip never
/// reaches from here (the owner, 2026-11-09: previews played intros and
/// credits). Tier 2. Was 10 minutes into a film and 3.5 into an episode.
const previewFilmAt = 0.3;
const previewEpisodeAt = 0.4;

/// How long a preview plays before the picture comes back.
const previewLength = Duration(seconds: 30);

/// How long the Trailer window plays the film before its picture comes back.
const trailerLength = Duration(minutes: 3);

/// How long the addons get to name a ready stream. After this the card keeps
/// its picture, with nothing said.
const previewWaitMost = Duration(seconds: 5);

/// Once one addon named a ready stream, how long the others get to name a
/// better one before the preview starts with what it has.
/// 100 ms since 2026-11-06, from 300: the first ready stream is nearly always
/// good enough for a muted clip on a card.
const previewGrace = Duration(milliseconds: 100);

/// The sharpest a preview plays when a ready stream this sharp or less is
/// there: a small picture starts sooner from a lighter file. A title with
/// only sharper ready streams still previews. 720 since 2026-11-06, from
/// 1080: the card is about 420 wide, and a lighter file starts sooner.
const previewQualityMost = 720;

/// How long a preview's picture takes to fade in. 220 ms since 2026-11-06,
/// from 500, so it reads as starting sooner.
const previewFadeIn = Duration(milliseconds: 220);

/// A preview: the film or episode, and how far into it it starts, 0 to 1.
typedef PreviewOf = ({String type, String id, double at});

/// What a title's preview plays: the film itself, or for a series the episode
/// Play would start, [videoId]. Null when there is nothing to play, such as a
/// series whose episodes are not known yet.
PreviewOf? previewOf(MetaPreview m, {String? videoId}) {
  if (m.type == 'movie') return (type: m.type, id: m.id, at: previewFilmAt);
  if (videoId == null || videoId == m.id) return null;
  return (type: m.type, id: videoId, at: previewEpisodeAt);
}

/// The one stream a preview may play: a ready debrid stream, ranked the way
/// [bestStream] ranks them for Play with the person's own settings, but at
/// most [previewQualityMost] and the smaller file first when such a one is
/// ready, else at most 1080 the same way, else the sharpest. Never a torrent,
/// never one the service would still have to fetch, never one that needs
/// headers of its own, and only a web link. Null when there is none.
///
/// With [title], the file must be named for it: a file whose name starts with
/// the title first, else one that says no name. A file named for something
/// else, or only mentioning the title further in, never previews, since a preview
/// plays by itself and a wrong show is worse than none (the owner saw another
/// show play over Nocturne, 2026-11-06).
WatchStream? previewStream(Iterable<StreamGroup> groups, StreamPrefs prefs, {String? title}) {
  bool web(String url) => switch (Uri.tryParse(url)?.scheme) { 'https' || 'http' => true, _ => false };
  final ready = [
    for (final g in groups)
      for (final s in g.streams)
        if (s.playable && s.instant && !s.needsTorrent && s.headers.isEmpty && web(s.url!) && !_sample.hasMatch('${s.filename ?? ''} ${s.lines.firstOrNull ?? ''}')) s,
  ];
  final all = title == null ? ready : _namedFor(ready, title);
  if (all.isEmpty) return _anyStream(groups, web, title);
  StreamPrefs upTo(int most) => StreamPrefs(maxQuality: math.min(prefs.maxQuality, most), language: prefs.language, skipCam: prefs.skipCam, smaller: true);
  return bestStream(all, prefs: upTo(previewQualityMost)) ?? bestStream(all, prefs: upTo(1080)) ?? bestStream(all, prefs: prefs);
}

/// With no stream marked ready, as some addons never mark them (the owner's saw no preview, 2026-12-02): a
/// web link of the title's own, as the TV's cards take one, the sharpest up to 1080, never a torrent or one
/// that needs headers, never one said to be still downloading.
WatchStream? _anyStream(Iterable<StreamGroup> groups, bool Function(String) web, String? title) {
  final fetching = RegExp(r'download|⏳|\buncached\b', caseSensitive: false);
  final some = [
    for (final g in groups)
      for (final s in g.streams)
        if (s.playable && !s.needsTorrent && s.headers.isEmpty && web(s.url!) && !_sample.hasMatch('${s.filename ?? ''} ${s.lines.firstOrNull ?? ''}') && !fetching.hasMatch(s.label)) s,
  ];
  final named = title == null ? some : _namedFor(some, title);
  int rank(WatchStream s) => switch (s.quality ?? 0) { 1080 => 5, 720 => 4, 1440 => 3, 0 => 2, final q when q < 2160 => 1, _ => 0 };
  return ([...named]..sort((a, b) => rank(b) - rank(a))).where((s) => rank(s) > 0).firstOrNull;
}

// A short clip an uploader adds beside the real file.
final _sample = RegExp(r'\bsample\b', caseSensitive: false);

/// How a file's name stands to the title it was asked for.
enum ReleaseName {
  /// It starts with the title, after any [group] tag.
  starts,

  /// It names a word of the title, but not first.
  mentions,

  /// It says no name to judge by.
  unsaid,

  /// It names none of the title: some other show or film.
  other,
}

// Words too common to tell two titles apart.
const _common = {'the', 'a', 'an', 'of', 'and', 'in', 'on', 'to', 'no', 'de', 'la', 'le', 'el'};

/// How [s]'s file name, or else the addon's first line about it, stands to
/// [title]. Bracketed tags such as "[SubsPlease]" are not the name.
ReleaseName releaseNames(WatchStream s, String title) {
  final raw = s.filename ?? s.lines.firstOrNull;
  if (raw == null || raw.trim().isEmpty) return ReleaseName.unsaid;
  final name = norm(raw.replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), ' ')).split(' ').where((w) => w.isNotEmpty).toList();
  final words = norm(title).split(' ').where((w) => w.isNotEmpty).toList();
  final telling = words.where((w) => !_common.contains(w)).toSet();
  if (name.isEmpty || telling.isEmpty) return ReleaseName.unsaid;
  final first = name.firstWhere((w) => !_common.contains(w), orElse: () => name.first);
  if (first == telling.first || words.take(2).contains(first)) return ReleaseName.starts;
  return name.any(telling.contains) ? ReleaseName.mentions : ReleaseName.other;
}

List<WatchStream> _namedFor(List<WatchStream> ready, String title) {
  final kinds = {for (final s in ready) s: releaseNames(s, title)};
  // A file that only mentions the title, such as "Castlevania Nocturne" for
  // Nocturne, may be another show of the same word, so it never previews.
  for (final k in const [ReleaseName.starts, ReleaseName.unsaid]) {
    final l = [for (final s in ready) if (kinds[s] == k) s];
    if (l.isNotEmpty) return l;
  }
  return const [];
}

/// Tier 2: how long a preview waits for the title's details to say its
/// language. After that it plays as it would.
const previewLanguageWait = Duration(seconds: 3);

/// The audio language a preview plays in when the title's own is unknown,
/// the way the full player chooses it: the show's own choice ([show], a code
/// it remembered), else the Playback page's ([global], automatic meaning the
/// device's language). Null leaves the file's own first track.
ContentLanguage? previewLanguage({String? show, String? global}) => show != null ? languageOf(show) : wantedLanguage(global);

/// The language [m] was made in, which its preview plays in whatever the
/// person's own audio setting says (the owner, 2026-11-09): Japanese for an
/// anime, German for Dark. From its details' original language, a name or a
/// code, the first when several; an anime with none is Japanese. Null when
/// unknown, which leaves the person's own choice.
ContentLanguage? titleLanguage(MetaPreview m) {
  final first = m is Meta ? m.language?.split(RegExp(r'[,/]')).first.trim().toLowerCase() : null;
  final named = first == null || first.isEmpty ? null : (languageOf(first) ?? contentLanguages.where((l) => l.name.toLowerCase() == first).firstOrNull);
  return named ?? (isAnime(m) ? contentLanguage('ja') : null);
}
