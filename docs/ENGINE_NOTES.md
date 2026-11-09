# Engine notes

Moved here from the top of `lib/core/engine.dart` (2026-11-06) so that file has room to grow.

Fast start on heavy HLS
-----------------------
FFmpeg's HLS demuxer has no option to open one variant. Given a master
playlist it downloads every variant's playlist, one after another, opens the
first segment of each, and only then does mpv pick a stream. With many
variants that is the 20 seconds. The options that look relevant do not help:
`hls-bitrate` only chooses after the open, and `demuxer-lavf-o` has nothing
for it. So the only real fix is not handing it the master:

 1. For `.m3u8` URLs, fetch the master ourselves and open one variant's own
    playlist (see HlsMaster.choose). mpv has no adaptive switching, so the
    stream never used the others anyway. Quality in the More menu picks one.
 2. When a master must be opened whole (separate audio, or a film with
    subtitles), `demuxer-lavf-probe-info=nostreams` skips
    avformat_find_stream_info, which would otherwise read from every stream.
    Everything else keeps that probe: it fills in codec details, and one
    stream costs little.
 3. `demuxer-lavf-analyzeduration=2` caps the probe on plain MPEG-TS, where
    a teletext or subtitle stream that never yields data otherwise holds the
    start for the full 5 second default.

Channel changes
---------------
On an HLS source the master read in step 1 is the one network wait of ours in
a channel change. MasterCache reads the neighbouring channels' masters ahead,
so Up and Down skip that wait. A reconnect, a retry and a quality change never
use it: they always read the master again, because a saved variant URL can
carry a token that has since expired. A zap that lands on a stale one fails
like any other open, and the reconnect after it reads fresh.

Live rewind
-----------
media_kit turns on `cache-on-disk`. mpv then applies the byte limits to
packet metadata only, and the cache file grows for as long as a stream plays
(several GB an hour, per stream). So the cache is kept in memory, where
`demuxer-max-back-bytes` is a real limit, and BufferSize sets the window.
`force-seekable` lets mpv seek in live streams, which it otherwise refuses.

Passwords
---------
Stream URLs contain the password, and mpv prints the URL. Its output reaches
the log only with Detailed logging on, and only through `redact`.
