# ADR 0008: import in parallel, with a hand-written guide reader

## Status

Accepted, 2026-11-01.

## Context

A real account of about 57,000 channels, 186,000 movies and 50,000 series failed: series hit a 90 second limit on the whole download, and that stopped everything after it, guide included. It also ran one step at a time on one core, while the owner's PC has 24. A fake account of that size took 32.6 seconds with no network delay. Of that, about 5 seconds was rescanning rows for adult words after each list, and about 8 seconds was the XML library reading the guide.

## Decision

- Channels, movies, series and the guide start together, so the wait is the longest one rather than the sum.
- Each list is fetched and read on its own isolate, and large lists spread title reading across cores. Results return through `Isolate.exit`, so nothing is copied.
- One isolate writes the lists. The guide writes from its own connection in short transactions, so waiting on the network never holds the database.
- Each row carries its adult and no-guide marks as it is written.
- A part that fails goes again alone once the others finish. If it fails again the rest still lands, and the source reports which part and why.
- A reply gets 3 minutes to start, then may run as long as data keeps arriving, up to 60 seconds apart.
- The guide is read by a small hand-written parser. The `xml` package is no longer a direct dependency.

## Consequences

The same account takes about 15 seconds of Vesper's own work, and the real one took about 2 minutes end to end. The floor is about 7 seconds of SQLite writing, because one file has one writer.

Four requests run at once against a provider, which has not been tested widely. Retrying alone covers a provider that minds. The parser covers only what guides use: a truncated file reports an error and keeps what came before, and a test splits a sample guide at every position.

Reverse by restoring the sequential `xtream()` and the `xml` package. Nothing stored changes.
