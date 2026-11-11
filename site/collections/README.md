# Shared collections

Every file here can be installed by anyone who uses the page, from
Marketplace → Collections → Community collections.

1. Put the collection's file here, as it comes: Vesper's own export
   (Settings → Look → Collections → Copy all), or a Nuvio collections
   export (`nuvio-collections-*.json`).
2. Add it to `collections` in `../marketplace.json`:

```json
{
  "title": "Horror Collections",
  "by": "Kosch",
  "home": "https://koschsguide.pages.dev/collections/",
  "about": "Horror shows and films by decade, studio and sub-genre.",
  "tags": ["horror", "movies", "shows"],
  "image": "",
  "file": "collections/kosch-horror.json"
}
```

3. Commit and push. The page reads the list each time it opens.

Only share collections their makers share publicly, and keep `by` and
`home` so they get the credit.
