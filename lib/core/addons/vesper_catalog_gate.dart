import 'dart:async';
import 'dart:collection';

const _busyAtOnce = 20;
const _second = Duration(seconds: 1);
const _perSecond = 36;
const _perSecondLater = 30;

/// Keeps Vesper under TMDB's limit of about 40 requests a second, so a full
// Home on a first start is never turned away, and lets 20 go at once. A request
// counts from when it is sent until a second after its answer, so however late
// it reaches TMDB, no second there sees more than the limit. What a person is
// waiting on, a title they opened or a page they scrolled to, goes ahead of
// rows filling in the background, and those leave a few places free for it.
class CatalogGate {
  final _clock = Stopwatch()..start();
  var _busy = 0;
  final _soon = Queue<Completer<void>>();
  final _later = Queue<Completer<void>>();
  final _ended = Queue<Duration>();
  Timer? _wake;

  Future<T> run<T>(Future<T> Function() f, {required bool soon}) async {
    final turn = Completer<void>();
    (soon ? _soon : _later).add(turn);
    _next();
    await turn.future;
    try {
      return await f();
    } finally {
      _busy--;
      _ended.add(_clock.elapsed);
      _next();
    }
  }

  void _next() {
    while (_busy < _busyAtOnce && (_soon.isNotEmpty || _later.isNotEmpty)) {
      final now = _clock.elapsed;
      while (_ended.isNotEmpty && now - _ended.first >= _second) {
        _ended.removeFirst();
      }
      final soon = _soon.isNotEmpty;
      if (_busy + _ended.length >= (soon ? _perSecond : _perSecondLater)) {
        if (_ended.isNotEmpty) {
          _wake ??= Timer(_ended.first + _second - now, () {
            _wake = null;
            _next();
          });
        }
        return;
      }
      _busy++;
      (soon ? _soon : _later).removeFirst().complete();
    }
  }
}
