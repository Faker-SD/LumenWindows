# ADR 0011: Samsung and LG TVs

## Status

Samsung accepted and started, 2026-11-02, by the owner: the new dependencies, the Tizen SDK and its licence. Steps 1 and 2 are built: the player seam, and a Samsung build that packages. Nothing has run on a Samsung TV yet. LG stays proposed. How to build is in [TV.md](../TV.md#samsung-tvs).

## Context

One Android APK already covers Android TV, Google TV and Fire TV: the TV launcher entry, the banner, no touch screen required, remote media keys, a smaller memory budget for 1 GB sticks, and no mic on a box that can't listen. Samsung and LG TVs are not Android, so that APK can't run on them.

What each offers, as of this date:

- **Samsung (Tizen).** [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen), maintained by Samsung Research, runs Flutter apps on TVs on Tizen 6.0 (2021) and later. It is a separate command that wraps Flutter. Its plugins cover `path_provider`, `flutter_secure_storage` and `sqflite`, and video through `video_player_avplay`, Samsung's own TV player. TV video can't be tried on the Tizen emulator, only on a TV.
- **LG (webOS).** [Flutter for webOS](https://webostv.developer.lge.com/develop/guides/flutter-for-webos) is official, but only on webOS 26 Re:New and later: new LG TVs, and older ones LG has updated. It builds only on Ubuntu, so on this PC through WSL2. It has its own media playback plugin.

Neither runs mpv, which is how Vesper plays everything today, and neither is known to load the `sqlite3` library Vesper's store is built on.

## Decision

Proposed, in this order:

1. **A player seam first, with no new dependency.** `core/engine.dart` uses `media_kit` directly. Put playback behind Vesper's own interface, with mpv behind it on Windows and Android. This is worth doing anyway and changes nothing anyone sees.
2. **Samsung second**, since flutter-tizen reaches every Samsung TV from 2021, and Samsung sells the most TVs in the US. Add a Tizen player on `video_player_avplay` behind the seam, and a store on `sqflite` or a Tizen build of `sqlite3`.
3. **LG third**, once a webOS 26 TV is at hand, the same way with LG's player.

On Samsung and LG some things will do less than on mpv, and the app will say so rather than hide it: live rewind, the Multi grid of several decoders, stream stats, decoding choices, frame stepping and recording all depend on mpv. Each will be checked on a real TV before it is offered there.

## Needs the owner

- **New dependencies.** The flutter-tizen toolchain, `video_player_avplay` and the Tizen plugins. The project rule is to ask first.
- **A Samsung TV from 2021 or later** for developer mode, and a free Samsung developer account for the signing certificate. Video can't be proven any other way.
- **An LG TV on webOS 26**, and an LG developer account, before LG work starts.
- **Store or sideload.** Sideloading needs developer mode on each TV. The Samsung and LG stores review apps, and their rules for players that open a user's own playlist need reading before submitting.

## Consequences

Screens, the brain, sports and the guide are shared and need no second copy. The cost is in playback, storage and the remote: each platform's remote keys have to be checked on a real TV, because neither emulator can play video.
