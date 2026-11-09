
import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/addons/watch_cast.dart' show castSearchLink;
import '../../core/addons/watch_trailers.dart';
import '../../ui/art.dart' show EdgeClip, Strip0;
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../highlights.dart' show highlightsPlayHere, openInBrowser;
import 'watch_episodes.dart';

export 'watch_title_keys.dart';

/// Opens a link in the browser. Tests swap it, so nothing really opens.
Future<void> Function(String url) watchOpenLink = openInBrowser;

/// Where a trailer plays: YouTube's own page, in the browser.
String trailerLink(String ytId) => Uri.https('www.youtube.com', '/watch', {'v': ytId}).toString();

/// The title's big picture. TMDB pictures come in sizes, and no more than
/// 1280 across is needed.
String? watchTitleArt(Meta? m) => webArt((m?.background ?? m?.poster)?.replaceFirst('/original/', '/w1280/'));

// TMDB and Cinemeta's picture servers both take a size in the link.
final _tmdbSize = RegExp(r'/t/p/(w\d+|original)/');

/// A picture for each of [count] trailer cards. With the title's other wide
/// pictures, as Vesper Catalog sends them, each card gets a different one,
/// going round again when there are more trailers than pictures, at TMDB's
/// w780, plenty for a card 260 across. With none, every card shares the
/// title's own picture, so it loads once. YouTube's pictures are never used:
/// they would reach a host Vesper does not use.
List<String?> trailerArt(Meta m, int count) {
  final more = [for (final u in m.pictures) ?webArt(u.replaceFirst(_tmdbSize, '/t/p/w780/'))];
  if (more.isEmpty) return List.filled(count, watchTitleArt(m));
  return [for (var i = 0; i < count; i++) more[i % more.length]];
}

/// What each trailer card is called: its own name, else its kind. Names that
/// repeat get a number, so "Trailer" twice reads "Trailer 1" and "Trailer 2".
List<String> trailerNames(List<MetaTrailer> trailers) {
  final names = [for (final t in trailers) t.name ?? t.kind ?? 'Trailer'];
  final counts = <String, int>{};
  for (final n in names) {
    counts[n] = (counts[n] ?? 0) + 1;
  }
  final seen = <String, int>{};
  return [
    for (final n in names)
      if (counts[n]! > 1) '$n ${seen[n] = (seen[n] ?? 0) + 1}' else n,
  ];
}

/// The big picture behind a title's page, sized for the screen it fills: a
/// screen more than 1600 pixels across gets the full size, others 1280 wide.
/// Cinemeta's medium is soft on any big screen, so its large one is asked for.
/// [fromPoster] is true when the title has no wide picture and its poster stands in.
({String? url, bool fromPoster}) watchBackdrop(Meta? m, {required double screenWidth}) {
  final wide = m?.background;
  if (wide != null) {
    final size = screenWidth > 1600 ? 'original' : 'w1280';
    final url = wide.replaceFirst(_tmdbSize, '/t/p/$size/').replaceFirst('metahub.space/background/medium/', 'metahub.space/background/large/');
    return (url: webArt(url), fromPoster: false);
  }
  final tall = m?.poster;
  if (tall == null) return (url: null, fromPoster: false);
  return (url: webArt(tall.replaceFirst(_tmdbSize, '/t/p/w780/').replaceFirst('metahub.space/poster/small/', 'metahub.space/poster/medium/')), fromPoster: true);
}

final _metahubLogo = RegExp(r'metahub\.space/logo/(small|medium)/');
final _metahubPoster = RegExp(r'metahub\.space/poster/small/');

/// A title's logo at its full size, so it stays sharp at 560 across on any
/// screen: TMDB's original, Cinemeta's large. Other links pass through.
String? watchLogoArt(String? raw) => webArt(raw?.replaceFirst(_tmdbSize, '/t/p/original/').replaceFirst(_metahubLogo, 'metahub.space/logo/large/'));

/// A season's poster at the size its tile needs: TMDB's w500, Cinemeta's medium.
String? watchSeasonArt(String? raw) => webArt(raw?.replaceFirst(_tmdbSize, '/t/p/w500/').replaceFirst(_metahubPoster, 'metahub.space/poster/medium/'));

/// How many pixels wide to decode a picture shown [width] across, so it is
/// never stretched up from a smaller copy. [grow] covers a hover that lifts it.
int watchDecode(BuildContext context, double width, {double grow = 1.0}) => (width * grow * MediaQuery.devicePixelRatioOf(context)).ceil();

