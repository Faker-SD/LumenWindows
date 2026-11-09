# For You design

The owner's brief, and the calls made from it. Everything marked as Claude's call is open to change.

## Intent

A person opens Live and the channels they would actually watch are already together at the top: their own city's ABC, CBS, NBC and FOX, the regional sports channel for their teams, and the big national channels everyone knows from a cable package. Today that takes digging through a provider's hundreds of groups, where the same station appears under five names. For You does the digging once, from where the person lives, and keeps doing it after every refresh.

It sits next to the brain's idea: you say where you are and what you follow, and Vesper works out which of your channels that means.

## The owner asked for

- One built-in group, For You, that gathers the major US channels automatically.
- Local channels ranked by where the person lives: in San Francisco, the Bay Area stations first, then nearby cities, then farther ones like Los Angeles.
- Customizable: add channels to it, and set it by country, state and city.
- A setup in Settings that can be run any time, and that also appears when a source is added.
- In the same setup: the sports and teams the person likes.
- No setup for general TV channels, only where the person is from.
- Flexible. The channels the owner named are examples; Claude should add what fits.

## Goals

- For You is right for a new person with no effort beyond naming their city.
- It finds a station however a provider writes it: `US: NBC BAY AREA HD`, `KNTV`, `NBC 11 San Jose`, `USA | ABC 7 KGO`.
- One row per station. Copies of the same station collapse into one, with the best copy playing.
- Works the same for any provider and any US city, not tuned to the owner's account (see "Built on one account, meant for any" in ARCHITECTURE.md).
- The person's own additions and removals survive every refresh.

## Non-goals

- Places outside the US get no local ranking in this round. For You still shows their country's national channels where Vesper knows them (Claude's call: Canada and the UK as well as the US, since providers carry them heavily). Other countries see For You only once they add channels themselves.
- No live lookup of where someone is. No IP location, GPS or map service.
- No "what's popular" or recommendations from other people's viewing. There are no other people's data.
- No new channels. Vesper ships none (rule 6). For You only arranges what the person's own sources already have.

## Anti-goals (a failure even if it works)

- The person's city, or anything about them, leaves the device. Rule 9: the place list ships inside Vesper.
- A wrong station shown confidently. A KGO from a different market, or "FOX Sports" filed as the local FOX, is worse than leaving it out. When unsure, leave it out, or show it under "Maybe" (see below), never mixed in as sure.
- The setup feels like a chore. Every step can be skipped, and Vesper is fully usable without it.
- For You makes Live slower to open. It must be as quick as Starred.

## What For You holds, in order

1. **Your local stations.** The broadcast stations of the person's own market: ABC, CBS, NBC, FOX, CW, PBS, MyNetwork, and the Spanish-language Univision, Telemundo, UniMás and Estrella where the market has them. Plus independent stations of that market that carry local sports or news (for example KTVU, KRON, KPIX in the Bay Area).
2. **Your regional sports channels.** The regional sports network for the person's market, such as NBC Sports Bay Area and NBC Sports California, Spectrum SportsNet LA, YES, NESN, MSG, SNY, Marquee, the FanDuel Sports Network regionals and similar. Teams the person follows pull their team's regional channel in even when it belongs to another market, so a Warriors fan in Sacramento still gets NBC Sports Bay Area.
3. **National channels.** A fixed list, the same for everyone in the country, grouped in this order:
   - Sports: ESPN, ESPN2, ESPNU, ESPNews, FS1, FS2, TNT, TBS, truTV, USA Network, CBS Sports Network, NBA TV, NFL Network, MLB Network, NHL Network, Golf Channel, Tennis Channel, Big Ten Network, SEC Network, ACC Network.
   - News: CNN, Fox News, MSNBC, CNBC, Fox Business, Bloomberg, NewsNation, CBS News, ABC News Live, NBC News Now.
   - Entertainment: History, Discovery, A&E, AMC, FX, FXX, Bravo, E!, Food Network, HGTV, TLC, Travel, Paramount Network, Comedy Central, Freeform, Hallmark, Lifetime, Syfy, National Geographic, Animal Planet, Investigation Discovery, BET, MTV, VH1, Cartoon Network, Disney Channel, Nickelodeon, Weather Channel.
   - Premium, only when the provider carries them: HBO, Showtime, Starz, Cinemax, MGM+.
4. **The national network feeds.** ABC, CBS, NBC, FOX, CW and PBS as a provider carries them plainly (`ABC East`, `NBC West`), with East or West picked as below. Many providers carry only these, so they are what makes For You right on those providers. Claude's call: they come after the person's own stations, so a local station always wins, and before other cities'.
5. **Nearby markets.** Other markets' stations, nearest first, as the owner asked: in San Francisco, Sacramento and Fresno before Los Angeles. Claude's call: markets within about 400 miles (San Francisco to Los Angeles is about 350), each one shown as its own small part named for its city ("Sacramento", "Los Angeles"), so it stays clear which stations are home. The Settings switch "Show nearby cities" (on by default) hides this part for anyone who only wants home.
6. **Channels the person added**, in the place they put them.

Inside each part the order is fixed and simple (network order as listed), so the group never shuffles between visits. The person can drag to reorder. Claude's call: a moved row keeps its place, and a station that arrives later goes at the end of its own part.

