import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'data/capture_data.dart';
import 'db.dart';
import 'log.dart';
import 'store.dart';

/// How Windows starts Vesper to record: no window, and it closes when done.
const recordFlag = '--record';

/// The one Windows task, always set for the next recording.
const wakeTaskName = 'Vesper recordings';

/// Seconds before a recording opens that Windows starts Vesper, to load and connect.
const wakeLeadS = 90;

/// A background copy stays for a recording beginning within this, rather than
/// closing and being woken again a moment later.
const stayForS = 10 * 60;

String _x(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _local(DateTime t) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// The task, as Windows' Task Scheduler reads it. It runs as the person, only
/// while they are signed in, wakes the PC from sleep, and runs late when the PC
/// was off at the time, so a recording still on air is caught partway.
String wakeTaskXml({required DateTime at, required String exe, required String user}) => '''<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Starts Vesper in the background for a recording you scheduled. Vesper closes again when it is done, and removes this when nothing is left to record.</Description>
  </RegistrationInfo>
  <Triggers>
    <TimeTrigger>
      <StartBoundary>${_local(at)}</StartBoundary>
      <Enabled>true</Enabled>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>${_x(user)}</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <WakeToRun>true</WakeToRun>
    <ExecutionTimeLimit>PT12H</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>${_x(exe)}</Command>
      <Arguments>$recordFlag</Arguments>
      <WorkingDirectory>${_x(p.dirname(exe))}</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
''';

/// Task Scheduler wants its XML as UTF-16 with a byte order mark.
Uint8List _utf16(String s) {
  final out = BytesBuilder()..add([0xFF, 0xFE]);
  for (final u in s.codeUnits) {
    out.add([u & 0xFF, u >> 8]);
  }
  return out.toBytes();
}

/// Sets the Windows task for the recording that opens at [opensAt], or removes
/// it when none is left. Off Windows, or for a time already past, it does
/// nothing: an open Vesper records what is due. Never throws.
Future<void> syncWakeTask(int? opensAt, {int Function()? clock, String name = wakeTaskName, String? exe}) async {
  if (!Platform.isWindows) return;
  try {
    if (opensAt == null) {
      final r = await Process.run('schtasks', ['/Delete', '/TN', name, '/F']);
      if (r.exitCode == 0) vlog.info('recording', 'Nothing left to record, so the Windows task is gone');
      return;
    }
    final wake = opensAt - wakeLeadS;
    if (wake <= (clock ?? nowS)()) return;
    final env = Platform.environment;
    final xml = wakeTaskXml(at: DateTime.fromMillisecondsSinceEpoch(wake * 1000), exe: exe ?? Platform.resolvedExecutable, user: '${env['USERDOMAIN'] ?? ''}\\${env['USERNAME'] ?? ''}');
    final file = File(p.join(Directory.systemTemp.path, 'vesper-wake-$pid.xml'));
    await file.writeAsBytes(_utf16(xml));
    try {
      final r = await Process.run('schtasks', ['/Create', '/TN', name, '/XML', file.path, '/F']);
      vlog.info('recording', r.exitCode == 0 ? 'Windows will start Vesper for the next recording' : 'Windows did not take the task for the next recording (code ${r.exitCode})');
    } finally {
      await file.delete().catchError((Object _) => file);
    }
  } catch (e) {
    vlog.info('recording', 'Could not set the Windows task: ${e.runtimeType}');
  }
}

/// Whether a background copy should stay: something is recording, or the next
/// recording begins soon enough to wait for.
bool shouldStayToRecord({required int running, required int? next, required int now}) => running > 0 || (next != null && next - now <= stayForS);

/// Vesper started by Windows to record, with no window. It records what is due,
/// stays while another is about to begin, then sets the task for the next one
/// and closes. If an open Vesper already records, this one gives it a minute to
/// close and then leaves.
Future<void> recordInBackground(Store store) async {
  vlog.info('recording', 'Started in the background to record');
  final sch = CaptureScheduler(store, onNext: syncWakeTask)..start();
  var waited = 0;
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 15));
    waited += 15;
    if (!sch.holding) {
      if (waited >= 60) break;
      continue;
    }
    if (!shouldStayToRecord(running: sch.running, next: nextCaptureOpensAt(store), now: nowS())) break;
  }
  final held = sch.holding;
  await sch.stop();
  if (held) await syncWakeTask(nextCaptureOpensAt(store));
  vlog.info('recording', 'Background recording finished, closing');
  exit(0);
}

/// Called as the window closes. Something recording, or about to, carries on
/// in a background copy, which takes the lock once this copy lets go. Later
/// recordings are left to the Windows task.
Future<void> handOffRecordings(Store store) async {
  if (!Platform.isWindows) return;
  final sch = captureScheduler;
  final running = sch?.running ?? 0;
  if (!shouldStayToRecord(running: running, next: nextCaptureOpensAt(store), now: nowS())) return;
  try {
    await Process.start(Platform.resolvedExecutable, [recordFlag], mode: ProcessStartMode.detached);
    vlog.info('recording', 'Handing the recording to a background copy');
    await sch?.handOver();
  } catch (e) {
    vlog.info('recording', 'Could not hand the recording on: ${e.runtimeType}');
  }
}
