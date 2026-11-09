import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;
import 'package:vesper/core/addons/streams.dart';
import 'package:vesper/core/data/play_data.dart' show StreamStats;
import 'package:vesper/screens/watch/watch_player_deck.dart';

// A stand-in for the Movies & Shows player's engine: nothing plays, and a test
// moves it along by hand.

class FakeDeck extends WatchDeck {
  final opens = <(String?, Duration?)>[];
  final seeks = <Duration>[];
  int toggles = 0;
  String? pickedSubtitle = 'none yet';
  String? pickedAudio;
  bool gone = false;

  @override
  Future<void> open(WatchStream s, String title, {Duration? from}) async {
    opens.add((s.url, from));
    started = false;
    failed = false;
    ended = false;
    notifyListeners();
  }

  @override
  Future<void> togglePlay() async {
    toggles++;
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration to) async {
    seeks.add(to);
    at(to);
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
    notifyListeners();
  }

  @override
  Future<void> setAudio(String id) async {
    pickedAudio = id;
    audioId = id;
  }

  @override
  Future<void> setSubtitle(String? id) async {
    pickedSubtitle = id;
    subtitleId = id;
  }

  final added = <(String, String, String?)>[];
  double speed = 1;
  Duration subDelay = Duration.zero;
  Duration audioDelay = Duration.zero;
  bool night = false;
  BoxFit fit = BoxFit.contain;
  double? subtitleSize;

  @override
  Future<void> addSubtitle(String key, String url, {String? language}) async {
    added.add((key, url, language));
    subtitleId = key;
  }

  @override
  Future<void> setSpeed(double v) async => speed = v;
  @override
  Future<void> setSubtitleDelay(Duration d) async => subDelay = d;
  @override
  Future<void> setAudioDelay(Duration d) async => audioDelay = d;
  @override
  Future<void> setNight(bool on) async => night = on;
  @override
  Future<StreamStats> stats() async => const StreamStats(width: 1920, height: 1080, codec: 'hevc');
  @override
  Widget view(SubtitleViewConfiguration subtitles, {BoxFit fit = BoxFit.contain}) {
    this.fit = fit;
    subtitleSize = subtitles.style.fontSize;
    return const ColoredBox(color: Colors.black);
  }

  void play(Duration at, Duration len) {
    started = true;
    playing = true;
    time.value = WatchTime(position: at, duration: len);
    notifyListeners();
  }

  void at(Duration p) => time.value = WatchTime(position: p, duration: time.value.duration);

  void fail() {
    failed = true;
    notifyListeners();
  }

  void end() {
    ended = true;
    playing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    gone = true;
    super.dispose();
  }
}
