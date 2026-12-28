import 'dart:async';

import 'lights.dart';

/// Tells the room's lights how a player is doing: opened, paused, gone. It only asks the player's own page what it shows,
/// so the engine isn't touched.
class LightsWatch {
  LightsWatch({required bool film, required bool Function() playing}) {
    unawaited(Lights.i.playing(this, film: film));
    var still = 0;
    _look = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (playing()) {
        if (still >= 3) unawaited(Lights.i.playing(this, film: film));
        still = 0;
        // once it's a pause, not a jump's moment
      } else if (++still == 3) {
        Lights.i.paused(this);
      }
    });
  }
  late final Timer _look;

  void stop() {
    _look.cancel();
    Lights.i.over(this);
  }
}
