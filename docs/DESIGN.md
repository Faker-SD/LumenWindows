# Design

The look of Vesper. Tokens and shared widgets live in `lib/ui/look.dart`, and nothing outside it defines a color. Screenshots from the owner guide what users can do and how it should feel. Vesper keeps its own design, and never matches another app pixel for pixel.

## Direction

Premium and quiet: dark, glassy, and clean enough that content leads. The owner has asked for more glass, more separation between areas, and less clutter, and has said no to tiles. When a screen feels busy, remove something before adding styling.

## Rules

- **Color means something.** Surfaces are sheets of white over the backdrop. The accent marks what is picked or in progress, red means live, and green means good.
- **Separate areas clearly.** Side-by-side columns each sit in a `Pane0`, so they read as different things.
- **Show details on the row in hand.** Marks that would be noise on every row, such as guide bars and menus, appear on hover or selection. Empty states like "No guide" on a row are left out.
- **No page lets the last one show.** Pages are see-through, so routes use zero-length transitions and `PageEnter`, never cross-fades.
- **Pop-ups hold their top edge,** so changing their contents never shifts them.
- **Sideways rows** use `Strip0`, which gives arrows and mouse drag.
- **Every size fits.** `test/resize_test.dart` checks every screen at every window size, with the real font.
- **Motion** goes through `ease`, `quick`, `glide` and `motion()`, which honors reduced motion.
- **Actions on a thing live in its right-click menu,** which a remote reaches with a long press. Don't add a button that appears beside a tab or row when it is picked: it shifts what is around it.
- **A click answers at once.** The color or marker changes in `snap` or `slide`, never `glide`. Choosing and moving around use `Card0(instant: true)`, which acts on the mouse press. Buttons that can't be undone act on release, so a press can slide away. Rows that drag stay on release too, because a press may be the start of a drag.
- **Never use a double tap detector beside a tap.** It holds every single click back about 300 ms. `Card0(onDoubleTap:)` counts clicks itself.
- **Tabs inside a page change in place,** with no fade and no new key on the page, so only what differs is rebuilt.
- **A preview stops with its page,** and while another page covers it, heard or not, so two never play by accident (the owner's call, 2026-11-04). Playing several at once is what Multi is for.
- **A page's keys sit right beside its search,** as one group after it, never pushed out to the far edge with empty space between (the owner's call, 2026-11-04). Quiet keys are round and outlined alike.
- **Headers sit on the page.** No bar or tint marks a header off at rest. Glass arrives only once content scrolls under it.
- **Blur only where something moves behind it.** A live blur over a still backdrop costs a lot and shows nothing. Use `Glass0(blur: 0)` there.
- **A pop-up's sideways row stops at the pop-up's edge,** even on a TV, where a page's rows otherwise run on past their edge (`Strip0` does this by itself, the owner's report, 2026-11-06).
- **The TV source's own Movies and Series start hidden,** from the menu, Home and the TV rail, since Movies & Shows plays films and shows. Settings, Appearance, Movies and Series turns them on (`providerVodPref`, the owner's call, 2026-11-06).
- **The TV rail is one list:** Search first, then the places, then Settings, with only the profile and clock below (the owner's call, 2026-11-06).
- **TV** gets plain corners and no live blur, because it is the most expensive thing a TV box can be asked for.
- **Movies & Shows is its own world.** Opening it fades into a separate look that follows the open-source Nuvio app's layout, screens and player closely (the owner's call, 2026-11-04). It is our own code, name and logo: nothing is copied from Nuvio's GPL source, art or icons, because Vesper stays private and GPL code would force it open (the owner's call, 2026-11-04). The rest of Vesper keeps its own design.

## Patterns

