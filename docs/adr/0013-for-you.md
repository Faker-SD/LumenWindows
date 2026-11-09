# ADR 0013: For You, from the person's own channels and Vesper's own place list

## Status

Accepted, 2026-11-03, by the owner, who approved the design in `docs/superpowers/specs/2026-11-03-for-you-design.md` and decided Kids profiles have no For You.

## Context

The owner wants one built-in group that gathers what people actually watch: their own city's ABC, CBS, NBC and FOX, the regional sports channel for their teams, and the big national channels, ranked by where they live. Providers name the same station many ways (`KGO HD`, `ABC 7 San Francisco`, `US: ABC7 BAY AREA`), and many carry the same station several times. Vesper ships no channels (rule 6), and nothing about a person may leave the device (rule 9), so no geocoding or station lookup service.

## Decision

- Vesper carries its own lists, written for it from public facts: about 400 US cities with coordinates (`brain/places.dart`), about 730 TV stations by call sign, network and city, 35 regional sports channels with the teams they carry, and the national channels by part (`brain/stations.dart`). They change only with a Vesper update.
- `recognize()` (`brain/recognize.dart`) reads a channel's name and group and says what it is. Only a call sign, a distinctive on-air name, or a network with a city is sure. A network with only a number is a guess, shown under Maybe for you with the reason, and never played from Ch + and - (rule 11). Another country's channel is left alone.
- After every import the importer's connection marks every live channel on an isolate into `station_mark` (shared). Each person's For You is made from those marks, their place, what they added and removed, and the teams they follow, and is written into My group `-1` with `for_you_part` for its sections. Being a My group, it pages, moves and walks with Ch + and - through the code that already exists.
- Home is within 60 miles, other cities within 400 miles show under their own name, a regional channel joins within 150 miles or when it carries a followed team. A network's own feed shows only when no home station of that network does. Copies collapse to one row: the East or West feed that suits the person's time zone, then the best picture.
- Kids profiles have no For You anywhere.
- No schema version change: the new tables are created with `IF NOT EXISTS`. The later migrations moved to `db_later.dart`, a part of `db.dart`, to keep `db.dart` from growing.

## Consequences

- Stations in smaller markets that Vesper's list does not name are still found by network and city; a station named only by an unknown call sign is a guess until the list grows.
- Places outside the US get national channels only for now.
- For You's place, additions and removals travel in backups; the list itself is rebuilt after a restore.
- Wrong facts in the lists show as a wrong row in For You, which the person can remove; the lists are worth checking against public records as they grow.
