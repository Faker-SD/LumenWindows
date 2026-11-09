# ADR 0003: every sport in one game table

**Status:** accepted, 2026-10-31

**Context:** The owner wants every sport, and tennis has to be easy to find. The `game` table only described two teams. Tennis tournaments hold many matches between players, fight cards hold bouts, and golf and racing have a field with no sides at all.

**Decision:** Keep one `game` table and add `sport`, `kind` (team, duel or field), `event`, `round`, `draw`, set scores, `winner`, `leader` and `end_at`, in migration 5. The rows are only a cache of the score feed, so the migration clears them rather than converting them. `brain/scoreboard.dart` reads every reply shape, off the UI isolate for large replies. The feed stays the same public ESPN scoreboard, so no new provider or destination is added.

Sports the feed does not cover (boxing, darts, snooker, cycling and others) get a page built from the user's own channel names and guide listings, through `sportWords` in `brain/teams.dart`.

**Consequences:** About 66 competitions are asked for instead of 9, so requests are capped at 8 at a time, only leagues with something on are checked every minute, and all of today is checked every 30 minutes. Tennis and fight listings rarely carry a broadcaster, so the brain adds tournament and sport evidence at lower confidence, and says so in the reason it shows.
