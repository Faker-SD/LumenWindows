import 'package:flutter/material.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart' show MetaPreview;
import '../../core/data/subtitle_langs_data.dart';
import '../../core/engine.dart';
import '../../core/sources/stremio.dart' show AddonStream, AddonVideo;
import '../../core/store.dart';
import 'watch_player_deck.dart';
import 'watch_player_tracks.dart';
import 'watch_subtitle_picker.dart';

/// Movies & Shows' subtitles inside our movies player (the owner's call,
/// 2026-11-09): the addons are asked with the file's own name, size and hash,
/// so the closest release comes first; languages are listed with the person's
/// own first, with a search; and a choice is kept for the whole show. The
/// player's own Style column stays beside it.
class OurSubs extends ChangeNotifier {
  OurSubs(this._s, Engine e, {required this.meta, required this._streams, required WatchStream first, required String videoId}) : _deck = EngineDeck.over(e) {
    _deck.addListener(_moved);
    _open(first, videoId);
  }

  final Store _s;
  final EngineDeck _deck;
  final MetaPreview meta;
  List<WatchStream> _streams;

  /// The stream of Movies & Shows behind [url], when it is one of theirs.
  WatchStream? streamOf(String url) => _streams.where((w) => w.url == url).firstOrNull;

  /// The next episode's streams, so its subtitles match its file.
  set streams(List<WatchStream> all) => _streams = all;
  WatchTracks? _t;

  void _moved() {
    _t?.onDeck();
    notifyListeners();
  }

  /// What plays now, for Continue watching: the episode changes with Next.
  String videoId = '';
  AddonVideo? video;

  /// The stream playing now, for Download.
  WatchStream? playing;

  void _open(WatchStream ws, String videoId) {
    this.videoId = videoId;
    playing = ws;
    _t?.dispose();
    _t = WatchTracks(_s, _deck, type: meta.type, videoId: videoId, showId: meta.id, anime: animatedShow(meta))..addListener(notifyListeners);
    _t!.open(ws);
  }

  /// Another source, or the next episode, began in the player.
  void now(AddonStream st, AddonVideo? v) {
    final ws = _streams.where((w) => w.url == st.url).firstOrNull ??
        parseStreams({
          'streams': [
            {'url': st.url, 'name': st.name, 'title': st.title},
          ],
        }, addonId: 0, addonName: st.addon).firstOrNull;
    video = v ?? video;
    if (ws != null) _open(ws, v?.id ?? meta.id);
  }

  /// The languages and their subtitles, for the player's Subtitles sheet.
  /// [onOff]: Off also closes the sheet (the owner's ask, 2026-11-09).
  Widget picker({VoidCallback? onOff}) => ListenableBuilder(
    listenable: this,
    builder: (_, _) {
      final t = _t;
      if (t == null) return const SizedBox.shrink();
      final langs = _s.subLangs;
      return SubtitlePicker(tracks: _deck.subtitles, current: _deck.subtitleId, groups: t.groups, loading: !t.addonDone, wanted: t.wanted, onPick: (id) {
          // Closed first, so a slow track change never keeps the sheet up.
          if (id == null) onOff?.call();
          t.pickSubtitle(id);
        }, onAddon: t.pickAddon, order: langs.order, hidden: langs.hidden, most: _s.subMost);
    },
  );

  @override
  void dispose() {
    _deck.removeListener(_moved);
    _t?.dispose();
    _deck.dispose();
    super.dispose();
  }
}
