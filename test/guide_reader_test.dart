import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/sources/xmltv_parser.dart';

const _guide = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE tv SYSTEM "xmltv.dtd">
<!-- made by <hand> -->
<tv generator-info-name="a &gt; b">
  <channel id="one.uk"><display-name lang="en">One &amp; Only</display-name><display-name>1</display-name><icon src="http://img.test/a.png?x=1&amp;y=2"/></channel>
  <channel id='two.uk'>
    <display-name><![CDATA[Two <Extra>]]></display-name>
  </channel>
  <programme start="20261101120000 +0100" stop="20261101130000 +0100" channel="one.uk" catchup-id="c1">
    <title lang="en">Tom &amp; Jerry&#39;s &#x2605; Hour</title>
    <sub-title>The &lt;first&gt; one</sub-title>
    <desc><![CDATA[Raw & <kept>]]> and more</desc>
    <category lang="en">Kids</category>
    <category lang="en">Comedy</category>
    <date>2019</date>
    <episode-num system="xmltv_ns">1.4.0/1</episode-num>
    <episode-num system="onscreen">S2E5</episode-num>
    <icon src="http://img.test/p.png"/>
    <rating system="MPAA"><value>PG</value></rating>
    <star-rating><value>7/10</value></star-rating>
    <new/><live/><previously-shown start="20200101"/><premiere>First</premiere>
  </programme>
  <programme start="20261101130000" stop="20261101123000" channel="one.uk"><title>Ends before it starts</title></programme>
  <programme start="nope" stop="20261101130000" channel="one.uk"><title>Bad time</title></programme>
  <programme start="20261101140000 -0530" stop="20261101150000 -05:30" channel="two.uk"><title>Second</title></programme>
</tv>
''';

Future<(List<XmltvChannel>, List<XmltvProgramme>)> _read(Iterable<String> chunks) async {
  final channels = <XmltvChannel>[];
  final shows = <XmltvProgramme>[];
  await parseXmltv(Stream.fromIterable(chunks), onChannel: channels.add, onProgramme: shows.add);
  return (channels, shows);
}

void main() {
  test('reads everything a guide can say', () async {
    final (channels, shows) = await _read([_guide]);
    expect(channels.map((c) => c.id), ['one.uk', 'two.uk']);
    expect(channels[0].names, ['One & Only', '1']);
    expect(channels[0].icon, 'http://img.test/a.png?x=1&y=2');
    expect(channels[1].names, ['Two <Extra>']);
    expect(shows, hasLength(2));
    final p = shows[0];
    expect(p.title, "Tom & Jerry's \u2605 Hour");
    expect(p.subTitle, 'The <first> one');
    expect(p.description, 'Raw & <kept> and more');
    expect(p.category, 'Kids');
    expect(p.year, 2019);
    expect((p.season, p.episode), (2, 5));
    expect(p.episodeRaw, 'S2E5');
    expect(p.icon, 'http://img.test/p.png');
    expect(p.rating, 'PG');
    expect(p.starRating, '7/10');
    expect((p.isNew, p.isLive, p.isRepeat, p.isPremiere), (true, true, true, true));
    expect(p.catchupId, 'c1');
    expect(p.start, DateTime.utc(2026, 11, 1, 11).millisecondsSinceEpoch ~/ 1000);
    expect(shows[1].start, DateTime.utc(2026, 11, 1, 19, 30).millisecondsSinceEpoch ~/ 1000);
    expect(shows[1].stop, DateTime.utc(2026, 11, 1, 20, 30).millisecondsSinceEpoch ~/ 1000);
  });

  test('a chunk can end anywhere at all', () async {
    final (channels, shows) = await _read([_guide]);
    String look(List<XmltvChannel> c, List<XmltvProgramme> p) => [...c.map((x) => '${x.id} ${x.names} ${x.icon}'), ...p.map((x) => '${x.channel} ${x.start} ${x.stop} ${x.title} ${x.subTitle} ${x.description} ${x.episodeRaw} ${x.rating} ${x.catchupId}')].join('\n');
    final whole = look(channels, shows);
    for (var at = 1; at < _guide.length; at++) {
      final (c, p) = await _read([_guide.substring(0, at), _guide.substring(at)]);
      expect(look(c, p), whole, reason: 'split at $at');
    }
    final (c, p) = await _read(_guide.split(''));
    expect(look(c, p), whole);
  });

  test('a guide that stops part way keeps what came before and says so', () async {
    final shows = <XmltvProgramme>[];
    final cut = _guide.indexOf('<programme start="20261101140000');
    await expectLater(parseXmltv(Stream.value(_guide.substring(0, cut + 20)), onChannel: (_) {}, onProgramme: shows.add), throwsFormatException);
    expect(shows, hasLength(1));
  });

  test('times read the same however they are written', () {
    int at(int h, [int m = 0]) => DateTime.utc(2026, 11, 1, h, m).millisecondsSinceEpoch ~/ 1000;
    expect(parseXmltvTime('20261101120000 +0000'), at(12));
    expect(parseXmltvTime('20261101120000 +0130'), at(10, 30));
    expect(parseXmltvTime('20261101120000 -0130'), at(13, 30));
    expect(parseXmltvTime('20261101120000 +01:30'), at(10, 30));
    expect(parseXmltvTime('20261101120000+0100'), at(11));
    expect(parseXmltvTime('202611011200 +0100'), at(11));
    expect(parseXmltvTime('20261101120000'), at(12));
    expect(parseXmltvTime('  20261101120000 +00  '), at(12));
    expect(parseXmltvTime('2026110112'), isNull);
    expect(parseXmltvTime(''), isNull);
    expect(parseXmltvTime(null), isNull);
  });
}
