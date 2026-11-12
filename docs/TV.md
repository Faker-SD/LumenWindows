# Vesper on a TV

Vesper runs on Android TV, Google TV and Fire TV, and is used with a remote alone. Remotes that have them can use Last or Recall, CC, Audio, Record and Zoom in the player, and a box with no speech service, such as a Fire TV, shows no mic. Samsung and LG TVs are not Android and need their own build, see [ADR 0011](adr/0011-samsung-and-lg.md). There is no phone build, so `isTv` in `lib/core/device.dart` is true on any Android target. On Windows, `VESPER_TV=1` turns the same mode on, which lets you try it with arrow keys, Enter and Escape:

```powershell
$env:VESPER_TV = '1'; flutter run -d windows
```

It builds and runs on Android TV and Google TV emulators, including a 285,000-item account on a 2 GB emulator. **It has not run on a real box yet, and video has not been seen on Android.** See [What has been checked](#what-has-been-checked).

## The android folder, rebuilt 2026-11-11

The first `android` folder never reached GitHub, so it was made again from these notes: Flutter's own template, then Vesper's TV manifest (Leanback launcher, banner, cleartext, landscape, the off-until-asked home entry), signing from `android/key.properties` with the debug key as a loud fallback, and the native side of the three channels Vesper calls: `MainActivity.kt` (`vesper/update`, `vesper/voice`, spoken searches and the search key), `Updates.kt`, `TvBox.kt` (`vesper/box`) and `WakeWatch.kt` (Start with the TV, with `BootWatch`). The banner, launcher icons and start-up mark are drawn from the logo's own curves, as `tool/brand/make-banner.ps1` draws them.

**It was written where Android's build tools can't be downloaded, so it had not been compiled when it was committed.** The first `flutter build apk` on the owner's PC is its first compile; any Kotlin or Gradle error there is this folder's, not Vesper's Dart.

## Putting it on your box

The two APKs are in `build\app\outputs\flutter-apk\`. For a Xiaomi box or a Walmart onn box, use `app-armeabi-v7a-release.apk`. These boxes often run a 32-bit system even on a 64-bit chip, and this one runs on both.

1. On the box, open Settings, System, About, and press OK on **Android TV OS build** seven times. That turns on developer mode.
2. In Settings, System, Developer options, turn on **USB debugging**. On a Google TV box, Wireless debugging may be offered instead, see [Connect and install](#connect-and-install).
3. Find the box's address under Settings, Network.
4. On the PC, with the box on the same network, run the commands below with your box's address.

```powershell
& 'D:\Android\Sdk\platform-tools\adb.exe' connect 192.168.1.50:5555
& 'D:\Android\Sdk\platform-tools\adb.exe' install -r build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk
```

5. The TV asks to allow the connection the first time. Tick "always allow".
6. Vesper appears in the box's app row.

### Which box is which

| Box | Chip | Memory | What to expect |
|---|---|---|---|
| Xiaomi Mi Box S, 2nd gen | Quad Cortex-A55, Mali-G31 MP2 | 2 GB | A good target |
| Walmart onn 4K, 4K Pro | Mali-G31 MP2 | 2 GB or more | A good target |
| Walmart onn 4K Plus | Amlogic S905X5M, Mali-G310 | 2 GB | The strongest of these |
| Xiaomi Mi Box S, 1st gen | Quad Cortex-A53, Mali-450 | 2 GB | **The one to watch.** An old graphics chip on Android 8 or 9 |

These specs come from public listings, not from the boxes. Vesper's screens are drawn by Flutter's Impeller on OpenGL ES, which has not been tried on a Mali-450. If the first screen is blank or garbled on that box, that is the first thing to look at.

### First things to try on the box

1. **Does a channel show a picture?** This is the one thing no emulator could show. If there is sound but no picture, Vesper now says so. Then go to Settings, Playback, Video decoding, and try **Direct to screen**, then Safe mode, then Software.
2. **Does the mic work?** Press the search key on the remote, or Speak on the Search page.
3. **Does Ch + and - stay inside a list?** Open a channel from Starred.
4. **Is it fast enough?** Move through Home, Live and the Guide.

## What you need, once

1. Android Studio, or the Android command line tools. The SDK Manager needs these:

   ```
   sdkmanager "platforms;android-36" "build-tools;36.0.0" "platform-tools" "ndk;28.2.13676358" "cmake;3.22.1"
   ```

   The NDK and CMake are not optional: `sqlite3` and `jni` build native code. Those versions are the ones Flutter 3.47 asks for. If `flutter doctor` asks for others, follow it.

2. JDK 17 or newer. This PC has 17.

3. Tell Flutter where the SDK is and accept the licences:

   ```powershell
   flutter config --android-sdk C:\path\to\Android\Sdk
   flutter doctor --android-licenses
   flutter doctor
   ```

## Build

From the project folder. The first build downloads libmpv from GitHub, and sqlite, so it needs the internet and takes a while.

```powershell
flutter build apk --release --no-tree-shake-icons --split-per-abi --target-platform android-arm,android-arm64
```

This makes one APK per processor type in `build\app\outputs\flutter-apk\`:

| File | Use it for |
|---|---|
| `app-armeabi-v7a-release.apk`, 32 MB | Xiaomi, onn, **Fire TV sticks** and most cheap boxes. Many run a 32-bit system even on a 64-bit chip. |
| `app-arm64-v8a-release.apk`, 35 MB | Google TV Streamer, Chromecast with Google TV, NVIDIA Shield, most recent Android TV sets. |

If you are not sure, use `armeabi-v7a`. It runs on nearly everything, only a little slower on a 64-bit box. You can also build one APK that holds both, about twice the size:

```powershell
flutter build apk --release --no-tree-shake-icons --target-platform android-arm,android-arm64
```

The minimum is Android 7 (API 24), which is Fire OS 6 and newer. Fire OS 5 (the 2016 Stick and older) can't run it, because Flutter itself no longer supports it.

## Signing

Android installs an update only when it is signed with the same key as what it replaces. Otherwise the app has to be uninstalled first, which clears its sources, favorites and settings. So every APK given to anyone is signed with Vesper's one release key.

The key was made on 2026-11-02. It is two files, neither ever committed (`android/.gitignore` covers both):

- `android/vesper-release.jks`, the key itself. RSA 4096, alias `vesper`, valid to 2054.
- `android/key.properties`, which tells the build where the key is and holds its password.

Its certificate's SHA-256 is `26858d2895ac1b10e7a891ff4ef07de72c3c8041c7a4311c18b9d1eab053f1eb`. To check an APK:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\build-tools\<version>\apksigner.bat" verify --print-certs build\app\outputs\flutter-apk\app-release.apk
```

The signer should be `CN=Vesper, O=Vesper` with that SHA-256. `CN=Android Debug` means the key files are missing and the build fell back to that computer's own debug key, which must never go to anyone.

**On another computer:** copy both files into its `android` folder. Nothing else changes.

**Keep a backup** of both files off this PC, in a password manager or on a USB drive. A lost key cannot be made again: every install would need uninstalling once to move to a new one.

## Install with adb

Works on all of them, and is the best way to see logs.

### Turn on debugging

- **Android TV and Google TV:** Settings, System, About, then press OK on **Android TV OS build** seven times. Then Settings, System, Developer options, turn on **USB debugging**.
- **Fire TV:** Settings, My Fire TV, About, then press OK on the device name seven times. Then Settings, My Fire TV, Developer options, turn on **ADB debugging**.

Find the TV's address under its network settings. The PC must be on the same network.

### Connect and install

```powershell
adb connect 192.168.1.50:5555
adb devices
adb install -r build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk
```

The TV asks you to allow the connection the first time. Tick "always allow". `-r` keeps your data when updating. Google TV on Android 11 and newer may instead offer **Wireless debugging**, which shows a pairing code:

```powershell
adb pair 192.168.1.50:37123
adb connect 192.168.1.50:5555
```

Then start it from the TV's app row, or from the PC:

```powershell
adb shell monkey -p com.vesperplayer.vesper -c android.intent.category.LEANBACK_LAUNCHER 1
```

On Fire TV use `android.intent.category.LAUNCHER` in that line.

### Reading logs

```powershell
adb logcat -s flutter
```

Rule 3 holds here too: nothing in Vesper logs a stream URL, and mpv's own log is not switched on. Don't add one without redacting it.

## Install with Downloader

No PC needed once the APK is somewhere the TV can reach, such as your own web server or a share on your network. Use a link only you can reach, because the APK holds no account but it is still your build.

1. On Fire TV, install **Downloader** by AFTVnews from the Appstore. On Google TV it is on Google Play.
2. Turn on installing from it:
   - **Fire TV:** Settings, My Fire TV, Developer options, **Install unknown apps**, Downloader, on.
   - **Google TV:** Settings, Apps, Security and restrictions, **Unknown sources**, Downloader, on.
3. Open Downloader, enter the link to the APK, and let it download.
4. Press **Install**, then **Done**. Press **Delete** when it offers, to free the space.

Vesper shows up in the TV's app row, using `android/app/src/main/res/drawable-xhdpi/banner.png`. On a Fire TV, look under Your Apps and Channels, See All.

## Adding a source

Typing a long link with a remote is slow. **Add with your phone** in Add a source shows a QR code instead, when the phone is on the same network.

## The remote

| Key | Browsing | While watching |
|---|---|---|
| Arrows | Move | Up and Down change channel. Left and Right go back or forward 10 seconds, faster if held. With the controls up, they move across them. |
| OK | Press what is lit | Show the controls |
| Hold OK, or Menu | Channel menu. Or a note on screen, if there is one | Menu opens the More menu |
| Back | Close, go back, then the rail, then Home, then asks before leaving | Close the panel, hide the controls, then leave |
| Ch + and - | | Change channel, staying inside the list it was opened from, and wrapping at the ends |
| 0 to 9 | On Live, jump to a channel | Jump to a channel |
| Play, Pause, Rewind, Forward, Stop | | As named |
| Guide, Info | | Channels and guide, stream stats |
| Search | Opens Search and starts listening | |

A rail of places runs down the left (the owner's call, 2026-11-06, replacing the bar along the top), each place with its icon and its name under it (2026-11-08). It stays slim, so pages keep their room, and the page dims while focus is on the rail. Movies & Shows comes first, under the Vesper logo; Search, Settings, the profile and the clock sit at its foot. Left from a page's left edge reaches the rail, and Right comes back to the same spot. The rail changes page on OK, so crossing it loads nothing. On the Guide, Up from the top row reaches the toolbar, then the programme's Record, Remind and Star buttons; Left from there reaches the rail. Left and Right never pick a tile scrolled out of its list under a fixed header. On a PC, TV mode opens full screen; F leaves it.

Text boxes are passed over until you press OK, which opens the on-screen keyboard. Up, Down or Back leaves one again. PIN and name boxes open it straight away.

## What is different on a TV

- **Pop-out is off.** Leaving the player stops the stream. A floating window needs a mouse, and keeping a second picture alive under the browsing screens is too much for a low-end box. The setting is hidden.
- **Multi holds 4 tiles,** not 9. Each is a decoder, and most boxes have only two or three hardware ones.
- **Buffers are smaller.** The rewind buffer is memory. Standard is 96 MB on a TV against 256 MB on a PC, which is about 3 minutes rather than 4 and a half on an 8 Mbps stream. The numbers are all in `lib/core/device.dart` and `BufferSize` in `lib/core/engine.dart`.
- **No live blur and no superellipse clips.** Glass keeps its tint and rim. Big soft backdrops are left out. See `Glass0`, `Clip0`, `squircle()` and `Wash`.
- **No trailers and no Show in folder,** since there is no browser or folder view to hand them to. Recordings and backups stay in the app's own storage, under `Android/data/com.vesperplayer.vesper/files/Vesper`, which adb can reach and other apps can't. Uninstalling removes them.
- **Browse for a file is gone** from Add a source, since Android keeps apps out of other apps' folders.
- **The Guide has one toolbar line,** which scrolls with focus, and a shorter details panel, so channels keep the screen.
- **Rows run to the screen's edge** and fade under the bar, instead of stopping at the safe margin.
- **Direct to screen** is an extra choice under Video decoding. The chip's decoder writes straight to the screen, which uses the least power but has no fallback if a channel's format is not supported.

## Start with the TV, and the Home button

Settings, Interface, This box has two switches. Both are off at first, act only on an Android box, and are kept by the box (not Vesper's database), since it acts on them while Vesper is closed. The code is `TvBox.kt` and `WakeWatch.kt` on Android, `lib/core/tv_box.dart` and `screens/settings_box.dart` in Vesper.

- **Start Vesper with the TV.** Vesper opens when the box starts and when the TV wakes from sleep. A box mostly sleeps rather than switching off, and Android only tells a running app that the screen woke, so a quiet background service (`WakeWatch`, with a silent notification) stays running while this is on. Opening over the box's own home screen needs **Display over other apps**, which the setting's Allow key opens. If a box hides that screen, it can be granted with `adb shell appops set com.vesperplayer.vesper SYSTEM_ALERT_WINDOW allow`. Vesper waits 1.5 s after waking and 4 s after starting up, so the box's own screen comes up first (Tier 2, `WAKE_WAIT` and `BOOT_WAIT` in `WakeWatch.kt`).
- **Use Vesper as the home screen.** Turns on a home entry for Vesper (`.HomeScreen` in the manifest), off until then so no box ever asks unless the person chose it. An **Apps** place joins the rail while it is on, with the box's other apps and its own settings. What Home does then depends on the box, and the setting says which: a box that lets you choose asks once; Google TV (onn, Chromecast) and Android TV (Xiaomi) keep Home for their own screen, and the setting points to Button Mapper from the box's Play Store; Fire TV keeps Home, and Amazon blocks apps that change it. Vesper does not use the Accessibility trick some home screen apps use: it needs a sensitive permission, Google TV updates have broken it, and Amazon blocks it.

## Samsung TVs

Samsung TVs run Tizen, not Android, so they get their own build from the same code, made with [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen). Its Flutter is 3.47.5 with Dart 3.13.4, which is why `pubspec.yaml` asks for no newer Dart than that. The Samsung shell is in `tizen/`. See [ADR 0011](adr/0011-samsung-and-lg.md).

### Build

```powershell
.\tizen\build-tv.ps1
```

That makes `build\tizen\tpk\com.vesperplayer.vesper-0.1.0.tpk`, signed with the active certificate profile. It passes `--dart-define=vesper.tizen=true`, which is required: to Dart a Samsung TV looks like Linux, and the define is how Vesper knows to use the TV's player and the TV layout. Run the normal `flutter pub get` afterwards before building for Windows or Android, since the two Flutters share the project's package list.

**flutter-tizen needs one fix, which the build scripts apply.** It points native libraries at `/opt/usr/globalapps/<app>/lib`, but a Samsung TV installs apps under `/opt/usr/home/owner/apps_rw/<app>`, so Vesper could not open its own SQLite and stopped at start, seen on the emulator. `tizen/flutter-tizen-tv-paths.patch` changes that one line, and `tizen/flutter-tizen-check.ps1` applies it to the local flutter-tizen when it is missing, so a fresh clone or an upgrade gets it too. Worth reporting upstream.

### Setting it up, once

1. flutter-tizen: `git clone --depth 1 --branch 3.47.5-tizen.1.0.1 https://github.com/flutter-tizen/flutter-tizen.git` into `tools\flutter-tizen` beside the project folder (on this PC, `D:\Vesper\tools\flutter-tizen`), where the build scripts look first, then run `flutter-tizen doctor`, which downloads its own Flutter.
2. The Tizen SDK CLI installer, `web-cli_Tizen_SDK_10.0_windows-64.exe`, from **download.tizen.org** only. The copy on a Brazil mirror differed from it and was not used. It is unsigned, and asks for administrator rights it doesn't need when installed outside Program Files. On this PC: `--accept-license D:\tizen-sdk`, run with `__COMPAT_LAYER=RunAsInvoker`.
3. The packages `flutter-tizen doctor` asks for. The package manager in SDK 10.0 is unreliable on Windows: its own launcher broke while updating itself, and every install reported failure after doing most of the work. What worked:
   - Run it as `java -jar D:\tizen-sdk\package-manager\PackageManagerV2-cli.jar install --accept-license --no-java-check <packages>` with a Java 8 runtime (Eclipse Temurin 8 JRE, in `D:\tizen-dl\jre8`). Newer Java lacks JAXB, and the SDK's bundled one is incomplete.
   - Run it again until it says "Nothing to install".
   - The LLVM 10 build plugins, `sbi-toolchain-llvm-10.0.cpp.app`, never arrived. Copy them by hand from that package's zip on download.tizen.org (check its SHA-256 against `pkg_list_windows-64`) into `tools\smart-build-interface\plugins`.
   - `tools\llvm-10\bin\clang++.exe` was missing. It is a copy of `clang.exe`.
4. A signing profile: `tizen certificate` then `tizen security-profiles add`, from `tools\ide\bin`. The one on this PC, `vesper-dev`, is a plain Tizen developer certificate, and **neither the Samsung TV emulator nor a Samsung TV accepts it** (install fails with "Check certificate error"). Both need a **Samsung** certificate, made by signing in to a Samsung account in Samsung's Certificate Manager. For a real TV it also names that TV's DUID.
5. Every package install script writes to the machine-wide registry or makes Start menu shortcuts, which needs administrator rights, so each one unpacks its files and then reports failure. Packages that only half-arrived were finished by hand from their zips, each checked against its SHA-256: the emulator manager and its five dependencies from download.tizen.org, and the Samsung TV emulator, with its 875 MB system image, from `download.tizen.org/sdk/extensions/tv_extensions`. Installing Tizen 8.0 later removed `gputil`, `sbilib`, `ssilib` and `tpklib` from `tools\ide\lib-ncli`, which broke every native build until they were copied back from `tools\lib`.

### The Samsung TV emulator

The SDK has one, `vesper-tv`, a 1080p Samsung TV on Tizen 10.0. It runs on Windows Hypervisor Platform. Start it with `em-cli launch -n vesper-tv` from `tools\emulator\bin`, using the Java 8 runtime.

It is x86-64, so Vesper needs its own build for it:

```powershell
.\tizen\build-emulator.ps1
```

That builds for Tizen API 8.0, the oldest flutter-tizen builds for x86-64, and swaps Samsung's player for `tizen/emulator_player`, because the player has no x86-64 libraries. Every stream then fails to open, honestly. Both changes are undone when the build ends. Rebuild for a real TV afterwards, since both builds write the same `.tpk` path.

Installing it needs the Samsung certificate above. The one on this PC, `vesper-samsung`, is the owner's, made with their Samsung account, and names the emulator. Then `flutter-tizen run --release --use-application-binary build\tizen\tpk\com.vesperplayer.vesper-0.1.0.tpk -d emulator-26101` installs it, starts it and shows its log, which is the only log there is: the Samsung emulator allows no shell.

Driving it from the PC:

- **Remote keys:** `ecp-cli keycode <code> 80` from `tools\emulator\bin`, with Linux key codes: Up 103, Down 108, Left 105, Right 106, OK 28, Back 1.
- **Typing:** `ecp-cli hmp "sendkey <key>"`, one QEMU key name at a time (`h`, `dot`, `slash`, `shift-semicolon`). Key codes drop and repeat letters in Samsung's keyboard; sendkey doesn't.
- **Pictures:** the emulator window, with PrintWindow after forcing a redraw. It can lag a few seconds behind. QEMU's own screendump only sees the text console.
- **A source:** a local fake playlist served from the PC is reached from inside the emulator at `http://10.0.2.2:<port>/`. Add with your phone can't be used from the PC, by design: it only answers the home network, not the forwarded loopback.

### One package per TV generation

Samsung's player plugin ships its libraries per Tizen version, 6.0 to 10.0, and its docs say to build a separate package per version range. The build here is 6.0, for 2021 sets. Whether it plays on newer sets is one of the first things to check on a real TV. If not, build once per generation by changing `api-version` in `tizen/tizen-manifest.xml`: 6.0 for 2021, 6.5 for 2022, 7.0 for 2023, 8.0 for 2024, 9.0 for 2025, 10.0 for 2026.

### What is different on a Samsung TV

- **Video comes from the TV's own player,** AVPlay, through `video_player_avplay`. It draws on a plane beneath the app, and Vesper cuts a window to it. See `lib/core/playback_tizen.dart`.
- **No live rewind, stream stats, decoding choices or frame steps.** Those are mpv's, and there is no mpv here. `Engine` checks `player.mpv` and leaves them out.
- **Multi holds one tile.** A TV has one video plane. Some newer sets may manage two, which a real set can show.
- **Recording works,** since Vesper grabs the stream itself rather than through the player.
- **Subtitles are drawn by Vesper,** in your subtitle style, from what the TV's player reads.

### Checked on the Samsung TV emulator

Tizen 10.0, 1080p, signed with the owner's Samsung certificate, driven from the PC.

| Checked | Result |
|---|---|
| Installs and starts | Yes, once flutter-tizen's library path was fixed. Before that it stopped at start, unable to open SQLite |
| The store, SQLite, and the app's folders | Open: the welcome page loads. Samsung's secure storage is untried, since nothing saved a password |
| TV layout, scaled to 1080p, in the TV's own font | Yes |
| Moving by remote on the welcome page | Yes, after a fix: Up and Down jumped over the link box, on every TV build, not just Samsung |
| A text box's label once it holds text | Inside the box after a fix. It sat on the box's edge everywhere |
| Samsung's on-screen keyboard opens on OK, and typed text lands in the box | Yes |
| The link checks as you type ("starts with http", "Playlist link") | Yes |
| Add with your phone shows its code and address | Yes |

### Not checked yet

- **Anything after adding a source.** After closing Samsung's keyboard with the emulator's Back (sent as Esc), no key reached Vesper again. It may be the emulator's key mapping or Samsung's keyboard keeping focus. Check on a real TV that Back, then Down to Check and add, works after typing a link. If it doesn't, Add with your phone avoids the keyboard altogether.
- **A picture, and everything else, on a real Samsung TV.** AVPlay can't run on any emulator, so a picture can only be seen on a set from 2021 or newer, in developer mode, with its DUID in the Samsung certificate.

## How the layout works

Everything is drawn on a canvas 675 units tall (`tvCanvasHeight` in `look.dart`), whatever size the box reports, and scaled to fit. At 1080p one unit is 1.6 pixels. So screens are not rewritten for TV: the same layouts grow together, and a box that reports 960x540 and one that reports 1920x1080 look the same. `tvSafe` keeps everything but backgrounds and video about 4% from the edge, for sets that crop.

Focus is settled in `lib/ui/tv.dart`:

- `TvShell` in `lib/screens/tv_shell.dart` is the rail down the left, with `TvRailKey` for each place. It is hidden until there is a source.
- `TvFrame` holds the canvas, Back, long press, and the watchdog that gives focus a real home whenever it lands on nothing.
- `tvMove` keeps Left and Right on one line, and `revealFocus` keeps what is focused clear of the edges.
- A screen only says what is special about it: `TvStart` for where focus begins, `TvField` around a text box, `Press0` around a raw gesture, `TvMenu` for a long press, `TvBackScope` for a drill-down, `TvPane` for a column that keeps its place, and `goOrPush` so Back returns to the tile that was opened.

New screens get all of this as long as they use `Card0`, `Lift`, `Tag` and `Action0`. Anything built from a bare `GestureDetector` can't be reached by a remote until it is wrapped in `Press0`.

## Measuring a box

Build with a frame meter. It is off in normal builds:

```powershell
flutter build apk --release --no-tree-shake-icons --target-platform android-arm --dart-define=vesper.frames=true
```

Each frame then logs `frame <build ms> <raster ms> <total ms>`, and each key press logs its key. Read them with `adb logcat -s flutter`.

## What has been checked

On emulators, Android TV and Google TV, Android 16, with no real remote. One was held to 2 cores and 2 GB, with a local fake provider of 57,178 channels, 186,160 movies, 42,000 series and a 245 MB guide.

| Checked | Result |
|---|---|
| Opens from the TV launcher | Yes, on both. 0.65 to 1.7 seconds with the full library |
| Adds a source by remote, with typed link | Yes |
| Loads the whole account on 2 GB | Under a minute with no network delay. Memory peaked at 542 MB and settled at about 140 MB |
| Home, Live, Guide, Movies, Sports, Search, Settings by remote | Yes |
| Frames while moving, real graphics card | About 3 ms, none over 33 ms |
| Frames with software graphics, 2 cores | About 25 ms, a few over 33 ms |
| Longest single frame opening a page, release build | Guide 136 ms, Live 80 ms, Movies 250 ms on the first visit |
| Remote's search key opens speech, and a spoken result lands in Search | Yes, up to the microphone. The emulator has none |
| A stream opens, audio runs, a decoder starts | Yes |

The emulator's CPU is a desktop chip, so times on a real box will be several times slower.

## What has not been checked

- **A picture on Android.** On the emulator mpv could not make a graphics context for its normal output, on either kind of emulated graphics, and Direct to screen stalled with the emulator's decoder. Other mpv players use the normal path on real devices, so it is expected to work on a box, but nobody has seen it yet.
- **A real remote.** Key codes come from Flutter's tables and from `adb`. Back and OK on each box, how fast a held key repeats, and whether Fire TV's Menu key arrives all need checking.
- **The remote's microphone.**
- **Speed on a real chip,** and how Impeller's OpenGL ES backend behaves on a Mali-450.
- **The on-screen keyboard** on Gboard for TV and Fire OS. On the emulator, Back closes the keyboard first and a second press leaves the box.
- **Multi** on Android, and how many decoders a box really has.
- **Keep the screen on.** `media_kit_video` holds a wake lock while its video is playing. Not seen working on a TV.
- **Overscan.** `tvSafe` is 4%. Android's own guidance is 5%. Change the one constant if a set crops.
- **Start with the TV and the Home button** on a real box. Checked on the emulator only: how long each box takes to show its own screen after waking, whether onn and Xiaomi offer Display over other apps, and whether Fire OS lets the watch run.
- **Undo after hiding a channel.** The snackbar's Undo can't be reached by remote. The channel comes back from Clean up, Hidden.
