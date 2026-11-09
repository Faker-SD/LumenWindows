# 0007: One poster per title

## Why

A provider lists the same film across qualities, languages and categories. Each line was its own row, so a large account filled Movies and Series with duplicates. One account can hold 186,000 movies, so the fix has to stay paged and quick.

## Decision

- Each movie and series row stores `title_key`, `base|year`, worked out at import on the isolate. `sources/titles.dart` reads the name, and `library.dart` holds the SQL and `settleTitles`.
- `item.title` now holds the cleaned name for movies and series, as it already did for channels. `item.name` keeps the provider's line, so search and the adult word list still see everything the provider wrote.
- Nothing about a group is stored. Every list asks for the first copy of each title that the open profile may see, by the same filters as any other list. Hiding a copy or opening a Kids profile applies at once, with no summary table to fall out of step, and a Kids profile cannot see a count or badge that came from an adult copy.
- A list sorts by a column, and the first copy is the first by that column, so the sort's own index stops after one page. Copy-only reads (count, badge, art) run for the rows on the page.
- Provider marks come from a known list. A mark is only stripped for sure when it is boxed or piped (`|EN|`, `[EN]`). Unknown short names stay in the title, because `NCIS: New York` and `CSI: Miami` look just like marks. A false split shows a duplicate. A false merge hides a film.
- Rows from before this change get their keys on an isolate at the first launch. Until then each one is its own title.

## Left out

- A summary table per title. It would make deep pages quicker, but it would be one more place for a Kids filter to go wrong.
- Learning a provider's prefixes from how often they repeat. A prefix not on the list leaves copies apart, which is safe.
