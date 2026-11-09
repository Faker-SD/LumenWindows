
class XmltvChannel {
  XmltvChannel(this.id, this.names, this.icon);
  final String id;
  final List<String> names;
  final String? icon;
}

class XmltvProgramme {
  XmltvProgramme({
    required this.channel,
    required this.start,
    required this.stop,
    required this.title,
    this.subTitle,
    this.description,
    this.category,
    this.icon,
    this.season,
    this.episode,
    this.episodeRaw,
    this.year,
    this.rating,
    this.starRating,
    this.isNew = false,
    this.isLive = false,
    this.isRepeat = false,
    this.isPremiere = false,
    this.catchupId,
  });

  final String channel;
  final int start;
  final int stop;
  final String title;
  final String? subTitle;
  final String? description;
  final String? category;
  final String? icon;
  final int? season;
  final int? episode;
  final String? episodeRaw;
  final int? year;
  final String? rating;
  final String? starRating;
  final bool isNew;
  final bool isLive;
  final bool isRepeat;
  final bool isPremiere;
  final String? catchupId;
}

int _digit(String s, int i) {
  if (i >= s.length) return -1;
  final d = s.codeUnitAt(i) - 0x30;
  return d >= 0 && d <= 9 ? d : -1;
}

int _pair(String s, int i) {
  final a = _digit(s, i);
  final b = _digit(s, i + 1);
  return a < 0 || b < 0 ? -1 : a * 10 + b;
}

/// `20261031130000 +0000` to unix seconds. Null when the time cannot be read.
int? parseXmltvTime(String? s) {
  if (s == null) return null;
  final t = s.trim();
  final century = _pair(t, 0);
  final year = _pair(t, 2);
  final month = _pair(t, 4);
  final day = _pair(t, 6);
  final hour = _pair(t, 8);
  final minute = _pair(t, 10);
  if (century < 0 || year < 0 || month < 0 || day < 0 || hour < 0 || minute < 0) return null;
  var at = 12;
  var second = _pair(t, at);
  if (second < 0) {
    second = 0;
  } else {
    at += 2;
  }
  while (at < t.length && (t.codeUnitAt(at) == 0x20 || t.codeUnitAt(at) == 0x09)) {
    at++;
  }
  final utc = DateTime.utc(century * 100 + year, month, day, hour, minute, second);
  var offset = 0;
  final sign = at < t.length ? t.codeUnitAt(at) : 0;
  final hours = _pair(t, at + 1);
  if ((sign == 0x2B || sign == 0x2D) && hours >= 0) {
    at += 3;
    if (at < t.length && t.codeUnitAt(at) == 0x3A) at++;
    final mins = _pair(t, at);
    offset = (hours * 3600 + (mins < 0 ? 0 : mins) * 60) * (sign == 0x2D ? -1 : 1);
  }
  return utc.millisecondsSinceEpoch ~/ 1000 - offset;
}

(int?, int?) parseXmltvNs(String? v) {
  if (v == null) return (null, null);
  final p = v.replaceAll(' ', '').split('.');
  if (p.length < 2) return (null, null);
  int? part(String s) => int.tryParse(s.split('/').first);
  final s = part(p[0]);
  final e = part(p[1]);
  return (s == null ? null : s + 1, e == null ? null : e + 1);
}

// More than any one tag or text could need, so a file with no markup stops here.
const _longestPiece = 16 * 1024 * 1024;

/// Streams a guide file so a large one never has to fit in memory at once.
/// Written by hand for speed: guides run to hundreds of megabytes, and only a
/// few of the things XML allows ever appear in one.
Future<void> parseXmltv(
  Stream<String> text, {
  required void Function(XmltvChannel) onChannel,
  required void Function(XmltvProgramme) onProgramme,
}) async {
  final reader = _Reader(onChannel, onProgramme);
  var rest = '';
  await for (final chunk in text) {
    final s = rest.isEmpty ? chunk : '$rest$chunk';
    rest = s.substring(reader.read(s));
    if (rest.length > _longestPiece) throw const FormatException('Not a guide');
  }
  if (rest.trim().isNotEmpty) throw const FormatException('The guide stops part way');
}

