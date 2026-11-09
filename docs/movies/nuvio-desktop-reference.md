# Nuvio desktop and phone: what its screens look like

This is a reference for building Movies & Shows on the PC. It was written on 2026-11-04 from NuvioDesktop (branch `Dev`), in our own words and numbers. NuvioMobile shares the same code. Nuvio is GPL-3.0, so **no code, art or icons come from it**, and Vesper stays private. Paths are under `composeApp/src/`.

## Look

- The desktop uses the phone and tablet look, not the TV one, adjusted for width.
- **UI scale:** the smaller of width ÷ 1280 and height ÷ 820, clamped to 1.0 to 1.18. Fonts are also scaled ×1.08 on desktop.
- **Text colors:** #F5F7F8, #B8BEC5 and #969CA3.
- **Borders:** #252A2A, with #3A4040 for strong ones.
- **Error:** #E36A8A.
- **Hover overlays:** white at 8% on hover, 12% when pressed and 15% when selected. Scrim is black at 56%.
- **Default palette (White):** accent #F5F5F5, background #0D0D0D, raised #1A1A1A, card #222222. There are 12 palettes in all, plus an AMOLED option.
- **Corners:** cards 24, compact cards 12, posters 12, buttons 16, dialogs 28, sheets 24, chips round.
- **Spacing:** sides 16, sections 24, lists 12, rails 14, card padding 18.
- **Type sizes:** 11, 12, 13, 14, 15, 16, 18, 22, 26, 28, 32, 38, 48. Display type uses -1.2 tracking.
- **Breakpoints:** 420, 600, 840, 1024 (desktop) and 1280.
- **Motion:** 150, 220, 300, 400 and 700 ms, eased with cubic (0.2, 0, 0, 1).
- **Posters:** 2:3, about 176 wide on desktop (126 × 1.4). The title sits below the art at 14sp, with a muted line under it.

## Window and navigation (`AppShellComponents.kt`, `core/ui/DesktopNavigationBar.kt`)

- **Window:** 1280×820 by default, with the normal Windows frame. The mouse Back button goes back.
- **Tabs:** Home, Search, Library and Settings. On the top bar, the profile avatar sits in the Settings slot.

**Default navigation: a floating pill centered at the top**
- It sits 10 from the top. Icons are 26 to 30 depending on width.
- Labels hide on Home while the hero shows, and appear on hover over 320 ms.
- The pill is transparent dark at rest. It turns frosted (blur and a faint top sheen) on hover or after scrolling 35.
- The selected item is the accent at 18%.

**Option: a hover sidebar**
- 68 wide, growing to 192 over 200 ms. It overlays the page rather than pushing it.
- Items are 56 tall with 38×38 icon slots. The selected one is filled with the accent.
- A profile button sits at the top.

## Home (`features/home/components/*`)

**Hero**
- Height is 0.56 × the window width, held between 460 and 640.
- The backdrop is anchored right. The left darkening ends at 54% of the width, with a 160 fade at the top and 300 at the bottom.
- The text sits left, 58% of the width up to 760: logo 104 to 120 tall, up to 3 genres joined by " • ", 4 lines of description, and one 48-tall pill button.
- There is a fullscreen button at the top right and page dots at the bottom right.
- It advances every 8 s and moves slightly with the mouse (parallax).

**Rows**
- The header is 22sp bold with a round 40 "view all" chevron. Cards are 10 apart.
- The mouse drags a row sideways.
- On hover, a card grows to 1.045 on a spring with no bounce and lifts above its neighbors. Edge cards are not clipped.

**Hover popover** (on by default)
- It opens after 2 s (adjustable from 0.5 to 5 s) and closes 120 ms after the mouse leaves. Scrolling closes it at once.
- It is 420 wide, centered above the card and overlapping it by 24.
- Contents: 16:9 art with the logo, a type • date • IMDb line, 3 genres, a 3-line description, a "View details" button, and Watched and Library toggles.
- It opens over 260 ms (fading, growing from 0.9 and rising) and closes over 170 ms.
- An optional muted trailer plays in the art, starting 1 s after hover.

**Continue Watching**
- Landscape cards, 1.2× wide, with a 3 to 4 tall progress bar and an "Xh Ym left" badge.
- A wide version is 350×140 at 1024 and 400×160 at 1440.

## Detail page (`features/details/*`)

The desktop layout applies at a width of 1000 or more.

