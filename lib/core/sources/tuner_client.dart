import 'dart:convert';

import 'package:http/http.dart' as http;

import 'failure.dart';

class TunerInfo {
  const TunerInfo(this.name, this.tuners);
  final String name;
  final int? tuners;
}

class TunerChannel {
  const TunerChannel(this.number, this.name, this.url);
  final String number;
  final String name;
  final String url;
}

/// `192.168.1.50`, `http://192.168.1.50/discover.json` and the like, as a base
/// address with no page on the end.
String tunerBase(String address) {
  final text = address.trim().replaceAll(RegExp(r'/+$'), '');
  final full = RegExp(r'^https?://', caseSensitive: false).hasMatch(text) ? text : 'http://$text';
  return full.replaceFirst(RegExp(r'/(discover|lineup)\.json$', caseSensitive: false), '').replaceAll(RegExp(r'/+$'), '');
}

/// An HDHomeRun style antenna tuner at an address the user typed. The network is
/// never searched. `discover.json` can carry the device's own key, which is
/// read past and kept nowhere.
class TunerClient {
  TunerClient({required String address, http.Client? client}) : base = tunerBase(address), _http = client ?? http.Client();

  final String base;
  final http.Client _http;

  Future<dynamic> _get(String page) async {
    final res = await _http.get(Uri.parse('$base/$page')).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw const SourceFailure(tunerNotFound);
    try {
      return jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    } on FormatException {
      throw const SourceFailure(tunerNotFound);
    }
  }

  Future<TunerInfo> discover() async {
    final d = await _get('discover.json');
    if (d is! Map || !(d.containsKey('DeviceID') || d.containsKey('FriendlyName') || d.containsKey('ModelNumber'))) throw const SourceFailure(tunerNotFound);
    final name = '${d['FriendlyName'] ?? d['ModelNumber'] ?? ''}'.trim();
    return TunerInfo(name.isEmpty ? 'Antenna tuner' : name, int.tryParse('${d['TunerCount']}'));
  }

  /// Everything the tuner can play. Channels marked as copy protected can't be
  /// decoded by a player, so they stay out of the list.
  Future<List<TunerChannel>> lineup() async {
    final d = await _get('lineup.json');
    if (d is! List) throw const SourceFailure(tunerNotFound);
    return [
      for (final r in d.whereType<Map>())
        if (r['URL'] != null && '${r['URL']}'.isNotEmpty && '${r['DRM']}' != '1') TunerChannel('${r['GuideNumber'] ?? ''}', '${r['GuideName'] ?? r['GuideNumber'] ?? 'Channel'}', '${r['URL']}'),
    ];
  }

  void close() => _http.close();
}