final _entity = RegExp(r'&(#[0-9]+|#[xX][0-9a-fA-F]+|lt|gt|amp|quot|apos);');

String _plain(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(_entity, (m) {
    final e = m[1]!;
    switch (e) {
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'amp':
        return '&';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
    }
    final code = e[1] == 'x' || e[1] == 'X' ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
    return code == null || code == 0 || code > 0x10FFFF ? m[0]! : String.fromCharCode(code);
  });
}

class _Reader {
  _Reader(this.onChannel, this.onProgramme);
  final void Function(XmltvChannel) onChannel;
  final void Function(XmltvProgramme) onProgramme;

  String? chanId;
  var names = <String>[];
  String? chanIcon;

  Map<String, String>? prog;
  String? element;
  String? elementSystem;
  final buf = StringBuffer();
  var flags = <String>{};
  String? episodeNs;
  String? episodeOn;
  String? inRating;

  /// Reads all it can of [s] and returns where it stopped, which is the start of
  /// a piece that has not finished arriving.
  int read(String s) {
    final end = s.length;
    var at = 0;
    while (at < end) {
      final lt = s.indexOf('<', at);
      if (lt < 0) return at;
      if (lt > at && element != null) buf.write(_plain(s.substring(at, lt)));
      at = lt;
      if (lt + 1 >= end) return at;
      final next = s.codeUnitAt(lt + 1);
      if (next == 0x2F) {
        final gt = s.indexOf('>', lt + 2);
        if (gt < 0) return at;
        _close(s.substring(lt + 2, gt).trim());
        at = gt + 1;
      } else if (next == 0x3F) {
        final stop = s.indexOf('?>', lt + 2);
        if (stop < 0) return at;
        at = stop + 2;
      } else if (next == 0x21) {
        if (end - lt < 9) return at;
        if (s.startsWith('<!--', lt)) {
          final stop = s.indexOf('-->', lt + 4);
          if (stop < 0) return at;
          at = stop + 3;
        } else if (s.startsWith('<![CDATA[', lt)) {
          final stop = s.indexOf(']]>', lt + 9);
          if (stop < 0) return at;
          if (element != null) buf.write(s.substring(lt + 9, stop));
          at = stop + 3;
        } else {
          final gt = s.indexOf('>', lt + 2);
          final inner = s.indexOf('[', lt + 2);
          final stop = gt < 0 ? -1 : (inner >= 0 && inner < gt ? s.indexOf(']>', inner) : gt);
          if (stop < 0) return at;
          at = stop + (stop == gt ? 1 : 2);
        }
      } else {
        var i = lt + 1;
        var quote = 0;
        var nameEnd = -1;
        for (; i < end; i++) {
          final c = s.codeUnitAt(i);
          if (quote != 0) {
            if (c == quote) quote = 0;
          } else if (c == 0x22 || c == 0x27) {
            quote = c;
          } else if (c == 0x3E) {
            break;
          } else if (nameEnd < 0 && (c == 0x20 || c == 0x2F || c == 0x09 || c == 0x0A || c == 0x0D)) {
            nameEnd = i;
          }
        }
        if (i >= end) return at;
        final closing = s.codeUnitAt(i - 1) == 0x2F;
        _open(s.substring(lt + 1, nameEnd < 0 ? i : nameEnd), s, nameEnd < 0 ? i : nameEnd, closing ? i - 1 : i, closing);
        at = i + 1;
      }
    }
    return at;
  }

  final _keys = <String>[];
  final _values = <String>[];

