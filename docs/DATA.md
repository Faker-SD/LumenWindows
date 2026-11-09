# Data

All data lives on the device, in the app support folder (see [RUNBOOK.md](RUNBOOK.md)). `lib/core/db.dart` holds the schema and every migration. Raw SQL, schema version 12.

## Main file: `vesper.db`

Shared by every profile.

| Table | Holds |
|---|---|
| `pref` | Settings |
| `source` | Each account or playlist, with no secrets |
| `source_guide` | Extra guides a source carries |
| `category` | Groups, per source and kind, with hidden and adult marks |
| `item` | Channels, movies and series in one table |
| `episode` | Episodes, fetched on demand |
| `listing` | Guide programmes, by guide id |
| `guide_name` | Names a guide gives its channels |
| `guide_offset` | Guide time per guide id |
| `guide_hint` | The best guide suggestion per unmatched channel |
| `game` | Sports schedule and scores, a cache of the feed |
| `capture` | Recordings and clips, told apart by `kind` (`recording` or `clip`, version 11, ADR 0012) |
| `reminder` | Programme reminders |
| `title_info` | Cached TMDB details |
| `tmdb_imdb` | Vesper Catalog's TMDB ids and the IMDb id of each, so a list asks TMDB for each id once. An empty IMDb id is asked again after a week. Nothing secret (ADR 0016) |
| `profile`, `kids_lock` | Profiles and the Kids PIN |
| `find` | The FTS5 search index |
| `station_mark` | What For You recognized in each channel: a local station, regional sports channel, national channel or network feed. Rebuilt after every import (`data/for_you_data.dart`) |

## Profile files: `profiles/<id>.db`

One per profile, attached as `me`, so unqualified table names reach whoever is open. These are `personTables`:

`star`, `watched`, `resume`, `follow`, `fav_sport`, `feed_vote`, `my_group`, `my_group_item`, `person_pref`, `for_you_part`, `for_you_pick`, `for_you_drop`, and Movies & Shows' `addon`, `addon_cache`, `watch_progress`, `watch_library`, `watch_up_next`, `watch_download`

Movies & Shows (ADR 0016): `addon` holds each addon's manifest and a hash of its link, never the link, which lives in the keystore. `addon_cache` keeps replies by request path, with the addon's own address replaced by a mark. `watch_progress` is where each film or episode stopped, and watched marks; the stream chosen is kept by name and release group, never its link. `watch_library` is the Saved list. `watch_up_next` remembers the next episode for Continue watching. `watch_download` is a film or episode kept on this PC (ADR 0019): the title's facts, the stream chosen by name and release group, the file's path, size and state, never its link. None of them is in backups yet. `person_pref` also holds, per show, the intro learned from the person's own skips, as `watch.intro.<show id>` = `{"from": ms, "to": ms}` (`data/skip_data.dart`), so it needs no new table and no schema change.

For You is My group `-1`, which `myGroups()` never lists. `for_you_part` holds each row's section and guesses, `for_you_pick` what the person added, `for_you_drop` the stations they took out, and `person_pref` their place and setup state. Backups carry `person_pref`, `for_you_pick` and `for_you_drop`; `for_you_part` is rebuilt.

They must never exist in the main file: SQLite looks there first, so an empty copy would hide everything in the attached one. Anything that must hold for everybody goes through `eachProfile`.

## Rules for `item`

- A refresh rewrites provider fields only. What the user sets sits in columns the importer's upsert never names: `custom_name`, `custom_number`, `place`, `shift_s`, `hidden`, and `category.my_pos`.
- `guide_how = 'manual'` is a hand-set guide link, and it survives every refresh.
- `title` is the cleaned name and `name` is the provider's line. Search and the adult word list read both.
- Copies of a movie or series share `title_key`, written `base|year`.
- `feed` is the normalized channel name. Only channels have one.
- `seen_at` drives the sweep: rows a refresh did not see are removed.

## Search index

`find` is rebuilt at the end of each import, from `title` and `name` for a source's items, plus one `show` row for each programme title still to air. It uses the `unicode61` tokenizer with diacritics removed and prefix indexes of 2 and 3 letters. Group names are not indexed. Channel search does not use FTS5 ranking, which costs about 100 ms a call on this data. See `searchChannels` in `data/title_data.dart`.

## Changing the schema

1. Add to `_schema` or `_personSchema` for a new table. Tables there use `IF NOT EXISTS`, so a new table needs no version bump.
2. A new column or index needs a migration in `_migrate` that bumps `user_version` and can run twice safely.
3. A migration that can lose user data is Tier 3. A new table for a person also goes in `personTables`, and in backups if it should travel.
4. Test it from the last version against a real file shape.

## What can be rebuilt

A refresh rebuilds everything from the provider except stars, history, follows, favorite sports, feed votes, My groups, channel edits and manual guide matches. Backups cover the most important of those, see [SECURITY.md](SECURITY.md).
