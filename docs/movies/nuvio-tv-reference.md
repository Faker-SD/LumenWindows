# Nuvio TV: what its screens look like

A reference for building Movies & Shows. It was written on 2026-11-04 from Nuvio's TV app (Android TV, Jetpack Compose, `dev` branch), in our own words and numbers. Nuvio is GPL-3.0, so **no code, art or icons come from it**. Only layout, sizes, colors and behavior do. "dp" is TV pixels, and 960x540 dp is 1080p. Paths are under `app/src/main/java/com/nuvio/tv/`.

## Theme (`ui/theme/*`)

**Neutrals:**

| Step | 950 | 925 | 900 | 875 | 850 | 825 | 800 | 750 | 700 | 650 | 600 | 500 | 400 | 200 | 100 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Hex | #0D0D0D | #111111 | #1A1A1A | #1E1E1E | #222222 | #242424 | #2D2D2D | #333333 | #4D4D4D | #6F6F6F | #808080 | #9E9E9E | #B3B3B3 | #E0E0E0 | #F5F5F5 |

**Colors by role:**
- Background #0D0D0D, raised #1A1A1A, card #242424, surface #1E1E1E, surface variant #2D2D2D.
- Panels #1A1A1A, fields #222222, menus #1E1E1E.
- Overlay is black at 85%, player overlay black at 80%.
- Text is #FFFFFF, #B3B3B3, #808080, and #4D4D4D when disabled.
- Borders are #333333.
- Scrims: hero 62%, image 58%, video controls 72%, focus 32%.
- Rating #FFD700, error #CF6679, warning #FFB74D, success #4CAF50, info #29B6F6.

**Accent sets.** Each lists the accent, the variant, the focus ring and the focus fill.
- White (default): #F5F5F5, #E0E0E0, #FFFFFF, #303030. Text on the accent is #111111.
- Crimson: #E53935, #C62828, #FF5252, #3D1A1A.
- Ocean: #1E88E5, #1565C0, #42A5F5, #1A2D3D.
- Violet: #8E24AA, #6A1B9A, #AB47BC, #2D1A3D.
- Emerald: #43A047, #2E7D32, #66BB6A, #1A3D1E.
- Amber: #FB8C00, #EF6C00, #FFA726, #3D2D1A.
- Rose: #D81B60, #C2185B, #EC407A, #3D1A2D.

An AMOLED option makes surfaces pure black.

**Type.** Inter, given as size/line height:
- Display 48/56 bold, and 36/44 bold.
- Headline 28/36 semibold, section 24/32 semibold.
- Titles 20/28, 16/24 and 14/20, medium weight.
- Body 16/24, 14/20 and 12/16.
- Badge 10 semibold with 0.8 tracking.
- Button 14 semibold.
- Player control text 20 semibold.

**Corners:** 12 for posters, buttons and fields. 16 for backdrop cards and dialogs. 20 for side panels. 14 for menus. 28 for the settings panel. Chips and nav items are pills.

**Spacing:** 1 / 2 / 4 / 8 / 12 / 16 / 24 / 32 / 48 / 56.
- TV safe area: 48 at the sides, 24 top and bottom.
- Rows: 48 side padding, 24 between rows, 12 between cards, 14 below the header.
- Player padding: 52.

**Card sizes:**
- Poster 126x189 (2:3), compact 112x168.
- Backdrop 320x180.
- Continue Watching 260x146.
- Episode 320x207.
- Square 170x170.
- Buttons 52 tall (40 compact, 64 large), chips 32, badges 20.

**Focus:**
- A 2 dp ring, with scale 1.02 when focused and 0.98 when pressed.
- The focused item scrolls to about 42% down the screen.
- Optional depth: a 1 dp white edge fading downward, plus a sheen over the top 22%.
- There are no shadows.

**Motion:**
- 125 ms quick, 180 ms focus, 350 ms medium, 450 ms hero, 400 ms overlay, 1200 ms shimmer.
- Easing is fast-out-slow-in, with an emphasized curve of cubic (0.2, 0, 0, 1).
- Holding a key repeats after 360 ms, then every 72 ms.

## Navigation (`MainActivity.kt`, `ui/components/SidebarNavigation.kt`)

A left sidebar holds Home, Discover (optional), Search, Library and Settings. It shows only on top-level pages, and is hidden on Detail and in the player.

