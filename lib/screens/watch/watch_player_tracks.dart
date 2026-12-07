import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/stremio.dart' show MetaPreview;
import '../../core/addons/watch_subtitles.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/player_prefs.dart';
import '../../core/store.dart';
import 'watch_download_play.dart' show savedSubtitles;
import 'watch_player_deck.dart';

/// Turns on audio and subtitles for each stream the player opens, from the
/// Playback page's languages or the show's own choice, and keeps a change the
/// person makes for the whole show. Also holds the addons' subtitles for the
/// stream, in memory only.
/// An anime, or another animated show: by its genres or the anime lists' ids it carries.
bool animatedShow(MetaPreview m) => m.id.startsWith('kitsu:') || m.id.startsWith('mal:') || m.id.startsWith('anilist:') || m.genres.any((g) => const {'anime', 'animation'}.contains(g.toLowerCase()));

class WatchTracks extends ChangeNotifier {
  WatchTracks(this._s, this._d, {required this.type, required this.videoId, required this.showId, this.anime = false});

  /// Anime: Japanese audio first, unless the show's own choice says otherwise (the owner, 2026-12-02).
  final bool anime;
  final Store _s;
  final WatchDeck _d;
  final String type;
  final String videoId;
  final String showId;

  /// Every addon's subtitles for this stream, closest to its release first.
  List<AddonSubtitle> addon = const [];
  bool addonDone = false;
  String? _release;
  bool _audioDone = false;
  bool _subsDone = false;
  bool _gone = false;
  int _gen = 0;

  /// The language to put first in the list.
  ContentLanguage? get wanted => languageOf(_s.watchPref(showSubtitlesPref(showId))) ?? wantedLanguage(_s.pref(subtitleLanguagePref));

  List<SubtitleGroup> get groups => groupSubtitles(addon, release: _release, wanted: wanted);

  /// Starts over for stream [s], asking the addons for its subtitles.
  void open(WatchStream s) {
    final gen = ++_gen;
    _release = releaseName(s);
    addon = const [];
    addonDone = false;
    _audioDone = false;
    _subsDone = false;
    // A downloaded file's own saved subtitles come first, and need no internet.
    var saved = const <AddonSubtitle>[];
    var online = const <AddonSubtitle>[];
    void show() {
      addon = [...saved, ...rankSubtitles(online, release: _release)];
      _apply();
      notifyListeners();
    }

    unawaited(
      savedSubtitles(s).then((found) {
        if (_gone || gen != _gen || found.isEmpty) return;
        saved = found;
        show();
      }),
    );
    unawaited(
      _s.loadSubtitles(type, videoId, s, (found, done) {
        if (_gone || gen != _gen) return;
        online = found;
        addonDone = done;
        show();
      }).catchError((_) {
        if (_gone || gen != _gen) return;
        addonDone = true;
        _apply();
      }),
    );
  }

  /// The deck moved on. Once the stream has started its tracks are known.
  void onDeck() => _apply();

  void _apply() {
    if (!_d.started) return;
    if (!_audioDone) {
      _audioDone = true;
      final tracks = [for (final t in _d.audio) (t.id, t.lang)];
      final own = _s.watchPref(showAudioPref(showId));
      // an animated show with a Japanese track plays it, unless the show was set otherwise
      final id = (own == null && anime ? chooseAudio(tracks, show: 'ja') : null) ?? chooseAudio(tracks, show: own, global: _s.pref(audioLanguagePref));
      if (id != null && id != _d.audioId) unawaited(_d.setAudio(id));
    }
    if (_subsDone) return;
    final c = chooseSubtitle(
      // the film's own (built in) first, always (the owner, 2026-12-07): one not saying its language says it in its
      // title ("English SDH"); a forced one (signs only) after the full ones
      embedded: [
        for (final t in [..._d.subtitles.where((t) => !_forced(t)), ..._d.subtitles.where(_forced)])
          (t.id, (t.lang == null || t.lang!.isEmpty || t.lang == 'und') ? languageInTitle(t.title ?? t.label) : t.lang),
      ],
      addon: addon,
      addonDone: addonDone,
      show: _s.watchPref(showSubtitlesPref(showId)),
      global: _s.pref(subtitleLanguagePref),
      auto: _s.pref(subtitleAutoPref) == '1',
    );
    if (c is SubtitleWait) return;
    _subsDone = true;
    switch (c) {
      case SubtitleOff():
        unawaited(_d.setSubtitle(null));
      case SubtitleTrackPick(:final id):
        if (id != _d.subtitleId) unawaited(_d.setSubtitle(id));
      case SubtitleAddonPick(:final subtitle):
        unawaited(_d.addSubtitle(subtitle.key, subtitle.url, language: subtitle.lang));
      case SubtitleWait() || SubtitleLeave():
        break;
    }
  }

  static bool _forced(WTrack t) => '${t.title ?? ''} ${t.label}'.toLowerCase().contains('forced');

  void pickAudio(String id) {
    _audioDone = true;
    unawaited(_d.setAudio(id));
    final lang = _d.audio.where((t) => t.id == id).firstOrNull?.lang;
    if (lang != null) _s.setWatchPref(showAudioPref(showId), lang.toLowerCase());
  }

  /// One of the stream's own tracks, or null for off.
  void pickSubtitle(String? id) {
    _subsDone = true;
    unawaited(_d.setSubtitle(id));
    final lang = id == null ? subtitlesOff : _d.subtitles.where((t) => t.id == id).firstOrNull?.lang?.toLowerCase();
    if (lang != null) _s.setWatchPref(showSubtitlesPref(showId), lang);
  }

  void pickAddon(AddonSubtitle a) {
    _subsDone = true;
    unawaited(_d.addSubtitle(a.key, a.url, language: a.lang));
    _s.setWatchPref(showSubtitlesPref(showId), a.lang);
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
