# Tools

Scripts for building, releasing and testing Vesper. None of them hold a login, key or address.

| Script | What it does |
|---|---|
| `release.ps1` | Builds and publishes a release to `Anarr9/vesper-releases`. See [RUNBOOK.md](../docs/RUNBOOK.md#release) |
| `fake_provider.dart` | A local fake provider, an M3U playlist and streams on this machine, for testing without a real login (CLAUDE.md, rule 4) |
| `pc-project/make-zip.ps1` | Makes the PC-only source zip in `D:\Vesper\share`, with `START-HERE.txt`. Source code, so only for someone trusted with it |
| `brand/make-icon.ps1` | Draws the gold mark into the Windows `.ico` |
| `brand/make-png.ps1` | Draws the mark into a square PNG, for Android and Samsung icons |
| `brand/make-banner.ps1` | Draws the Android TV banner, with or without VESPER |
| `windows/remote.ps1` | Presses keys in a Vesper window and takes pictures of it, without taking focus. Rule 12: only on the owner's desktop when they ask, or when it is truly needed |
| `tizen/emulator-packages.ps1` | Fetches the Samsung TV emulator's packages, for setting up the SDK (see [TV.md](../docs/TV.md#samsung-tvs)) |
| `tizen/emulator-remote.ps1` | Drives the Samsung TV emulator with remote keys and takes its picture |

The installer's own scripts are in `windows/installer`, and the Samsung build scripts in `tizen`.