**Hero**
- At least 660 tall. The backdrop is anchored right, and the left fade is solid, 98% at 12% of the width, and clear by 100%.
- A trailer can play in the hero 250 ms after the page opens. When it does, the fades soften to 30%.
- The text block sits at the bottom left, up to 760 wide and 40 from the bottom:
  - the logo up to 560×120, or the title at 48sp extra bold
  - year, seasons and runtime in bold 16, an outlined age box and IMDb in yellow
  - 4 genres, and a 4-line description that expands
- At the top right: a 48 round back button, then mute and fullscreen.

**Buttons**
- Play or Resume is a white pill 56 tall, in a row up to 520 wide.
- Beside it are 56 round buttons: Shuffle (series only), Watched and Library. A "more" button opens the rest.
- Holding Play opens the stream picker.

**Sections:** the user can reorder Episodes, Trailers, Cast, More like this, Comments and Info.

**Seasons:** poster tiles 130×195 (140×210 from 1440), with a 2-wide accent border on the picked one. They can be switched to chips.

**Episode cards**
- 384×236 (420×256 from 1300).
- The title and overview sit on the picture over a dark fade.
- A code badge is at the top right, then runtime, IMDb and the air date. A 4-tall progress bar runs along the bottom.
- A list layout is the other option.

## Stream picker (`features/streams/*`)

- At a width of 768 or more, the page splits in two. Art and the title sit on the left.
- The right is a blurred panel (radius 24) holding, in order: a resume banner, the provider chips, a strip of addons still loading (shimmering chips), then the list.
- **Chips** are 36 tall with radius 16. "All" comes first, then one per addon, then a refresh chip that spins while it works. The selected chip is the accent with dark text.
- **Stream cards** are at least 68 tall, radius 12, on white at 5%. Each has a bold name, a subtitle, badges and the addon logo. The current stream gets the accent at 12% with an accent border.
- **Right-click:** Copy link, Open in another player, Download.

## Player on desktop (`desktopMain/.../player`, `resources/player-ui/*`)

It is mpv, through a native bridge. The controls are a web page layered over the video.

**Top**
- A 160 fade.
- The title, bold 24 (28 at 1440), up to 2 lines and 760 wide.
- An episode line at 15, and a stream line at 13 and 70%.
- Round 42 buttons at the right.

**Middle:** back 10 s, play, forward 10 s. The play icon is 42, the others 32, with 88 between them (112 at 1440).

**Bottom**
- A 220 fade.
- A 10-tall scrub bar: white played part, white 30% track, buffered part at 35%, chapter ticks, and no visible thumb.
- The time at 18.
- A row of 48 round buttons, and a volume slider up to 200%.

**Panels**
- Sources and episodes slide in from the right, 560 to 680 wide (36% of the window at 1200 or more), #16171d, with radius 16 on the left corners.
- Audio, subtitles and speed open as 420-wide modals with radius 24.

**Timing:** controls hide after 3.5 s and the cursor after 3 s.

**Mouse**
- Click pauses after a 220 ms wait.
- Double-click goes full screen.
- The wheel changes volume. Over the timeline, or with Shift, it seeks 1 s.
- Holding Space plays at 2×.

**Keys**

| Key | Does |
|---|---|
| Space or K | Play or pause |
| Left and Right, or J and L | Back or forward 10 s, 1 s with Shift |
| Up and Down | Volume |
| M | Mute |
| F or F11 | Full screen |
| P | Picture in picture |
| Esc | Steps back one level |
| Shift+N | Next episode |
| A, S, \`, Q, E | Audio, subtitles, speed, sources, episodes |
| B | Next audio track |
| V | Subtitles on or off |
| G and H | Subtitle delay |
| Enter | Skip |

**Next episode:** a card at the bottom right, 380 to 460 wide, radius 18.

**Skip:** a card at the bottom left, radius 16. Once the controls hide, it drains over 10 s.

## Profiles and sign-in (`features/profiles/*`, `features/auth/*`)

**Picker**
- A backdrop that tints to the color of the hovered profile.
- One centered row of 150-wide tiles. Each has a 100 circle avatar, or a letter on the profile's color at 15%.
- Tiles stagger in 80 ms apart. Up to 6 profiles.

**PIN:** 4 digits shown as dots, with a 64-circle keypad. Typing works on desktop. A wrong PIN turns the dots red.

**Sign-in**
- The page splits: the wordmark and a tagline on the left, the form on the right.
- Fields are 58 tall. "Continue without account" is offered, and the TV can sign in by QR.
- The service behind it is Supabase.

**Addons belong to a profile.** Another profile can switch on "Use primary addons" to share profile 1's.

## First run

- The order is sign-in (or local), then profiles, then Home. No addons come installed.
- Settings, Addons shows totals, a URL box with Install, and a card for each addon: logo, switch, move, refresh, configure and delete.
