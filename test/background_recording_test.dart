import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/background_recording.dart';

void main() {
  test('a background copy stays while recording or with one about to begin, and leaves otherwise', () {
    expect(shouldStayToRecord(running: 1, next: null, now: 0), isTrue);
    expect(shouldStayToRecord(running: 0, next: 300, now: 0), isTrue, reason: 'five minutes off: not worth closing and waking again');
    expect(shouldStayToRecord(running: 0, next: stayForS + 1, now: 0), isFalse, reason: 'the Windows task wakes it for that one');
    expect(shouldStayToRecord(running: 0, next: null, now: 0), isFalse);
  });

  test('the Windows task starts Vesper hidden to record, wakes the PC, and runs late after a power cut', () {
    final xml = wakeTaskXml(at: DateTime(2026, 11, 3, 20, 58, 30), exe: r'C:\Users\a & b\AppData\Local\Programs\Vesper\vesper.exe', user: r'PC\a');
    expect(xml, contains('<StartBoundary>2026-11-03T20:58:30</StartBoundary>'));
    expect(xml, contains('<Arguments>--record</Arguments>'));
    expect(xml, contains('<WakeToRun>true</WakeToRun>'));
    expect(xml, contains('<StartWhenAvailable>true</StartWhenAvailable>'));
    expect(xml, contains('<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>'));
    expect(xml, contains('<RunLevel>LeastPrivilege</RunLevel>'), reason: 'never as an administrator');
    expect(xml, contains(r'<Command>C:\Users\a &amp; b\AppData\Local\Programs\Vesper\vesper.exe</Command>'), reason: 'a path with & in it stays valid XML');
  });
}