const _languages = {
  'ar': 'Arabic',
  'cs': 'Czech',
  'da': 'Danish',
  'de': 'German',
  'el': 'Greek',
  'en': 'English',
  'es': 'Spanish',
  'fi': 'Finnish',
  'fr': 'French',
  'he': 'Hebrew',
  'hi': 'Hindi',
  'hu': 'Hungarian',
  'id': 'Indonesian',
  'it': 'Italian',
  'ja': 'Japanese',
  'ko': 'Korean',
  'nl': 'Dutch',
  'no': 'Norwegian',
  'pl': 'Polish',
  'pt': 'Portuguese',
  'ro': 'Romanian',
  'ru': 'Russian',
  'sv': 'Swedish',
  'ta': 'Tamil',
  'te': 'Telugu',
  'th': 'Thai',
  'tr': 'Turkish',
  'uk': 'Ukrainian',
  'zh': 'Chinese',
};

/// "English" from "en". A name, or a code it does not know, passes through.
String? languageName(String? raw) => raw == null ? null : _languages[raw.trim().toLowerCase()] ?? raw;

/// "CV" from "Corin Vale": the first and last words' first letters.
String initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  final first = words.first.characters.first;
  return (words.length == 1 ? first : first + words.last.characters.first).toUpperCase();
}

/// The age rating in a thin box, as on a film's poster.
class WRatingBox extends StatelessWidget {
  const WRatingBox(this.text, {super.key, this.size = 13});
  final String text;

  /// The letters' size.
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: size * 0.46, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: W0.text2, width: 1.2),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: wt(size, w: FontWeight.w700, c: W0.text2),
    ),
  );
}

/// What sits below Play and the episodes: the cast, the trailers, then the facts.
/// [head] is the size of the sections' names, as the page's own Seasons.
List<Widget> watchTitleSections(BuildContext context, Meta m, {required double width, double head = 21}) {
  final trailers = highlightsPlayHere ? trailerPicks(m.trailerClips) : const <MetaTrailer>[];
  final facts = _facts(m);
  Widget title(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(s, style: wt(head, w: FontWeight.w700)),
  );
  return [
    if (m.castMembers.isNotEmpty) ...[const SizedBox(height: 32), title('Cast'), _CastRow(m.castMembers.take(30).toList())],
    if (trailers.isNotEmpty) ...[const SizedBox(height: 28), title('Trailers'), _TrailerRow(trailers, art: trailerArt(m, trailers.length), name: m.name)],
    if (facts.isNotEmpty) ...[
      const SizedBox(height: 32),
      title(m.type == 'movie' ? 'Movie details' : 'Series details'),
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width.clamp(0, 640), child: _Facts(facts)),
      ),
    ],
  ];
}

List<(String, String)> _facts(Meta m) => [
  if (m.status case final v?) ('Status', v),
  if (releasedOn(m.released) ?? m.releaseInfo case final v?) ('Release info', v),
  if (shortRuntime(m.runtime) case final v?) ('Runtime', v),
  if (m.certification case final v?) ('Certification', v),
  if (m.country case final v?) ('Origin country', v),
  if (languageName(m.language) case final v?) ('Original language', v),
  if (m.awards case final v?) ('Awards', v),
];

