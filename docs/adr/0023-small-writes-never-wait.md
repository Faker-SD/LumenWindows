# 0023: Lumen's own small writes never wait for an import

Accepted, 2027-01-01, after the owner opened Movies while his channels were being filed: a black page, still for over 15 seconds. His log had `database is locked` on the last page's write, then on the remembered ids', 8 seconds apart.

## Why

SQLite lets one connection write at a time. The importer holds the database for the whole of a list, so the channels appear at once and a Kids profile never sees a row unmarked. The screens' connection waited up to 8 seconds for each write, on the isolate that draws the window.

## Decision

- What Lumen writes by itself in the main file (settings through `setPref`, the last page, remembered TMDB ids, scores) goes through `LaterWrites` (`lib/core/data/later_data.dart`): tried at once without waiting, and when another connection is writing it is kept in order and tried every 400 ms. A setting that waits reads back as set.
- Reminders skip their turn while the database is taken.
- While an import runs, the screens' connection does no WAL checkpoint; the import's does.
- The importer, the schema and the migrations are as they were. What a person changes in a channel list (a name, a hidden group) still waits: it belongs to Live TV, and must land.
- A person's own tables are in another file and never waited.

## What it costs

A setting changed during an import and lost to a crash before it lands. Closing Lumen gives what waits up to two seconds.
