import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/brain/places.dart';
import 'package:vesper/core/brain/recognize.dart';

void main() {
  test('local stations by on-air name, call sign and city', () {
    final bay = recognize('US: NBC BAY AREA HD', null)!;
    expect((bay.kind, bay.key, bay.network, bay.sure), ('local', 'KNTV', 'nbc', true));
    expect(recognize('KGO-DT', null)?.key, 'KGO');
    expect(recognize('USA | ABC 7 KGO', null)?.key, 'KGO');
    expect(recognize('KGO HD', 'USA LOCALS')?.key, 'KGO');
    expect(recognize('ABC 7 San Francisco', null)?.key, 'KGO');
    final sac = recognize('NBC Sacramento', null)!;
    expect((sac.kind, sac.network, sac.sure), ('local', 'nbc', true));
    expect(sac.key, 'KCRA');
    final elko = recognize('ABC 8 Elko Nevada', null)!;
    expect((elko.kind, elko.sure), ('local', false));
    expect(recognize('KING 5 Seattle', null)?.key, 'KING');
    expect(recognize('King of Queens', null), isNull);
    expect(recognize('Doctor Who Channel', null), isNull);
  });

  test('a network and a city Vesper has no station for is still local and sure', () {
    final m = recognize('CBS Valdosta', null)!;
    expect((m.kind, m.network, m.sure), ('local', 'cbs', true));
    expect(m.key, 'cbs@Valdosta,GA');
    expect(m.places.single.name, 'Valdosta');
  });

  test('a city shared by several states keeps every choice', () {
    final m = recognize('FOX Portland', null)!;
    expect(m.places.map((p) => p.state), containsAll(['OR', 'ME']));
    expect(settleLocal(m, placeNamed('Bangor', 'ME')).key, 'WPFO');
    expect(settleLocal(m, placeNamed('Salem', 'OR')).key, 'KPTV');
    expect(recognize('FOX 23 Portland Maine', null)?.key, 'WPFO');
  });

  test('a network and a number alone is a guess', () {
    final m = recognize('CBS 13', null)!;
    expect((m.kind, m.network, m.sure), ('local', 'cbs', false));
    expect(m.why, contains('no city'));
    final call = recognize('KZZZ NBC', null)!;
    expect((call.kind, call.sure), ('local', false));
  });

  test('network feeds with their side', () {
    expect(recognize('ABC', null)?.kind, 'feed');
    final east = recognize('ABC East', null)!;
    expect((east.kind, east.key, east.side), ('feed', 'abc', 'east'));
    expect(recognize('NBC West HD', null)?.side, 'west');
    expect(recognize('US: FOX (PACIFIC)', null)?.side, 'west');
  });

  test('national channels are never mistaken for local ones', () {
    expect(recognize('FOX Sports 1', null)?.key, 'fs1');
    expect(recognize('FOX News', null)?.key, 'fox news');
    expect(recognize('CBS Sports Network HD', null)?.key, 'cbssn');
    expect(recognize('ESPN 2', null)?.key, 'espn2');
    expect(recognize('US: ESPN', null)?.key, 'espn');
    expect(recognize('USA Network East', null)?.key, 'usa');
    final hbo = recognize('HBO West', null)!;
    expect((hbo.kind, hbo.key, hbo.side), ('national', 'hbo', 'west'));
    expect(recognize('History Channel HD', null)?.key, 'history');
  });

  test('regional sports channels', () {
    final m = recognize('NBC Sports Bay Area HD', null)!;
    expect((m.kind, m.key, m.sure), ('regional', 'nbcs bay area', true));
    expect(recognize('Bally Sports SoCal', null)?.key, 'fdsn socal');
  });

  test('a call sign beside a network written with its number', () {
    expect(recognize('KGO ABC7', null)?.key, 'KGO');
    expect(recognize('KTVU FOX2 HD', null)?.key, 'KTVU');
    expect(recognize('WNYW FOX5', null)?.key, 'WNYW');
    expect(recognize('FOX5 Atlanta', null)?.key, 'WAGA');
  });

  test('a national name with a tag after it', () {
    expect(recognize('FOX Sports 1 US', null)?.key, 'fs1');
    expect(recognize('FOX Sports 1 (FS1)', null)?.key, 'fs1');
    expect(recognize('ESPN USA HD', null)?.key, 'espn');
  });

  test('a big account reads quickly', () {
    final names = [for (var i = 0; i < 30000; i++) ['US: ESPN $i HD', 'UK: Sky Sports ${i % 9}', 'NBC ${i % 60} San Jose', 'Movie Channel $i', 'KGO $i'][i % 5]];
    final w = Stopwatch()..start();
    for (final n in names) {
      recognize(n, 'US| ENTERTAINMENT');
    }
    expect(w.elapsedMilliseconds, lessThan(4000));
  });

  test('channels from another country, or that only look close, are left alone', () {
    expect(recognize('UK: NBC', null), isNull);
    expect(recognize('ESPN', 'CA| SPORTS'), isNull);
    expect(recognize('Discovery Kids Latin', null), isNull);
    expect(recognize('NBC Sports Gold Pass', null), isNull);
    expect(recognize('Fox Life', null), isNull);
  });
}