**Default sidebar:**
- A rail that opens into a drawer when you press Left at the content's edge.
- Pills are spaced 10 apart, starting 28 from the top. The icon sits 13 in and the label starts 54 in.
- A focused pill fills with the focus color and scales 1.1. The open pill fills with the accent and gets dark text.
- A profile row, or a 42 dp-tall wordmark, sits on top.
- Opening the drawer pushes the content 54 dp right over 350 ms.

**Modern option:**
- Collapsed, it is a floating 44 dp pill at the top-left, 16 dp in, showing the current icon. Its label slides in, then goes back to icon only after 3 s.
- Expanded, it is a rounded glass panel (#161618 at 97%, or 65% with blur). It grows from 0.92 scale with a fade over 280 ms.
- Pill colors:
  - Focused and selected: accent at 28%.
  - Focused only: white at 12%.
  - Selected only: accent at 15%.
- Back on a top-level page opens the sidebar. Back again leaves the app.

## Home, Modern layout (`ui/screens/home/ModernHome*.kt`)

**Layout:**
- Rows are pinned to the bottom and take 52% of the height (49% when the cards are landscape).
- The hero fills the space above them.

**Hero backdrop:**
- Covers the right 72% of the screen, anchored top-right, and crossfades over 400 ms.
- A left fade covers 45% of the width. Its stops are 100% at 0, 86% at 22, 56% at 46, 16% at 76 and 0 at 100.
- A bottom fade starts at 82% of the height.

**Hero text:**
- A block 42% wide, 52 from the left, sitting 16 above the rows.
- Logo 100 tall and 100 to 220 wide. Without a logo, the title is 28 sp over 2 lines.
- Line 1: type and first genre, then runtime, then year, joined by dots. Movies also show IMDb here.
- Line 2: age rating and status in one bordered badge (6 dp corners), then IMDb for series, the language, and up to 3 more ratings.
- A description of 4 lines at 14 sp.
- The hero has **no buttons**.

**How the hero changes:**
- It changes 450 ms after focus settles.
- It holds still while moving between rows, and clears while moving fast along a row.
- An optional trailer starts 150 ms after focus settles, zoomed 1.35x. The text fades out over 480 ms when it starts.

**Rows:**
- The header is 16 sp semibold, 52 from the left. Cards start 52 from the left with 12 between them.
- Portrait cards are about 114x171.
- Landscape cards are about 209x118, with the logo over the art and a black fade from 58% of the height down to 75% at the bottom.
- The focused card gets a 2 dp ring and does not grow. Optionally, after 3 s it widens to 16:9 and plays a trailer.
- Moving up or down puts the focused row's header 40 from the top. Each row remembers its focused card.
- Back goes to the first card of the row, then the top of the page, then the sidebar.

**Classic layout:**
- A hero carousel 400 tall with 300 ms crossfades.
- Page dots: the active one is 32x6 in the accent, the others 12x4 at 30% white.
- It advances after 20 s, then every 10 s, and only when the carousel is not focused.
- Posters are 170x255.

**Continue Watching card:**
- 288x162, 12 corners, with a bottom fade.
- Text at the bottom left: "S1E3", then the title, then the episode title.
- A progress bar 3 tall in the accent, inset 10 from the sides.
- Time left at the top right. A new-episode badge is #1D4ED8 and a new-season badge is #B45309.
- Long press opens: Details, Play manually, Start over, Mark watched, Remove.

## Detail page (`ui/screens/detail/*`)

**Backdrop:**
- Full screen, anchored top-right.
- A left fade covers 78% of the width, in 9 stops: 100, 95, 84, 70, 52, 34, 18, 7, 0.
- Scrolling past the hero dims the backdrop to 15% over 300 ms.

**Hero:**
- 540 tall, pinned to the bottom, with 48 side padding.
- Logo 100 tall at 40% of the width, or the title at 36 sp bold.
- Meta: genres, year, runtime as "1h 52m", IMDb, then the TMDB score out of 100.
- Then the age rating and status badges, country and language.
- A Director line for movies, a Creator line for series.
- A synopsis 60% wide.

**Buttons:**
- **Play** is a white pill with black text, 32 side padding and 14 top and bottom. It reads "Resume S1E3" or "Play".
- Then 48 dp circles: Library, Watched (movies only), Trailer, Shuffle.
- A circle uses the card color at rest. Focused, it fills with the accent and the icon turns dark.

**Seasons:**
- Tabs with 20 corners and 16 sp text, padded 20 at the sides and 10 top and bottom.
- Picked: surface variant. Focused: accent with a ring.
- Focusing a tab switches season after 150 ms.

**Episodes:**
- A sideways row of cards. They are 320x207 at a 760 width, 360x235 at 1000 and 400x263 at 1300.
- The picture is about 3:2 with an "EPISODE 3" badge.
- Then a bold title, 3 or 4 lines of description, and a line with runtime, IMDb and the air date.
- Watched shows a dot. In progress shows a 4 dp bar in the accent.
- Pictures of episodes not yet aired can be blurred.

**Below the episodes:**
- Tabs for Cast, Ratings, More Like This, Trailer and Collection, at 20 sp. The picked tab is 92% opaque, the others 55%.
- Cast: round photos 100 across, with the name below and the character in grey.
- More Like This: cards 260x146.

## Streams page (`ui/screens/stream/*`)

**Layout:**
- Two columns, 40% and 60%.
- The backdrop sits behind both at 50%, with both side edges darkened.

**Left column:** the logo or title. For an episode, "S1E3", its name and runtime.

**Right column:** a glass panel (#1C1C1E at 65%, 16 corners) that slides in over 260 ms.
- At the top, a "Resume from 42:10" pill.
- Then chips: Refresh, All, then one per addon. A loading chip shimmers. An addon that failed gets a red tint and shakes.
- Streams are grouped by addon, in the order the addons answered.
- Each row shows the addon's own badges, a title, a description and a size chip. The addon's name sits on the right.
- The focused row gets a ring.
- Loading shows placeholder rows. Errors show a Retry button, and an empty list says "No streams".

## Player (`ui/screens/player/*`)

**Controls:**
- They fade in over 200 ms.
- The top fade is 150 tall at 70% black. The bottom fade is 200 tall at 80%.

**Top line:**
- The title at 24 sp.
- "S1E3 • Episode title" at 90%, then the year.
- At the top right, the clock with "Ends at" under it.

**Seek bar:**
- 8 tall, 12 when focused, with 3 corners.
- The track is white at 30%. The played and buffered parts are in the accent.
- Chapter ticks mark the bar, and "current / total" sits on the right.

**Round buttons** (48 dp), in order:
- Play/Pause, Next episode, Subtitles, Audio, Chapters, Sources, Episodes.
- Then "more", which holds Speed, Aspect, Engine, Open externally and Info.
- Focused buttons are white with black icons.

**Keys:**
- With the controls hidden, Left and Right seek, OK pauses, and Up or Down shows the controls.
- Holding a seek key goes 10 s, then 20 s, 30 s and 60 s.

**Pause screen** (after 5 s paused):
- "You're watching", the logo, year, S/E, the episode title, 3 lines of description and up to 8 cast chips.
- A large clock at the top right.

**Skip Intro:**
- A dark card at the bottom left with a countdown bar along its edge.
- It hides after 10 s and pops in from 0.8 scale.

**Next episode card:**
- 420 wide, #191919 at 89%, 14 corners, with a white hairline.
- A 112x64 thumbnail, then "S1E4 • Title" and "Playing in 10s", with a Play pill.
- It appears at 98% of the runtime, or when the credits start.

**Side panels:**
- Sources and Episodes slide in from the right, 520 wide.
- Subtitles is a bottom sheet with three parts: language, the tracks, and style. Style covers delay, size, opacity, offset, bold, outline and colors.
- Audio lists the tracks, with delay, boost and night mode beside them.

## Other pages

**Search:**
- A field and a mic.
- Recent searches show while the field is empty.
- Results come as one row of posters per addon catalog.

**Library:**
- Tabs: Saved, Cloud and Servers.
- Filter chips for list, type, sort, genre, year and watched.
- A poster grid.

**Addons:**
- An install card with a URL field and Install.
- "Manage from phone" with a QR code.
- Each installed addon shows its name, version, description, URL and catalog count, with an on/off switch, reorder arrows and Remove.

**Settings:**
- A 220-wide left rail: Account, Profiles, Appearance, Layout, Content Discovery, Playback, Integration, Tracking, Advanced, About.
- Rows are 62 tall, with toggles and chevrons.

**Profile picker:**
- A 44 sp title over a row of 152 dp cards.
- Avatars are 96 dp, 102 when focused, inside a ring in the profile's color.
- The background tints toward the focused profile's color over 520 ms.
- A PIN uses 4 boxes.
