# Runbook

How to build, check and recover Vesper.

## Everyday commands

Flutter is at `C:\Users\benbn\flutter\bin\flutter.bat` on the Windows PC.

```bash
flutter analyze
```

```bash
flutter test
```

```powershell
. tool\tmdb-define.ps1
flutter build windows --profile --no-tree-shake-icons @TmdbDefine
```

The build lands at `build\windows\x64\runner\Profile\vesper.exe`. Use it rather than a debug build, which caused freezes of up to 337 ms. Without `--no-tree-shake-icons`, some icons are blank. A running Vesper keeps its old code until it is restarted.

### The built-in TMDB key

Vesper Catalog, the lists and details every Movies & Shows profile starts with, needs a TMDB v3 key. It is built into Vesper with `--dart-define=VESPER_TMDB=<key>`, and read in code as `tmdbBuiltInKey` in `lib/core/sources/tmdb.dart`.

- The key lives only in `D:\Vesper\certificates\tmdb-key.txt`, one line. Never copy it into the repo, a doc, a test or the chat.
- `tool\tmdb-define.ps1` reads that file and sets `$TmdbDefine` without printing it. `tool\release.ps1` and `windows\installer\build-installer.ps1` already use it, and any other `flutter build` or `flutter run` takes `@TmdbDefine` the same way. On the Mac, set `VESPER_TMDB_FILE` to the file's path there.
- With no file, the build has no built-in key. Vesper Catalog then uses a key the person saved under Settings, Movie details, and without one it is not offered, and new profiles start with Cinemeta as before.
- The key is hidden from every log line. Tests never use it: they hand in a made-up key and a fake web client.

## Trying Movies & Shows without an account

A pretend addon with made-up titles runs on this PC:

```bash
dart run tool/fake_addon.dart
```

Then paste `http://127.0.0.1:7171/manifest.json` on the Addons page in Movies & Shows. Never test with a real addon link: it can hold a debrid key.

## Benchmarks

```bash
flutter test test/bench/import_bench.dart --plain-name bench
```

This imports a fake account the size of a very large real one and prints each stage. `screens_bench.dart` does the same, then times entering and rebuilding every main screen. Both run in the debug runtime, so the release build is faster, and the numbers are for comparing before and after. Files named `*_bench.dart` are skipped by a normal test run. `test/library_speed_test.dart` can miss its limit by a little when the whole suite runs at once. If it fails, run it alone before believing it, then run the whole suite again before committing.

## Where things live on Windows

Everything of Vesper's on the Windows PC is in `D:\Vesper`, moved there from C on 2026-11-02:

| Folder | What |
|---|---|
| `vesper-player` | This repo |
| `old-prototype` | The first prototype, which stays private and is never pushed (see CLAUDE.md, rule 1) |
| `share` | Installers and the PC project zip to hand to friends |
| `design` | The logo canvas, the scripts that draw the icons and banners, and their previews |
| `certificates` | The Samsung certificate (`SamsungCertificate`), the owner's copy of it (`Vespercertbakcup`) and a copy of the Android release key. Keep another copy off this PC |
| `tools\flutter-tizen` | flutter-tizen, which the Samsung build scripts find here |

The Tizen SDK stays in `D:\tizen-sdk`, with its data in `D:\tizen-sdk-data`, and its certificate profile points at `D:\Vesper\certificates`. What the app itself keeps:

