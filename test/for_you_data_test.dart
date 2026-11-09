import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/places.dart';
import 'package:vesper/core/brain/stations.dart';
import 'package:vesper/core/brain/teams.dart';

void main() {
  test('places know where cities are', () {
    final sf = placeNamed('San Francisco', 'CA')!;
    expect(sf.lat, closeTo(37.77, 0.2));
    expect(sf.lon, closeTo(-122.42, 0.2));
    final la = placeNamed('Los Angeles', 'CA')!;
    expect(milesTo(sf, la), inInclusiveRange(330, 360));
    expect(placeNamed('Portland')!.state, 'OR');
    expect(placeNamed('Portland', 'ME')!.state, 'ME');
    expect(placeNamed('Saint Louis')!.name, 'St. Louis');
    expect(placeNamed('bay area')!.name, 'San Francisco');
  });

  test('West feeds suit the western states', () {
    expect(westOf('CA'), isTrue);
    expect(westOf('CO'), isTrue);
    expect(westOf('NY'), isFalse);
    expect(westOf('TX'), isFalse);
    expect(westByClock(DateTime.utc(2026)), isFalse);
  });

  test('a place found inside channel words', () {
    final hit = placeInWords('abc 7 san francisco hd'.split(' '))!;
    expect(hit.places.first.name, 'San Francisco');
    expect(hit.start, 2);
    expect(hit.length, 2);
    expect(placeInWords('fox 12 portland'.split(' '))!.places.map((p) => p.state), containsAll(['OR', 'ME']));
    expect(placeInWords('fox portland maine'.split(' '))!.places.single.state, 'ME');
    expect(placeInWords('nbc new york'.split(' '))!.places.first.name, 'New York');
    expect(placeInWords('espn hd'.split(' ')), isNull);
  });

  test('every station, regional channel and team home is a known place', () {
    for (final s in usStations) {
      expect(placeNamed(s.city, s.state), isNotNull, reason: '${s.call} in ${s.city}, ${s.state}');
      expect(networkNames.containsKey(s.network), isTrue, reason: s.call);
    }
    for (final r in regionals) {
      expect(placeNamed(r.city, r.state), isNotNull, reason: r.name);
    }
    for (final home in teamHomes.values) {
      final [city, st] = home.split('|');
      expect(placeNamed(city, st), isNotNull, reason: home);
    }
  });

  test('call signs are unique and point at their network', () {
    expect(stationsByCall.length, usStations.length);
    expect(stationsByCall['KGO']!.network, 'abc');
    expect(stationsByCall['KNTV']!.brands, contains('nbc bay area'));
  });

  test('regional channels name real team keys', () {
    final keys = {for (final t in teams) t.key};
    for (final r in regionals) {
      for (final t in r.teams) {
        expect(keys, contains(t), reason: '${r.name}: $t');
      }
    }
    for (final k in teamHomes.keys) {
      expect(keys, contains(k));
    }
  });
}
