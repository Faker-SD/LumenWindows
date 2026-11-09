import 'watch_playing.dart';

// Learning a show's intro from the person's own jumps, so Skip intro can show
// on later episodes that have no chapter names and no skip-times answer.
//
// The rule, kept simple on purpose:
// - A jump forward the person makes, by a click on the timeline or by forward
//   presses, starts a run. Jumps that follow within [learnGap] of the last one,
//   from about where it landed, join the same run. A jump back moves the run's
//   end back.
// - The run ends after [learnGap] with no jump, or when the player closes.
// - It counts as an intro when it began in the first [learnWithin] of the
//   episode and moved forward by [learnShortest] to [learnLongest] in all.
// - Pressing Skip on a chapter or skip-times spot never goes through here, so
//   it is not learning.
// The newest intro learned for a show replaces the one before.

const learnWithin = Duration(minutes: 6);
const learnShortest = Duration(seconds: 30);
const learnLongest = Duration(minutes: 3);
const learnGap = Duration(seconds: 4);

// How far from the last landing a jump may start and still join the run, to
// allow for the second or two that played in between.
const _joinNear = Duration(seconds: 15);

class IntroLearner {
  Duration? _from;
  Duration? _to;
  DateTime? _last;

  /// The person jumped from [from] to [to] at [now]. Returns an intro when
  /// this jump ended an earlier run that counts as one.
  SkipSpot? seeked(Duration from, Duration to, DateTime now) {
    final joins = _last != null && now.difference(_last!) <= learnGap && (from - _to!).abs() <= _joinNear;
    final done = joins ? null : finish();
    if (joins) {
      _to = to;
    } else if (to > from && from < learnWithin) {
      _from = from;
      _to = to;
    } else {
      return done;
    }
    _last = now;
    return done;
  }

  /// The intro from a run that has gone quiet by [now], if it counts as one.
  SkipSpot? settle(DateTime now) => _last != null && now.difference(_last!) > learnGap ? finish() : null;

  /// Ends the run now, as when the player closes. The intro, if it counts as one.
  SkipSpot? finish() {
    final from = _from, to = _to;
    _from = _to = _last = null;
    if (from == null || to == null) return null;
    final moved = to - from;
    return from < learnWithin && moved >= learnShortest && moved <= learnLongest ? SkipSpot(SkipKind.intro, from, to) : null;
  }
}
