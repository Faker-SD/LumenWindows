# ADR 0014: Game highlights from YouTube, in WebView2

## Status

Accepted, 2026-11-03, by the owner, who asked for a finished game's highlights to play inside Vesper.

## Context

The owner wants a finished game's official highlights on its page. ESPN's summary carries videos for some leagues and none for others: the Champions League reply of 2026-11-03 had none. YouTube has them, but finding a video needs YouTube's search, which only answers with an API key, and YouTube's terms allow its videos to play only in its own player. Pulling the video stream out for mpv would break those terms, so it is not done.

## Decision

- The owner adds their own YouTube Data API v3 key under Settings, Highlights. It is kept in the system keystore, like the TMDB key, and never in SQLite, logs or backups.
- Official highlights searches for "home vs away highlights competition" (visitors first for North American sports) and takes the first video that may be embedded. One search per game while Vesper is open.
- That video plays in YouTube's own embedded player, ads included, inside the highlights card at the preview's size, in Windows' WebView2 through `webview_windows`. YouTube's embed only plays for a page with an address, so Vesper writes one small page (`highlights/player.html` in its support folder) that reads the video id from its own address, and serves it to WebView2 under the local name `vesper-highlights.example`. Popups are refused.
- Without a key, with no WebView2, or with no video found, the search opens in the default browser instead.
- Only on Windows. A TV build has no web view and no browser, so the card does not show there.

## Consequences

- One new dependency, Windows only. Android and Samsung builds leave it out.
- YouTube sees the owner's internet address and whatever its page records, as with any visit to youtube.com. SECURITY.md and Settings, Privacy say so.
- The first video is not always the official one. The search words favour it, and Open in browser is one press away.
- Each search uses some of the key's free daily allowance.
