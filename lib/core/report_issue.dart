/// A problem report as a new public issue on GitHub, filled in for the person to look over and send with their own
/// account (the owner, 2026-12-25). The phone and the PC share this file (`report_issue.dart` in each); the TV's is
/// `PublicReport.java`.
library;

const reportIssues = 'https://github.com/Faker-SD/lumen-tv/issues';

final _link = RegExp(r'''\b[a-z][a-z0-9+.-]{1,20}://[^\s"'<>]+''', caseSensitive: false);
final _mail = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)*');
final _path = RegExp(r'/(live|movie|series|timeshift)/[^/\s]+/[^/\s]+(?:/\S*)?', caseSensitive: false);
final _secret = RegExp(
    r'''\b([\w-]*(?:pass(?:word|wd)?|pwd|user(?:name)?|token|secret|api[_-]?key|key|auth(?:orization)?|mac|pin))("?\s*[=:]\s*"?)((?:bearer|basic)\s+)?[^\s&",;)}]+''',
    caseSensitive: false);
final _ip6 = RegExp(r'(?<![\w:])(?:[0-9a-f]{0,4}:){3,}[0-9a-f]{0,4}(?![\w:])', caseSensitive: false);
final _ip4 = RegExp(r'(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?::\d{2,5})?(?![\d.]*\d)');
final _name = RegExp(r'(?<![\w./$-])(?:[a-z0-9_-]+\.)+([a-z]{2,18})(?![\w-]|\.\w)(?::\d{2,5})?', caseSensitive: false);
final _code = RegExp(r'(?<![\w.])(?=[A-Za-z_-]*\d)(?=[\d_-]*[A-Za-z])[A-Za-z0-9_-]{20,}(?![\w.])');
final _trace = RegExp(r'^\s*#\d+\s');
final _home = RegExp(r'([A-Za-z]:\\Users\\|/home/|/Users/)[^\\/\s]+');

/// Ends that are a file of the program's own, not a server.
const _files = {'dart', 'dll', 'exe', 'db', 'log', 'json', 'so', 'cc', 'cpp'};

/// [text] with nothing in it that says where its owner's lists and accounts are: links, logins, servers, e-mails, keys.
String cleanReport(String text) => text
    .replaceAll(_link, '(link)')
    .replaceAll(_mail, '(e-mail)')
    .replaceAllMapped(_path, (m) => '/${m[1]}/…')
    .replaceAllMapped(_secret, (m) => '${m[1]}=…')
    .replaceAll(_ip6, '(address)')
    .replaceAll(_ip4, '(address)')
    .split('\n')
    // a line of the trace ("#0 Player.open (package:…)") is the program's own code
    .map((l) => _trace.hasMatch(l) ? l : l.replaceAllMapped(_name, (m) => _files.contains(m[1]!.toLowerCase()) ? m[0]! : '(server)'))
    .join('\n')
    .replaceAll(_code, '(code)')
    .replaceAllMapped(_home, (m) => '${m[1]}(you)');

/// GitHub turns away an address much past 8,000 letters, and its sign-in page carries this one inside another.
const reportMost = 5000;

/// A report's title and body: what [said] of it, the [about] lines, then [parts] (newest first), the oldest left out
/// past [most] letters. The account's server takes 60,000 (`tools/server/reports.sql`).
({String title, String body}) reportWords({required String version, String said = '', required String about, required List<String> parts, int most = 50000}) {
  String fence(String s) => cleanReport(s).replaceAll('```', "'''").trim();
  var words = cleanReport(said.trim());
  if (words.runes.length > 600) words = '${String.fromCharCodes(words.runes.take(600))}…';
  final first = words.split('\n').first;
  String made(int kept) => [
        if (words.isNotEmpty) '$words\n',
        '```',
        fence(about),
        for (final p in parts.take(kept)) '\n${fence(p)}',
        '```',
        if (kept < parts.length) '\n${parts.length - kept} older left out.',
      ].join('\n');
  var n = parts.length;
  while (n > 0 && made(n).length > most) {
    n--;
  }
  return (title: '${first.isEmpty ? 'a problem' : String.fromCharCodes(first.runes.take(70))} (Lumen $version)', body: made(n));
}

/// The new issue's address: what [said] of it, the [about] lines, then as many of [parts] (newest first) as fit.
Uri reportIssue({required String app, required String version, String said = '', required String about, required List<String> parts}) {
  for (var n = parts.length; ; n--) {
    final w = reportWords(version: version, said: said, about: about, parts: parts.take(n).toList());
    final left = parts.length - n;
    final u = Uri.parse('$reportIssues/new?title=${Uri.encodeComponent('$app report: ${w.title}')}&body=${Uri.encodeComponent('${w.body}${left > 0 ? '\n\n$left older left out.' : ''}')}');
    if (n == 0 || u.toString().length <= reportMost) return u;
  }
}
