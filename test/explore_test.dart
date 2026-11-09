import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/data/explore_data.dart';

void main() {
  test('a group name gives its country', () {
    expect(countryOf('FR| FRANCE SPORT VIP')?.code, 'FR');
    expect(countryOf('UK| SKY SPORTS')?.code, 'UK');
    expect(countryOf('[AR] BEIN')?.code, 'AR');
    expect(countryOf('4K UHD 3840P'), isNull);
    expect(countryOf('LATINO DEPORTES')?.code, 'LAT');
    expect(countryOf('USA ENTERTAINMENT')?.code, 'US');
  });

  test('a group name gives what it holds', () {
    expect(kindsOf('FR| SOCCER PPV'), containsAll(['Soccer', 'Sports', 'PPV']));
    expect(kindsOf('FR| ENFANTS HD'), {'Kids'});
    expect(kindsOf('FR| DOCUMENTAIRE HD'), {'Documentary'});
    expect(kindsOf('UK| ENTERTAINMENT'), {'General'});
    expect(kindsOf('F1 TV'), containsAll(['Racing', 'Sports']));
  });

  test('all but a country leaves it out', () {
    final fr = ExploreGroup(1, 'FR| SPORT', 10, countryOf('FR| SPORT'), {'Sports'});
    final ar = ExploreGroup(2, 'AR| SPORT', 10, countryOf('AR| SPORT'), {'Sports'});
    const c = ExploreChoice(countries: {'AR'}, kinds: {'Sports'}, except: true);
    expect(c.takes(fr), isTrue);
    expect(c.takes(ar), isFalse);
  });

  test('a channel name gives its country before its group', () {
    expect(channelCountry('- NO EVENT STREAMING - EXCLUSIVE ES: MLS PPV 17', 'USA PPV')?.code, 'ES');
    expect(channelCountry('FR| TF1 HD', null)?.code, 'FR');
    expect(channelCountry('ESPN 2', 'USA SPORTS')?.code, 'US');
    expect(channelCountry('Live in: 4K', null), isNull);
  });

  test('Latin America splits into its countries, and 24/7 folds by itself', () {
    expect(countryOf('LAT| MEXICO HD')?.code, 'MX');
    expect(countryOf('LATINO| COLOMBIA')?.code, 'CO');
    expect(countryOf('ARGENTINA DEPORTES')?.code, 'ARG');
    expect(countryOf('UK SPORTS')?.code, 'UK');
    expect(groupLabel('FR| FRANCE'), 'Channels');
    expect(groupLabel('USA'), 'Channels');
    expect(groupLabel('FR| FRANCE HD'), 'FRANCE HD');
    expect(foldOf('FR| 24/7 BEIN CINEMA')?.key, '24/7');
    expect(foldOf('FR| FRANCE VIP')?.name, 'FRANCE');
  });

  test('any country a group names, by word or flag code', () {
    expect(countryOf('NP Nepal')?.name, 'Nepal');
    expect(countryOf('CRB Haiti')?.name, 'Haiti');
    expect(countryOf('CRB| JAMAICA TV')?.name, 'Jamaica');
    expect(countryOf('NGA| NIGERIA NEWS')?.name, 'Nigeria');
    expect(countryOf('SOUTH AFRICA SPORTS')?.name, 'South Africa');
    expect(countryOf('PHILIPPINES')?.name, 'Philippines');
    expect(countryOf('DEUTSCHLAND HD')?.code, 'DE');
    expect(groupLabel('Np Nepal'), 'Channels');
    expect(groupLabel('CRB Haiti Sports'), 'Haiti Sports');
    expect(channelCountry('LIVE IN: 4K', null), isNull);
  });

  test('a region tag then a code, unknown tags and Relax fold together', () {
    expect(countryOf('LAT| ARG FANATIZ PPV')?.code, 'ARG');
    expect(countryOf('LAT| VIX')?.code, 'MX');
    expect(countryOf('KU| KURDCINEMA')?.name, 'Kurdistan');
    final g = [
      {'id': 1, 'name': 'BEE| GOBOX', 'n': 3},
      {'id': 2, 'name': '4K RELAX UHD 3840P', 'n': 2},
      {'id': 3, 'name': 'BEE| OSN', 'n': 4},
      {'id': 4, 'name': '4K RELAX 1920P', 'n': 1},
    ];
    final f = foldGroups(g);
    expect([for (final (x, l) in f) '${x?.name}:${l.length}'], ['BEE:2', 'RELAX:2']);
    expect(foldLabel(f.first.$1, 'BEE| GOBOX'), 'GOBOX');
    readGroupCountries('{"GENERAL": "MX"}');
    expect(countryOf('GENERAL')?.code, 'MX');
    readGroupCountries(null);
  });
}
