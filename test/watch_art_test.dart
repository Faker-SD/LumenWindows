import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/stremio.dart';
import 'package:vesper/screens/watch/watch_title_more.dart';

Meta _m({String? background, String? poster}) => Meta(id: 'tt1', type: 'movie', name: 'X', background: background, poster: poster);

void main() {
  test('a wide picture is asked for at the size the screen needs', () {
    final cine = _m(background: 'https://images.metahub.space/background/medium/tt1/img');
    expect(watchBackdrop(cine, screenWidth: 1920).url, 'https://images.metahub.space/background/large/tt1/img');
    final tmdb = _m(background: 'https://image.tmdb.org/t/p/w780/a.jpg');
    expect(watchBackdrop(tmdb, screenWidth: 1600).url, 'https://image.tmdb.org/t/p/w1280/a.jpg');
    expect(watchBackdrop(tmdb, screenWidth: 1920).url, 'https://image.tmdb.org/t/p/original/a.jpg', reason: 'a screen past 1600 gets the full size');
    expect(watchBackdrop(tmdb, screenWidth: 3840).url, 'https://image.tmdb.org/t/p/original/a.jpg', reason: 'a 4K screen gets the full size');
    expect(watchBackdrop(tmdb, screenWidth: 1600).fromPoster, isFalse);
  });

  test('with no wide picture the poster stands in, and says so', () {
    final b = watchBackdrop(_m(poster: 'https://image.tmdb.org/t/p/w500/p.jpg'), screenWidth: 1920);
    expect(b.url, 'https://image.tmdb.org/t/p/w780/p.jpg');
    expect(b.fromPoster, isTrue);
    expect(watchBackdrop(_m(), screenWidth: 1920).url, isNull);
  });

  test('a logo is asked for at its full size', () {
    expect(watchLogoArt('https://image.tmdb.org/t/p/w500/l.png'), 'https://image.tmdb.org/t/p/original/l.png');
    expect(watchLogoArt('https://images.metahub.space/logo/medium/tt1/img'), 'https://images.metahub.space/logo/large/tt1/img');
    expect(watchLogoArt('https://logos.example.test/l.png'), 'https://logos.example.test/l.png', reason: 'other links pass through');
    expect(watchLogoArt(null), isNull);
    expect(watchLogoArt('file:///l.png'), isNull);
  });

  test('a season poster is asked for at w500, or medium on Cinemeta', () {
    expect(watchSeasonArt('https://image.tmdb.org/t/p/w342/s1.jpg'), 'https://image.tmdb.org/t/p/w500/s1.jpg');
    expect(watchSeasonArt('https://image.tmdb.org/t/p/original/s1.jpg'), 'https://image.tmdb.org/t/p/w500/s1.jpg');
    expect(watchSeasonArt('https://images.metahub.space/poster/small/tt1/img'), 'https://images.metahub.space/poster/medium/tt1/img');
    expect(watchSeasonArt(null), isNull);
  });
}
