# ADR 0004: profiles in attached files, and Kids mode

**Status:** accepted, 2026-10-31

**Context:** Each person needs their own favourites, watch history, resume points, followed teams and feed corrections, and everything else stays shared. Those five tables are used by about 40 queries across the Store, the brain and the screens, so a `profile_id` column would mean rewriting all of them, and any query that missed it would mix people's data in silence.

**Decision:** `star`, `watched`, `resume`, `follow` and `feed_vote` live in a per-profile file, `profiles/<id>.db`, attached to the connection as the schema `me`. SQLite resolves an unqualified name through `main` and then the attached files, so existing SQL needs no change. Only one profile is attached at a time. Switching detaches, attaches and calls `changed()`.

This was checked against the code and works, with these conditions:

- **The five tables must never exist in `main`.** SQLite looks there first, so an empty copy would hide everything in the attached file. Their `CREATE TABLE` lines left `_schema` for this reason. `openDb` runs that schema on every connection, including the importer's, so leaving them in would have emptied everyone's favourites the first time an import ran.
- **Migration 7 is two steps, not one transaction.** A commit across two WAL files is not atomic if the machine dies. Rows are copied into `profiles/1.db`, counted and checkpointed, and only then dropped from `main`. A crash in between repeats the copy, which is safe.
- **Other connections.** The importer and the guide compaction open with `profile: false`: they touch none of the five tables, and holding no profile file open means one can be deleted while they run. Isolates that run the brain use `openReader`, because `Scout` reads `watched` and `feed_vote`.
- **Everything that must hold for all people.** `forgetSource` now walks every profile through `eachProfile`, because source ids are reused and a star left in a closed profile could land on another account's channel. It also clears `title_info`.
- **Backups** still read `star` and `follow` by name, so they carry the open profile only, and the Backup page says so. A file with several profiles would have to restore a Kids profile without its PIN. The profile list, the PIN and the TMDB key are never in a backup.
- **Ids are never reused** (`AUTOINCREMENT`), so a file that Windows would not let go of cannot pass to a new person.
- **Detach needs no open transaction.** All transactions on the Store's connection are synchronous, so a switch cannot land inside one. `switchProfile` still checks `autocommit`.

The profile list and the PIN are in `main`, in `profile` and `kids_lock`, not in `pref`, because every preference goes into backups.

**Kids mode:** `item.adult` and `category.adult` hold the result of a word list (`lib/core/kids.dart`), and `category.kids_block` holds the groups the owner marks. A query-time word match would scan every row with no way to respect word boundaries, so the answer is stored. The importer writes it in the same transaction as the rows, so a Kids profile never sees a row before it is marked. `kidsSafe` is built into `liveVisible` and the media filters, and it reads the active profile from SQL, so the same query text works for everyone. For an ordinary profile the condition stops at its first term.

**Consequences:**

- Followed teams drive alerts and automatic recording, so those follow the open profile only.
- Reminders and recordings are shared. A Kids profile sees a clip only when its channel is still known and allowed, and reminders only for channels it may watch. A reminder for a game has no channel, so it stays.
- Kids mode is a filter on names, not a parental control. A word list misses channels that do not say what they are, and it hides innocent ones (Sex Education, Adult Swim). Names in languages it does not cover pass through.
- The PIN is four digits, so its salted hash falls to ten thousand guesses for anyone who can read the file. The lockout only protects the screen, and winding the system clock forward shortens it. Anyone with the Windows account can also open the database or delete it. An owner who forgets the PIN deletes the Kids profiles from an ordinary one, which clears it, and that is why one ordinary profile must always remain. If a Kids profile is the one open when the PIN is forgotten, the app has no way out, by design. The `active` column of `profile` then has to be changed by hand.
- A profile that is not Kids has no lock at all, including at the launch picker. If a Kids profile was not the last one open, a child can pick an ordinary one.