  void _attrs(String s, int from, int to) {
    _keys.clear();
    _values.clear();
    var i = from;
    while (i < to) {
      final eq = s.indexOf('=', i);
      if (eq < 0 || eq >= to) return;
      var q = eq + 1;
      while (q < to && s.codeUnitAt(q) != 0x22 && s.codeUnitAt(q) != 0x27) {
        q++;
      }
      if (q >= to) return;
      final stop = s.indexOf(s[q], q + 1);
      if (stop < 0 || stop >= to) return;
      _keys.add(s.substring(i, eq).trim());
      _values.add(_plain(s.substring(q + 1, stop)));
      i = stop + 1;
    }
  }

  String? _attr(String name) {
    for (var i = 0; i < _keys.length; i++) {
      if (_keys[i] == name) return _values[i];
    }
    return null;
  }

  void _open(String name, String s, int from, int to, bool closing) {
    final known = name == 'channel' || name == 'programme' || name == 'icon' || name == 'episode-num';
    if (known) {
      _attrs(s, from, to);
    } else {
      _keys.clear();
      _values.clear();
    }
    if (name == 'channel') {
      chanId = _attr('id');
      names = [];
      chanIcon = null;
    } else if (name == 'programme') {
      final p = prog = {'channel': _attr('channel') ?? '', 'start': _attr('start') ?? '', 'stop': _attr('stop') ?? ''};
      final cid = _attr('catchup-id');
      if (cid != null) p['catchup'] = cid;
      flags = {};
      episodeNs = null;
      episodeOn = null;
    } else if (name == 'icon') {
      final src = _attr('src');
      if (prog != null) {
        prog!['icon'] ??= src ?? '';
      } else if (chanId != null) {
        chanIcon ??= src;
      }
    } else if (name == 'new' || name == 'live' || name == 'previously-shown' || name == 'premiere') {
      flags.add(name);
    } else if (name == 'rating' || name == 'star-rating') {
      inRating = name;
    } else {
      element = name;
      elementSystem = _attr('system');
      buf.clear();
    }
    if (closing) element = null;
  }

  void _close(String name) {
    if (name == 'channel' && chanId != null) {
      onChannel(XmltvChannel(chanId!, names, chanIcon));
      chanId = null;
    } else if (name == 'programme' && prog != null) {
      final p = prog!;
      final start = parseXmltvTime(p['start']);
      final stop = parseXmltvTime(p['stop']);
      final title = p['title'];
      if (start != null && stop != null && title != null && stop > start) {
        final (season, episode) = parseXmltvNs(episodeNs);
        onProgramme(
          XmltvProgramme(
            channel: p['channel']!,
            start: start,
            stop: stop,
            title: title,
            subTitle: p['sub-title'],
            description: p['desc'],
            category: p['category'],
            icon: (p['icon']?.isEmpty ?? true) ? null : p['icon'],
            season: season,
            episode: episode,
            episodeRaw: episodeOn ?? episodeNs,
            year: int.tryParse((p['date'] ?? '').padRight(4).substring(0, 4)),
            rating: p['rating'],
            starRating: p['star-rating'],
            isNew: flags.contains('new'),
            isLive: flags.contains('live'),
            isRepeat: flags.contains('previously-shown'),
            isPremiere: flags.contains('premiere'),
            catchupId: p['catchup'],
          ),
        );
      }
      prog = null;
    } else if (name == 'rating' || name == 'star-rating') {
      inRating = null;
    } else if (name == element) {
      final value = buf.toString().trim();
      if (name == 'display-name' && chanId != null) {
        names.add(value);
      } else if (prog != null && value.isNotEmpty) {
        if (name == 'episode-num') {
          if (elementSystem == 'xmltv_ns') {
            episodeNs = value;
          } else {
            episodeOn = value;
          }
        } else if (name == 'value' && inRating != null) {
          prog![inRating!] ??= value;
        } else {
          prog![name] ??= value;
        }
      }
      element = null;
    }
  }
}