| Widget | Use for |
|---|---|
| `Pane0` | A column of a page |
| `Card0` | Anything pressable. `edge` outlines the picked row |
| `Glass0` | Things floating over content. Each one samples what is behind it, so keep them few |
| `Glass0(liquid: true)` | The one pane over a film: lit from above, bright edge, lifted by a shadow |
| `PlayerDock`, `DockKey`, `DockInfo` | The controls over a film, in `screens/player_dock.dart` |
| `PopOutLayer`, `PopOutKey` | The one floating pop-out window over every screen, in `screens/popout.dart`: drag, corner resize, 16:9, remembers its place. The live player hands it an engine, Movies & Shows a `PopOutGuest`. Keys are small round glass and have no tooltips, since there is no overlay above the navigator. Two clicks on the picture go back to full size |
| `WatchOutKeys`, the pop-out window | The keys over a Movies & Shows pop-out, in `screens/watch/watch_popout_keys.dart`, the same inside Vesper and in the pop-out's own window. On a Windows PC Pop out opens that window (`screens/watch/watch_popout_window.dart`, ADR 0017): no frame, always on top, not in the taskbar, 16:9 from 480 by 270 at the bottom right, dragged by holding the picture, resized from its edges or the corner grip, rounded by Windows 11. A dimmed picture of the title, or black, until the stream starts. A short glass note says when live TV turned its sound off. Two clicks on the picture go back to the full player |
| `CastSide`, `PauseCastRow` | Who is in a paused film or episode, in `screens/watch/watch_cast.dart`, laid out as Prime Video's (the owner's call, 2026-11-06). Photos are portraits with rounded corners, never circles. Paused with the controls up on a PC: no box, the picture darkens toward the left and a light list sits on it; clicking someone searches their name. The pause screen: a row of up to six large portrait cards, name in bold and part below, smaller below 820 tall and left out below 560 |
| `subtitleFace`, `SubtitleFontTile` | Subtitle fonts, in `ui/subtitle_look.dart` and the player's Style tab. Five: Standard (the app's font), Easy to read (Atkinson Hyperlegible, the default, the owner's call, 2026-11-06), Clean (Inter, a plain streaming look), Classic (Archivo, heavy like TV captions) and Anime (Trebuchet MS bold, which comes with Windows). Anime titles use Anime unless "Anime uses its own font" is off. The three bundled fonts are in `assets/fonts`, free under the SIL Open Font License, with their license texts, which the About page lists. In the app no font is named after another company |
| `Tag` | Filters and toggles. Turns white when on |
| `Logo0` | A logo, falling back to a letter |
| `Strip0` | A sideways row |
| `WatchHoverHost`, `WatchHoverCard` | Movies & Shows posters on a PC: a page wraps its scroll view in the host, and every `WatchPoster` under it opens the card after the pointer rests (the profile's hover time, half a second at first, so a sweep along a row opens nothing; once a card is open the next poster's comes after 0.15 s). The moment the pointer lands, `warmPreview` asks for what the preview needs (for a series never started, its first episode's streams alongside the details) and the card's picture starts loading. Halfway through the wait the preview itself starts, hidden, and the card takes it over when it grows, so the clip plays soon after the card appears. Leaving the poster before the card stops it. The preview player is made when the page opens, and a PC keeps it until Vesper closes. The addons' links are read from the keystore as the page opens. A preview plays a ready 720p first, then the lighter 1080p, and fades in over 0.22 s. It plays in the language the title was made in, from its details (`titleLanguage`): Japanese for an anime, German for Dark, whatever the person's own audio setting, and it looks for a release in that language first. It only plays a file whose name starts with the title (or one that gives no name), never a sample, and never a file that only mentions the title further in, such as another show of the same word: no preview is better than the wrong show (the owner's report, 2026-11-06). The card grows over the poster and its neighbours, centred on it, and closes when the pointer leaves it, on scroll, or when another page comes over. A muted `WatchPreviewClip` fades in over its picture. On a TV the banner shows the same facts (`WatchCardFacts`) and preview instead |
| `WatchDownloads`, `WatchDownloadShow`, `DownloadRow` | Movies & Shows' Downloads on a PC (ADR 0019): what is on its way first, as rows with a bar, speed and time left, Pause, Resume, Retry and Cancel; then series as wide cards with the show's logo, then films as posters. A series opens by season, with each episode's still, size, quality and how far it was watched. A right-click offers Play, Open its page, Show in folder and Delete, and Delete asks first. A download starts from a stream's right-click menu (`watchStreamMenu`), the title page's download key (`titleDownloadKey`), an episode's menu, or the player's More. A kept film or episode is listed first on its streams page, as Downloads, above every online stream, and a player opened on the file still lists the addons' streams under it in Sources, so another source is always a pick away. |

## Screens with a settled shape

- **Sports order:** Basketball is the first sport, and the big leagues lead every list of games, NBA first (`majorLeagues` in `core/brain/teams.dart`), each league's games in time order. Each sport's league row keeps its usual order, biggest first, whatever is on (the owner's call, 2026-11-06).

- **Live:** groups, channels and preview in three panes. Below 1100 wide the preview makes way, and below 880 the groups narrow.
- **Live's groups fold** under a country (its flag and name in capitals), under 24/7, under Relax, or under a tag two or more groups share (`foldGroups` in `core/data/group_folds.dart`, `FoldShelf` in `screens/live_folds.dart`). Every fold starts closed after a restart. A press on a fold opens it and lists all its channels; a second press closes it. A fold drags as one block, and a group inside one stays in it; right-click a group, Country…, moves it. Channel rows carry their country's flag on the logo's corner, and a provider's marking row (`###### UK ######`) reads as a heading. Two filters: this list, and all channels; from three letters both also find what is on now.
- **Game cards on a PC** have a picture band: the two teams on a slanted split of their own colours with their crests (`TeamSplit` in `ui/team_split.dart`), or for a race or a round, a wash with the sport's mark (`EventWash`). A TV keeps plain cards. Live now follows your order of sports, then each sport's order of leagues. A game page lists the same sport beside it (its own competition first), then "More <sport> on now" and "Other sports on now"; up to 20 other feeds, dragged into order per competition.
- **Player:** one line of keys and what is on, with a slim timeline under it. TV keeps larger keys.
- **Search:** full channel names with their group, since cleaned names all read alike across countries.

## Checking a design

Render it before calling it done. A throwaway test can pump a screen with the sample playlist in `test/demo_source.dart` and the real font, then save a PNG with `RenderRepaintBoundary.toImage`. Pump twice after a tap, or animations show their first frame. Test renders have no network images, so logos show letters.
