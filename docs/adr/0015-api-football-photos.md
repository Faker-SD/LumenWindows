# ADR 0015: Player photos from API-Football, with the owner's key

## Status

Accepted, 2026-11-04, by the owner, who asked for photos of the players ESPN has none of.

## Context

A game's lineups show ESPN's photo of each player, by the player's ESPN id. ESPN has photos of only some players: lesser leagues, young players and new signings often have none. FotMob has them but has no public API, so using it would mean reverse engineering its app (rule 2). API-Football (API-Sports) has an official, documented API with a photo for nearly every player. Its free plan allows 100 requests a day and limits the seasons a key may read; its squads endpoint does not depend on the season.

## Decision

- The owner adds their own free API-Football key under Settings, Player photos. It is kept in the system keystore, like the TMDB and YouTube keys, and never in SQLite, logs or backups.
- When ESPN's photo of a player fails, Vesper asks API-Football for that player's team: once for the team's id by its name, once for its squad. The player is matched by shirt number and family name. Each squad is kept for a week in `squads.json` in the support folder, so a team costs two requests a week.
- Vesper stops at 90 requests a day, under the free plan's 100. A key that is refused or used up shows the player's number, as before.
- Nothing else from API-Football is used yet. Injuries or predictions would be their own decision.

## Consequences

- No new package: the same `http` client as the other sources.
- API-Football sees the owner's internet address, the team names asked for, and the key. SECURITY.md says so.
- A team whose name API-Football spells differently is not found, and its players keep their numbers. The log says which team.