| What | Where |
|---|---|
| Database | `%APPDATA%\com.vesperplayer\vesper\vesper.db` |
| Profiles | `%APPDATA%\com.vesperplayer\vesper\profiles\` |
| Log | `%APPDATA%\com.vesperplayer\vesper\logs\vesper.log` |
| Passwords | `%APPDATA%\com.vesperplayer\vesper\flutter_secure_storage.dat`, encrypted with the person's Windows key |

Windows builds that folder's name from `CompanyName` and `ProductName` in `windows/runner/Runner.rc`, for the data and the passwords alike. **Never change either one.** 0.1.1 to 0.1.10 had both as "Vesper", which opened everyone's Vesper on an empty `%APPDATA%\Vesper\Vesper`. From 0.1.11, a copy whose data is only there has it moved back at launch (`lib/core/data_folder.dart`); where both folders hold a database, the original is used and `%APPDATA%\Vesper\Vesper` is left as it was, safe to delete once nothing in it is wanted. A test fails if either name changes.

**A Vesper started from Claude's terminal is not the owner's Vesper.** The Claude desktop app is a Windows package, so anything it starts (`flutter run`, an installer, and every update that copy runs) keeps its `%APPDATA%` in `%LOCALAPPDATA%\Packages\Claude_…\LocalCache\Roaming` instead, and a listing from that terminal shows those files as if they were the real ones. On 2026-11-03 the owner's whole library and teams turned out to be only there, while the Vesper they open from the Start menu had none of it. Let the owner open Vesper themselves; to see the real folder from that terminal, run the command through `Invoke-CimMethod Win32_Process Create`.

## Reading the log

The log rolls at 1 MB and keeps three old files. It never holds an address or password, so it is safe to read. Useful lines:

- `import: Started`, `Finished`, or `Failed` with the reason
- `player: The stream stalled`: nothing moved for 12 seconds
- `player: Paused to buffer for N ms, gap G. Arriving at X Mbps, video needs Y Mbps`
- `popout: Started the pop-out window`, `Sent open`, `Heard closed` and the like: the Movies & Shows pop-out window on Windows, by message type only
- `popout: The pop-out window ended, code N`: it closed. 0 is a normal close

## Diagnosing buffering

Read the pause lines. If arriving is at or below what the video needs, delivery is the cause: the provider, the route or a VPN. If arriving is well above it, look at the player. Live streams hold 2 seconds first, and each gap doubles that up to 8. Compare one channel on two networks to separate the provider from the local connection. The Stream info panel shows hardware decoding and dropped frames.

## A pop-out window that does not open (Windows)

On a Windows PC, Pop out in Movies & Shows starts a second `vesper.exe --popout` (ADR 0017). If no window appears:

1. Read the log. `popout: The pop-out window would not start` means Windows refused to start the exe; the small window inside Vesper takes over then. No `Started` line at all means the press never got there: the stream had not started, or had failed.
2. `Started` and `Sent open` with a quick `ended, code` after them means the second Vesper closed at once. Close Vesper, then run `dart run tool/popout_check.dart` from the project folder: it starts the profile build as the window, plays a public test video, and prints what the window says back. A window that shows and plays there points at the stream, not the window.
3. A window that opens but stays dark: the stream itself would not play there. The window reports `failed`, and Vesper tries the next stream once, then closes it.
4. A window that opens off screen: its last place is kept as the pref `popout.window` (`x,y,width,height`). Delete that row from the pref table, and the next one opens at the bottom right.
5. Task Manager shows the window as a second Vesper. Ending it is safe: the main Vesper keeps the last place it reported.

The window keeps no log of its own, on purpose: anything it could write might quote the stream's link.

## Common problems

| Symptom | Likely cause |
|---|---|
| Blank icons | Built without `--no-tree-shake-icons` |
| Build cannot replace a file | Vesper is open and holding it. Ask the owner to close it |
| Tests fail on old wording | Update the test if the wording change was meant |
| Text overflows only in tests | The test font is wide. `resize_test.dart` loads the real one |
| Inline `node -e` with `${` breaks | Shell quoting. Use a script file |
| After moving the project, `pub get` says a default plugin "does not exist" and builds fail | The move followed the junctions in `windows/flutter/ephemeral/.plugin_symlinks` and emptied those packages in `%LOCALAPPDATA%\Pub\Cache`. Remove the package folders there that have no `pubspec.yaml`, then `flutter pub get`. To move safely, delete every `*/flutter/ephemeral` folder first and use `robocopy /XJ` |

## Two machines

GitHub is the sync between the Windows PC and the MacBook, and each machine keeps its own memory. The code is in the private repo `Anarr9/vesper-player`, on `wip/first-build`. This PC's default GitHub account is a different one, so pushing needs the Anarr9 sign-in: `GH_TOKEN` set from `gh auth token --user Anarr9`, with `gh auth git-credential` as the credential helper. Pull and read the latest handoff at the start of a session, and commit, push and add a handoff at the end. Never push `main` or `preview/launch-prep` without the owner's OK. The old prototype in `D:\Vesper\old-prototype` is never pushed.

## Disaster recovery

| Lost | Effect | Recovery |
|---|---|---|
| Database | Library, guide and personal data | Add the source again and restore a backup |
| Keystore entry | The source asks for its password | Enter it again |
| The PC | Local changes not yet pushed | Clone `Anarr9/vesper-player`, then add the source again and restore a backup |
| ESPN feed changes | Sports stops, and the rest keeps working | Update `brain/scoreboard.dart` |
| A provider ends | That source stops | Other sources are unaffected |

## Release

Friends get Vesper from the public repo `Anarr9/vesper-releases`, which holds only finished builds and `latest.json`, never code. Every copy of Vesper reads `releases/latest/download/latest.json` there when it opens and every hour while open (`lib/core/updates.dart`), and offers a newer version at once. On Windows one press downloads the installer, checks its SHA-256 against the file, runs it silently and reopens Vesper. On Android the system installer asks the person to confirm, and the first time to allow Vesper to install apps. A Samsung TV is told an update exists and is updated from a computer as before.

To publish:

1. Raise `version` in `pubspec.yaml` (both parts, so Android's version code goes up) and `vesperVersion` in `settings_data.dart`. Add a `releaseNotes` entry if the change deserves the What's new card.
2. Commit, with the tests passing.
3. Run `tool\release.ps1 -Notes "What changed, in a sentence or two."`

The script refuses uncommitted code, a version already published, and an APK not signed with Vesper's release key (see [TV.md](TV.md), Signing). It builds the installer and the APK, writes `latest.json` with each file's link, SHA-256 and size, and publishes all three as release `v<version>`. Download links that always give the newest build:

- `https://github.com/Anarr9/vesper-releases/releases/latest/download/Vesper-Setup.exe`
- `https://github.com/Anarr9/vesper-releases/releases/latest/download/Vesper.apk` (also what to type into Downloader)

**An update never costs anyone their setup.** The Windows installer writes only the program folder; sources, settings, profiles and passwords are in `%APPDATA%\com.vesperplayer\vesper`, which it never touches, and whose name must never change (see Where things live). On Android an update signed with the same release key keeps the app's data, and `release.ps1` refuses any other key. On top of that, just before installing, Vesper saves a whole copy of the database and every profile to `backups\before-updates\to-<version>` (the newest two are kept), and if that copy fails the update stops with nothing changed. To go back to a copy: close Vesper, then put its `vesper.db` and `profiles` folder in place of the ones in `%APPDATA%\com.vesperplayer\vesper`.

## Recordings while Vesper is closed (Windows)

A recording runs in whichever copy of Vesper holds `recording.lock` in the support folder; Windows releases the lock when that copy closes, however it closes. While open, Vesper keeps one Windows task, **Vesper recordings**, set to start `vesper.exe --record` 90 seconds before the next scheduled recording (`lib/core/background_recording.dart`). It runs as the person, only while they are signed in, wakes the PC from sleep, and runs late if the PC was off. Started that way, Vesper never draws a window: it records what is due, stays while another starts within ten minutes, moves the task to the next recording or deletes it, and exits. Closing the window mid-recording starts such a copy first and hands the recording over; it carries on in the same file after a gap of a few seconds. The uninstaller deletes the task. To see it: `schtasks /Query /TN "Vesper recordings" /V`. A PC that is shut down, or signed out, records nothing. Android TV and Samsung record only while open.

If someone's copy doesn't show an update by itself, **Settings** has **Check for updates** right where it opens, and in About. It says whether they are on the newest version or the update page could not be reached, and if there is one it brings the line back at the top, even after its ✕.

To try an update before publishing, build with `--dart-define=vesper.pretend_version=0.1.0`, so the build believes it is older and offers the latest release. A copy from before 0.1.1 has no updater and has to be installed over by hand once.
