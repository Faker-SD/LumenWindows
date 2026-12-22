import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/addons/vesper_catalog_meta.dart';

// Movies' spotlight, the same on every device: the newest films most watched, 10 of them (the owner, 2026-12-22).
void main() {
  test('the spotlight asks TMDB for the most watched films of the last 60 days', () {
    final (path, params) = spotlightList.request('US', 1);
    expect(path, '/discover/movie');
    expect(params['sort_by'], 'popularity.desc');
    final since = DateTime.parse(params['primary_release_date.gte']!), until = DateTime.parse(params['primary_release_date.lte']!);
    expect(until.difference(since).inDays, spotlightDays);
    expect(DateTime.now().difference(until).inDays, 0);
    expect(spotlightCount, 10);
  });
}
