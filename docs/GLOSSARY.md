# Glossary

| Word | Meaning |
|---|---|
| Brain (the file) | `CLAUDE.md`, which every session reads first |
| Brain (the feature) | `lib/core/brain`, which works out where to watch something |
| Source | An account or playlist the user added: `xtream`, `m3u`, `file`, `portal` or `tuner` |
| Item | One row of `item`: a channel, movie or series |
| Feed | A channel carrying a game. Also `item.feed`, a channel's normalized name |
| Group | A provider's category of channels or titles |
| My group | A group the user made |
| Guide id | A channel's id in a guide. Listings belong to it, not to a source |
| Guide link | How a channel reached its guide id, stored in `item.guide_how` |
| Listing | One programme in the guide |
| Title key | `base|year`, shared by copies of one film or show |
| Shelf code | A provider's prefix on a title, such as `4K-SC` or `AR-IN-S`. `readTitle` removes it |
| Placeholder channel | An event slot with nothing on it, such as "NO EVENT STREAMING" |
| Part | A piece of an import that can fail alone: channels, movies or series |
| Cushion | Seconds held before a live stream plays, which grows with each gap |
| Pane | A column of a page, `Pane0` |
| Dock | The glass controls over a film, `PlayerDock` |
| Tile | A small player in Multi |
| Preview | The silent stream on Live and Guide |
| Stage | A step in [ROADMAP.md](ROADMAP.md) |
| Owner | The founder of this project, who tests Vesper on their own desktop |
