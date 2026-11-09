# ADR 0018: Team colours on game cards, and schema version 12

## Status

Accepted, 2026-11-07, at the owner's request: the Sports work from the Live and Sports handoff comes into Vesper 1.0.1.

## Context

Game cards on a PC gain a picture band: the two teams split on their own colours with their crests. The score feed already sends each team's main colour, but the `game` table had nowhere to keep it.

## Decision

- `game` gains `home_color` and `away_color`, six hex digits from the feed's `team.color`, null for players and for teams with none (`_color` in `scoreboard.dart`).
- Schema version 12 (`_addTeamColors` in `db.dart`). Each column is checked before it is added, so the step can run twice.
- Nothing is lost: `game` is only a cache of the score feed, refilled on the next score request.
- Nothing new leaves the device: the colours come in the same reply as the scores.

## Consequences

A card shows plain colours made from the team's name until the next score request fills the columns.
