// Starts a built Vesper as the Movies & Shows pop-out window (ADR 0017) and
// plays a public test video in it, to check the window and its pipe by hand.
// It prints every message the window sends back. The video is fixed, on
// purpose: a real stream link holds a debrid key, and never goes on a command line.
//
//   dart run tool/popout_check.dart [path to vesper.exe] [seconds] [mute] [close]
//
// With no path it uses the profile build. After the seconds have passed it
// sends mute if asked, then close if asked, or else closes the window's
// input, which the window takes as the main Vesper having gone.
import 'dart:convert';
import 'dart:io';

const _video = 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';
const _profileBuild = r'build\windows\x64\runner\Profile\vesper.exe';

Future<void> main(List<String> args) async {
  final exe = args.where((a) => a.endsWith('.exe')).firstOrNull ?? _profileBuild;
  final seconds = args.map(int.tryParse).whereType<int>().firstOrNull ?? 20;
  final p = await Process.start(exe, const ['--popout']);
  stdout.writeln('Started the window, process ${p.pid}');
  p.stdout.transform(utf8.decoder).transform(const LineSplitter()).where((l) => l.startsWith('{')).listen((l) => stdout.writeln('${_now()} window says $l'));
  p.stderr.listen((_) {});
  final open = {'t': 'open', 'url': _video, 'title': 'Big Buck Bunny', 'line': 'Pop-out check', 'from': 5000, 'vol': 30, 'unmuted': 30, 'subOff': true};
  p.stdin.writeln(jsonEncode(open));
  stdout.writeln('${_now()} sent open');
  var ended = false;
  final done = p.exitCode.then((c) {
    ended = true;
    stdout.writeln('${_now()} the window ended, code $c');
    return c;
  });
  await Future.any([Future<void>.delayed(Duration(seconds: seconds)), done]);
  if (ended) return;
  if (args.contains('mute')) {
    p.stdin.writeln(jsonEncode({'t': 'mute'}));
    stdout.writeln('${_now()} sent mute');
    await Future<void>.delayed(const Duration(seconds: 3));
  }
  if (args.contains('close')) {
    p.stdin.writeln(jsonEncode({'t': 'close'}));
    stdout.writeln('${_now()} sent close');
  } else {
    await p.stdin.close();
    stdout.writeln('${_now()} closed its input');
  }
  await done.timeout(
    const Duration(seconds: 10),
    onTimeout: () {
      stdout.writeln('It did not end within 10 seconds, so it was stopped');
      p.kill();
      return -1;
    },
  );
}

String _now() => DateTime.now().toIso8601String().substring(11, 23);
