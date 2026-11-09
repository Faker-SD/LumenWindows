import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/screens/feed_search.dart';

void main() {
  test('a team is told by its clearest words', () {
    expect(teamWords('Borussia Dortmund'), ['dortmund']);
    expect(teamWords('Real Betis'), ['betis']);
    expect(teamWords('Manchester City'), ['manchester']);
    expect(teamWords('Atlético Madrid'), ['atletico', 'madrid']);
  });
}
