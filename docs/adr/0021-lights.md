# 0021: The room's lights, on the home's own network

Accepted, 2026-12-27, at the owner's request, after it worked on his TV: lights go down when a film opens, up a little when it is paused, and back as they were at the end. For anyone who wants it.

## Decision

- Spoken to directly: only makes that answer on the home's own network, with no cloud and no account of theirs: a Lutron Smart Hub (its button pressed once), a Philips Hue bridge (the same), and Govee lights with LAN Control on, WiZ and LIFX (nothing to press), the last three and Hue added 2026-12-28 at his request. Anything that wants another company's password (newer Kasa, Tuya) is left out.
- `lib/core/lights/lights_hub.dart` speaks to them, `lights.dart` decides. Both are the same files as the phone's (`lumen-tv/mobile/lib`): change them together. The TV has the same in Java.
- Everything is kept in the OS keystore, on this device only. No table, no schema change, never synced. Changed 2026-12-28 at his request: Alexa's token and buttons alone go to the Lumen account, locked with the Live TV lists' key (`core/sync/lumen_alexa.dart`), and another device takes them at a press.
- The hub's own certificate has no name to check, so the one it shows right after its button is pressed is kept, and only that one is spoken to afterwards.
- The player's page tells the lights what it shows (`lights_watch.dart`); `engine.dart` is not touched.
- No new package. Dart makes no RSA keys, so the key and the certificate request are written out in `lights_hub.dart`. The published pairing certificate is from pylutron-caseta (Apache License 2.0).

- Every other make goes through the person's own Alexa (the owner: "I control everything with Alexa"). Amazon lets no app speak to Alexa by itself, and a skill of ours needs an AWS account he does not want, so it goes through Voice Monkey: three buttons there (its free plan has three), started, paused and over, each tied to an Alexa routine. `lights_monkey.dart`. This one does use the internet.

## Consequences

Lutron does not promise this way in to programs like Lumen, and could close it. Two devices playing at once each move the same lights.