class _Facts extends StatelessWidget {
  const _Facts(this.rows);
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (label, value) in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 170,
                child: Text(label, style: wt(15, c: W0.text3)),
              ),
              Expanded(
                child: Text(
                  value,
                  style: wt(15, w: FontWeight.w500, c: W0.text),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// A sideways row that a mouse can drag and a remote moves through by focus.
/// [arrowsAt] is how far down its pictures' middle is.
Widget _strip(double height, int count, Widget Function(int i) card, {double gap = 16, required double arrowsAt}) => SizedBox(
  height: height,
  child: Builder(
    builder: (context) => EdgeClip(
      left: W0.side(context),
      child: Strip0.list(
        wheel: false,
        arrowsAt: arrowsAt,
        builder: (c) => ListView.separated(
          controller: c,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.only(right: W0.side(context)),
          itemCount: count,
          separatorBuilder: (_, _) => SizedBox(width: gap),
          itemBuilder: (_, i) => card(i),
        ),
      ),
    ),
  ),
);

const _face = 96.0;

class _CastRow extends StatelessWidget {
  const _CastRow(this.people);
  final List<CastMember> people;
  @override
  Widget build(BuildContext context) => _strip(_face + 62, people.length, (i) => _CastCard(people[i], i), gap: 12, arrowsAt: _face / 2);
}

/// A round photo, or the initials on a dark circle, with the name and the part below.
/// A click searches the name on Google in the browser.
class _CastCard extends StatefulWidget {
  const _CastCard(this.c, this.i);
  final CastMember c;
  final int i;
  @override
  State<_CastCard> createState() => _CastCardState();
}

class _CastCardState extends State<_CastCard> {
  late final _node = FocusNode(debugLabel: 'watch cast ${widget.i}');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final letters = Container(
      alignment: Alignment.center,
      color: W0.card,
      child: Text(
        initials(c.name),
        style: wt(26, w: FontWeight.w700, c: W0.text2),
      ),
    );
    final photo = webArt(c.photo?.replaceFirst('/original/', '/w185/'));
    return SizedBox(
      width: _face + 16,
      child: WFocus(
        focusNode: _node,
        // On a PC a click searches the name; a TV must still reach it to scroll.
        onTap: isTv ? () {} : () => watchOpenLink(castSearchLink(c.name)),
        ring: false,
        builder: (_, lit) => Column(
          children: [
            AnimatedContainer(
              duration: motion(context, W0.focus),
              width: _face,
              height: _face,
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: lit ? W0.text : Colors.transparent, width: 2),
              ),
              decoration: const BoxDecoration(shape: BoxShape.circle, color: W0.card),
              child: photo == null ? letters : NetImage(photo, width: _face, height: _face, cacheWidth: watchDecode(context, _face), failed: letters),
            ),
            const SizedBox(height: 8),
            Text(
              c.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: wt(14, w: FontWeight.w600),
            ),
            if (c.character != null)
              Text(
                c.character!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: wt(12.5, c: W0.text3),
              ),
          ],
        ),
      ),
    );
  }
}

const _trailerW = 260.0;
const _trailerH = 146.0;

class _TrailerRow extends StatelessWidget {
  const _TrailerRow(this.trailers, {required this.art, required this.name});
  final List<MetaTrailer> trailers;

  /// One picture for each trailer, from [trailerArt].
  final List<String?> art;
  final String name;
  @override
  Widget build(BuildContext context) {
    final names = trailerNames(trailers);
    return _strip(
      _trailerH + 34,
      trailers.length,
      (i) => _TrailerCard(trailers[i], i, art: art[i], name: names[i], title: name),
      arrowsAt: _trailerH / 2,
    );
  }
}

/// A picture from the title with a play mark, its kind in a badge and its
/// name below. Pressing it opens the trailer.
class _TrailerCard extends StatefulWidget {
  const _TrailerCard(this.t, this.i, {required this.art, required this.name, required this.title});
  final MetaTrailer t;
  final int i;
  final String? art;

  /// The card's own name, from [trailerNames].
  final String name;

  /// The title's name, shown while the picture loads or when it has none.
  final String title;
  @override
  State<_TrailerCard> createState() => _TrailerCardState();
}

class _TrailerCardState extends State<_TrailerCard> {
  late final _node = FocusNode(debugLabel: 'watch trailer ${widget.i}');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    // The kind in a badge, as an episode's number, unless the name already is it.
    final kind = widget.t.kind;
    final badge = kind != null && !name.toLowerCase().startsWith(kind.toLowerCase()) ? kind.toUpperCase() : null;
    final gap = WArtGap(widget.title);
    return SizedBox(
      width: _trailerW,
      child: WFocus(
        focusNode: _node,
        onTap: () => watchOpenLink(trailerLink(widget.t.ytId)),
        ring: false,
        grow: 1.02,
        builder: (_, lit) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: motion(context, W0.focus),
              width: _trailerW,
              height: _trailerH,
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(W0.posterR),
                border: Border.all(color: lit ? W0.text : Colors.transparent, width: 2),
              ),
              decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(W0.posterR)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.art case final url?) NetImage(url, cacheWidth: watchDecode(context, _trailerW, grow: 1.02), failed: gap) else gap,
                  if (badge != null)
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(6)),
                        child: Text(badge, style: wt(11, w: FontWeight.w700, spacing: 0.9)),
                      ),
                    ),
                  Center(
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x8C000000)),
                      child: const Icon(Icons.play_arrow_rounded, size: 28, color: W0.text),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: wt(15, w: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
