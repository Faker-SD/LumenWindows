import 'dart:async';

import 'package:vesper/core/addons/skip_times.dart';
import 'package:vesper/core/addons/watch_cast.dart';
import 'package:vesper/core/data/addon_data.dart';
import 'package:vesper/core/data/filler_data.dart';
import 'package:vesper/core/data/release_data.dart';
import 'package:vesper/screens/watch/watch_player.dart' show popOutWindowChoice;
import 'package:vesper/screens/watch/watch_preview.dart';

import 'watch_fake_preview.dart';

/// Every test file runs through this. The addons each profile starts with and
/// the skip-times list stay off, so a test reaches only what it means to and
/// never the network. A hover card's preview plays through a stand-in.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  watchStartersOn = false;
  skipTimesOn = false;
  // Who is in an episode is asked of TMDB only by a test that means to.
  watchCastOn = false;
  watchReleaseOn = false;
  watchFillerOn = false;
  // A hover card's preview never needs libmpv in a test.
  makePreviewDeck = FakePreviewDeck.new;
  // Pop out stays inside Vesper, as on every device but a Windows PC. The
  // pop-out's own window is a second Vesper, which a test stands in for.
  popOutWindowChoice = false;
  await testMain();
}
