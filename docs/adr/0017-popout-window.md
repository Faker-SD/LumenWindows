# ADR 0017: The Movies & Shows pop-out is its own window, a second Vesper

## Status

Accepted, 2026-11-06, by the owner. Movies & Shows' pop-out becomes a small window of its own that can be dragged anywhere on the desktop and stays over other apps, like Nuvio's picture in picture. Windows first.

## Context

Until now the pop-out (ADR 0016) floated over Vesper's screens but lived inside Vesper's own window, so it went behind any other app. Staying over other apps needs a second operating system window.

- Flutter's own support for more than one window is still experimental: it is on the main channel only, behind a feature flag. Vesper stays on stable Flutter.
- The packages that add windows would be a new dependency, which is a Tier 3 decision, and the owner chose not to add one.
- Vesper can already start itself: it does so for recordings while closed. A second Vesper with its own window needs nothing new.

## Decision

- **A second Vesper, started by the first.** Pop out on a Windows PC runs `vesper.exe --popout` with `Process.start`. Started that way, Vesper skips everything the normal start does: no database, no profile, no migrations, no guide refresh, no background jobs, no tray or single-instance check, and no log. It starts the player and window_manager, waits for what to play, and shows one small window.
- **The window:** no frame, always on top, not in the taskbar, 16:9 (Windows keeps the shape while it is resized from its edges or its corner). It starts at 480 by 270 at the bottom right of the screen the mouse is on, or where the person last left it. Holding anywhere on the picture drags it. Windows 11 rounds its corners.
  - It leaves the keyboard with the main window. Windows puts a new window in front as it is made, before any of Vesper's own code runs, and window_manager's show always takes the keyboard. So the window shows itself without taking it, and hands the keyboard back to the main window, whose Windows handle comes in the open message (`watch_popout_os.dart`, plain calls into Windows through Dart's own FFI). The Windows runner no longer shows the window a second time at the first frame when Vesper has already shown it (`windows/runner/flutter_window.cpp`); for the main window that changes nothing, since it is always shown before its first frame. Hovering shows the same keys as the small window inside Vesper: the title, mute, Back to full player, Close, back 10, play and pause, forward 10, the time and a thin timeline to click or drag. The scroll wheel sets the volume. Space, M, the arrows and Esc work while it has the keyboard.
- **The pipe.** The two Vespers talk over the second one's stdin and stdout, one JSON message per line (`lib/core/popout_wire.dart`). This was checked first with the built app: a Windows profile build reads stdin and writes stdout when they are pipes, so no local network socket was needed. Lines that are not messages, such as the engine's own prints, are skipped.
  - Vesper to the window: `open` (what to play), `mute` (live TV started making sound), `close`.
  - The window to Vesper: `at` (every 10 seconds while playing, and on a pause), `ended`, `expand`, `closed`, `failed` (with no reason text), `place` (where the window is and its size) and `touched` (a key or click, so the person is watching).
- **What the link is exposed to.** The stream's link and the addon's headers hold the person's debrid key.
  - They go in the `open` message only, over the private pipe between the two processes, in memory.
  - They are never on the command line (which other programs can read), in an environment variable, a file, or the log. The log gets message types alone.
  - `PopMsg.encode` drops the link fields from every other message, so nothing else can carry one by mistake. A test checks this for every message type.
  - The window opens the link with mpv's loadfile, in memory, as the full player does (`MpvPlayback.open`).
  - The window throws away what it would write to stderr unread, since an error there could quote the link.
- **Everything the window needs comes with the open message,** because it has no database: mpv's options from the Playback page (`PlayerPrefs.engineProps()`), hardware decoding, the buffer size, the subtitle look, the volume, the speed, the picture shape, the subtitle and sound delays, night mode, the audio and subtitle tracks, a picture of the title for the moment before the stream starts, the window's last place, and the main window's handle. Tracks go by language and name, because a track's number can differ between two opens of the same file. An addon's subtitle file goes with the first title only; the next episode takes its own track in the same language.
- **The main Vesper keeps everything else** (`lib/screens/watch/watch_player_window.dart`). It saves Continue watching from each place the window reports, with the same title, episode, label and source the full player saves. At the end of an episode it picks the next one on the same source (`pickNext`) and sends a new open. It stops at a film's end, after three episodes with nothing pressed, or with no stream on that source. If a stream fails it tries the next ranked one once, from the same place.
- **Popping out** saves the place, leaves full screen and closes the full player. The stream reopens in the window at the same spot, a second or two later. Until it starts the window shows the title's picture, dimmed, or a black frame, never a white one. If the window cannot start, the small window inside Vesper takes over instead.
- **Back to full player** opens the full Movies & Shows player at the window's place, with its volume and More settings, brings the main window to the front, and the window closes. Windows lets only the app in front bring another app's window forward, so the window allows it just before it goes.
- **One window at a time.** Opening a title in the full player closes the window, keeping its place, and popping out again starts a new one. If the window ends on its own, Vesper forgets it and keeps the last place it reported. When the main Vesper quits, it asks the window to close and say where it got to, for up to 2 seconds. If the main Vesper ends any other way, the window sees its stdin close and ends at once.
- **Live TV beside it.** A live channel in the main window no longer closes a Movies & Shows pop-out, because they use different connections: the debrid service and the live account.
  - When live TV, a Multi view or a live preview starts making sound in the main window, the window is sent `mute`. It shows the muted speaker and the note "Sound off while live TV plays". Pressing the speaker turns the sound back on. Live TV does not mute it again until it goes quiet and then starts making sound anew; a pause or a channel change does not count.
  - "Starts making sound" is counted in one place, `soundStarts` in `lib/core/playback.dart`: a player opening a stream with the volume up, or being turned up from silent.
  - Volume muted that way is not saved as the remembered volume.
- **Previews beside it.** Hover previews in Movies & Shows still play while the window plays, but always start muted. Live previews start muted too. The rules for the small window inside Vesper stay as they were (previews stop while a film plays there).
- **One place decides which pop-out to use:** `popOutAsWindow` in `watch_player_window.dart`. It is the window on a Windows PC, and the small window inside Vesper on every other device. A TV has no pop-out at all. The small window inside Vesper is unchanged and still used by live TV.

## Consequences

- Pop out costs a second or two while the stream reopens, where the small window inside Vesper cost nothing.
- The window is a second process, so it uses its own memory for Flutter and mpv: roughly what a second player costs.
- The window has no database, so it cannot change tracks itself. The full player is one click away.
- The window's place is kept in the main Vesper's pref `popout.window`, as `x,y,width,height`. A place on a screen that has since been unplugged is not checked yet.
- The Mac build keeps the small window inside Vesper until the same is checked there.
- Tests stand in for the window with a fake that records every message (`startPopOutWindow`).

## Checked by hand, 2026-11-06

With the profile build and a small Dart program (`tool/popout_check.dart`) playing a public test video, never a real link: the window reads its stdin and writes its stdout as pipes; it appears always on top at 480 by 270, 24 points in from the bottom right, or at a saved place and size; it plays, reports its place every 10 seconds, on a pause and at the end; a second open plays the next stream in the same window; mute turns it silent and shows the note; close answers with its place and ends in about 150 ms; closing its input ends it in about the same; it is not on the taskbar; and, told which window to hand the keyboard back to (the one in front stood in for the main Vesper), it did so within half a second. Not checked by hand: dragging, resizing, the hover keys and Back to full player with the real main window, which need a mouse on the owner's desktop.