**East and West feeds.** Many national channels come as East and West copies. A person in the Pacific or Mountain time zone gets West first, everyone else East. Before a location is set, the PC's or box's own time zone decides, which needs nothing from outside the device. The other feed stays one press away on that row (Claude's call), not as a second row.

**Copies.** A station that appears several times (HD, SD, FHD, a backup, two sources) is one row, merged across names and sources inside For You only; other Live lists stay as they are. Claude's call: the copy that plays is the best picture, by the same quality order Vesper already uses. Remembering which copies worked lately is a later step, since Vesper keeps no such record today. The row's menu lists the other copies.

**Removing.** Removing a station removes it, not one copy: a new copy of KGO from a refresh or a second source stays out too. Settings lists removed stations, so any can be put back.

**Maybe.** Stations that look right but aren't certain, like a name with the network and a city but no call sign, go in a small "Maybe for you" part at the end with a reason, the way the brain shows why it chose a channel (rule 11). One press moves a station into For You, one press removes it from Maybe.

## Recognizing stations

Vesper ships its own list of US TV stations: call sign, network, the city it serves, that city's coordinates, and the names the station goes by on air ("NBC Bay Area", "ABC7", "KTVU FOX 2", "CBS News Bay Area"). It ships with a list of regional sports channels and the market each serves, and with a list of US places (city, state, coordinates) for the setup.

- Facts only: call sign, network, city and on-air name. Claude's call: the FCC's public records for call signs and cities, and each station's own public name and network, written into Vesper's own list. Looking these up on the web while building is fine. No table is copied whole from Wikipedia or any other compiled list, and nothing from Nielsen's market lists, which are licensed.
- It covers full-power stations and the Class A and low-power stations that carry a network, since many Spanish-language and independent stations are low-power.
- The lists live in `lib/core/brain/` beside `networks.dart` and `teams.dart`, as plain Dart data, and change only with a Vesper update.
- A **market** in Vesper is a group of nearby station cities, made by Vesper from coordinates, not a licensed market definition.
- A channel name matches a station when it names the call sign (`KGO`, `KGO-DT`), or names the network together with the station's city or on-air name (`ABC 7 San Francisco`). The network alone (`ABC`, `ABC East`) is the national feed, not a local station, and stays a national row.
- Channels a provider tags with another country (`UK:`, `CA|`) never count as US stations, using the country reading the guide matching already has (`channelCountry`).
- Recognition runs off the UI isolate after each refresh and is saved, so opening Live reads a stored list (rule 10).

## The setup

One short setup, three steps, each skippable, with a Back on each. Claude will show a mockup of the screens before building them.

1. **Where you live.** Country first (United States, Canada, United Kingdom, Other). For the US: state, then city, picked from Vesper's own list with typing to narrow it. Typing narrows the city list. (A ZIP code box was planned, and left for later: it needs a ZIP list Vesper does not carry yet.) The step shows a live preview: "Found 9 local channels in your sources", with the first few logos, so the person sees it working before moving on.
2. **Sports you follow.** The sports Vesper knows (the same list Sports uses), as large tiles to tap.
3. **Teams you follow.** Teams in the chosen sports, with the person's local teams first (from their city), then a search box for anyone else. These are the same followed teams the Sports page already uses, not a second list.

Run again, the steps open filled in with what the person already follows, and only what they change is followed or unfollowed.

**When it appears.**
- After the first source finishes loading on a profile that has not done the setup. Claude's call: not again for later sources, since the answers do not change when a source is added. Adding a later source shows one quiet line on its done screen, "Set up For You", for anyone who skipped.
- A profile made after the sources already exist gets it once, the first time that profile is opened.
- Any time from Settings, in a new For You section, which also holds the location on its own, the "Show nearby cities" switch, the list of removed stations, and Start over (clears additions, removals and order; leaves location, sports and teams alone).
- Before a location is set, For You still shows the national channels and network feeds, with a "Tell Vesper where you live" line on top. Outside the US, Canada and the UK, it shows only what the person adds.

## Profiles and Kids

- Location, For You additions, removals and order belong to the person, so each profile has its own (stored with `personTables`).
- A Kids profile has no For You, as the owner decided: no entry in Live, no "Add to For You" in menus, no For You section in Settings, and the setup never appears for it. Kids sees exactly what it sees today.

## Where it lives in the app

- Live's group panel: For You is the first entry under Lists, above All channels, with its own icon.
- TV: the same, first in the Live list.
- Home: Claude's call, nothing new in this round. A For You row on Home can come next once the group is proven.
- Channel + and - stay inside For You when a channel was opened from it, as they do for Starred.
- A channel's menu everywhere gets "Add to For You" or "Remove from For You".

## Constraints

- Rules 6, 9, 10 and 11 as above. No new dependency: the lists are Dart data.
- New per-person tables need a schema version bump with a migration that loses nothing, and an ADR (schema version is part of the locked stack).
- `live_side.dart` and other files over 500 lines may not grow; new code goes in new files (`core/brain/stations.dart`, `core/brain/places.dart`, `core/data/for_you_data.dart`, `screens/for_you_setup.dart`).
- Failure and empty wording goes through `failure.dart` or the screen's own copy, in plain words: "None of your sources carry Bay Area stations. Nearby: Sacramento."
- Must work by remote on TV: every step reachable with arrows and OK.

## Left to the builder

- The exact table layout, and whether recognition results are stored per channel or per station.
- How markets are formed from coordinates (distance cut-off), within the rule "your city's stations first, nearest market next".
- How much of the place list to ship (all US places or those over a population size), as long as any city a person would name is there and the app does not grow by more than about 2 MB.
- Tests: recognition against a fake catalog with many naming styles, East/West choice, copies collapsing, a city with a missing network falling back once, Kids filtering, and the setup reachable by remote.
