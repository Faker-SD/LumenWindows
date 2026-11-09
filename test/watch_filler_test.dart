import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/core/addons/watch_filler.dart';

// Filler tags for anime, from Anime Filler List's pages. The numbers are only
// trusted when the air dates line up, so a show that does not line up gets no
// tags rather than wrong ones. The pages here are made up in the site's shape.

String _row(int n, String kind, String date) =>
    '<tr class="$kind ${n.isEven ? 'even' : 'odd'}" id="eps-$n"><td class="Number">$n</td><td class="Title"><a href="/shows/x/e$n" rel="nofollow">Episode $n</a></td><td class="Type"><span>x</span></td><td class="Date">$date</td> </tr>';

String _day(int n) => DateTime.utc(2020, 1, 1).add(Duration(days: 7 * (n - 1))).toIso8601String().substring(0, 10);

// Ten weekly episodes: 4 and 5 filler, 7 part filler, 9 anime canon.
final _page = [
  for (var n = 1; n <= 10; n++) _row(n, switch (n) { 4 || 5 => 'filler', 7 => 'mixed_canon/filler', 9 => 'anime_canon', _ => 'manga_canon' }, _day(n)),
].join('\n');

MetaVideo _ep(int s, int e, int n, {int shift = 0}) =>
    MetaVideo(id: 'tt1:$s:$e', title: 'E$e', season: s, episode: e, released: DateTime.utc(2020, 1, 1).add(Duration(days: 7 * (n - 1) + shift)).toIso8601String());

void main() {
  test('the index knows a show by its full name, either half, and with odd characters', () {
    final index = parseFillerIndex(
      '<a href="/shows/bleach-thousand-year-blood-war">Bleach: Thousand-Year Blood War (Bleach: Sennen Kessen-hen)</a>'
      '<a href="/shows/darwins-game">Darwin&#039;s Game</a><a href="/shows/one-piece">One Piece</a>',
    );
    expect(fillerSlugFor(index, 'Bleach: Thousand-Year Blood War'), 'bleach-thousand-year-blood-war');
    expect(fillerSlugFor(index, 'Bleach: Sennen Kessen-hen'), 'bleach-thousand-year-blood-war');
    expect(fillerSlugFor(index, "Darwin's Game"), 'darwins-game');
    expect(fillerSlugFor(index, 'ONE PIECE'), 'one-piece');
    expect(fillerSlugFor(index, 'Frieren'), isNull);
  });

  test('a show page reads as its episodes, each with its kind and day', () {
    final rows = parseFillerShow(_page);
    expect(rows.length, 10);
    expect(rows[3].kind, FillerKind.filler);
    expect(rows[6].kind, FillerKind.mixed);
    expect(rows[8].kind, isNull, reason: 'anime canon still counts as story');
    expect(rows[0].aired, DateTime.utc(2020));
  });

  test('one long season lines up by number', () {
    final eps = [for (var n = 1; n <= 10; n++) _ep(1, n, n)];
    expect(matchFiller(eps, parseFillerShow(_page)), {'tt1:1:4': FillerKind.filler, 'tt1:1:5': FillerKind.filler, 'tt1:1:7': FillerKind.mixed});
  });

  test('seasons are counted across, as fans number them, and specials never get a tag', () {
    final eps = [
      const MetaVideo(id: 'tt1:0:1', title: 'Special', season: 0, episode: 1, released: '2020-01-22T00:00:00.000Z'),
      for (var n = 1; n <= 6; n++) _ep(1, n, n),
      for (var n = 7; n <= 10; n++) _ep(2, n - 6, n),
    ];
    expect(matchFiller(eps, parseFillerShow(_page)), {'tt1:1:4': FillerKind.filler, 'tt1:1:5': FillerKind.filler, 'tt1:2:1': FillerKind.mixed});
  });

  test('a day off still lines up; numbers that do not, fall back to each episode\'s own day', () {
    expect(matchFiller([for (var n = 1; n <= 10; n++) _ep(1, n, n, shift: 1)], parseFillerShow(_page)).length, 3);
    // The site counts a recap this list leaves out, so every number is one off.
    final eps = [for (var n = 2; n <= 10; n++) _ep(1, n - 1, n)];
    expect(matchFiller(eps, parseFillerShow(_page)), {'tt1:1:3': FillerKind.filler, 'tt1:1:4': FillerKind.filler, 'tt1:1:6': FillerKind.mixed});
  });

  test('a different show of the same name lines up with nothing, so nothing is tagged', () {
    final eps = [for (var n = 1; n <= 10; n++) _ep(1, n, n, shift: 3000)];
    expect(matchFiller(eps, parseFillerShow(_page)), isEmpty);
  });

  test('only Japanese animation series ask the list', () {
    Meta m({String type = 'series', List<String> genres = const ['Animation'], String? country = 'Japan'}) => Meta(id: 'tt1', type: type, name: 'X', genres: genres, country: country);
    expect(looksLikeAnime(m()), isTrue);
    expect(looksLikeAnime(m(country: null)), isTrue, reason: 'Cinemeta often leaves the country out');
    expect(looksLikeAnime(m(country: 'United States')), isFalse);
    expect(looksLikeAnime(m(genres: const ['Drama'])), isFalse);
    expect(looksLikeAnime(m(type: 'movie')), isFalse);
  });
}
