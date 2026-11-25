import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:qr/qr.dart';
import 'package:window_manager/window_manager.dart';

import '../core/data/settings_data.dart';
import '../core/device.dart' show hasWindow, isTv;
import '../core/pair.dart';
import '../core/sync/vesper_account.dart';
import '../core/sync/vesper_sync.dart';
import '../ui/look.dart';

/// Opens a [PairScreen] on top of everything. It reports through [onAdded] as
/// `AddSourceForm` does, in the same tick the source is saved, because first
/// run swaps its form out the moment a source exists.
void showPairScreen(BuildContext context, {required void Function(Future<String?> import) onAdded}) {
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => PairScreen(onAdded: onAdded), transitionDuration: Duration.zero));
}

/// Sign in to the Vesper account from the phone (the owner's ask, 2026-11-24):
/// the phone's page takes the username and password, and this device signs in
/// with them as soon as they arrive, then syncs.
void showAccountPairScreen(BuildContext context, {VoidCallback? onSignedIn}) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => PairScreen(onAdded: (_) {}, account: true, onSignedIn: onSignedIn), transitionDuration: Duration.zero));
}

/// Seconds the code shows with no phone opening its page before the screen
/// says what usually stands in the way.
const pairHintAfter = 30;

enum _Stage { starting, showing, received, checking, stopped }

Future<PairServer?> _openOnNetwork(String page) async {
  final address = await findPairAddress();
  return address == null ? null : PairServer.start(address, page: page);
}

/// Shows the code, waits for the phone, then asks before anything is saved, so
/// nobody else on the Wi-Fi can add a source without this screen's Add.
class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.onAdded, this.open = _openOnNetwork, this.client, this.account = false, this.onSignedIn});
  final void Function(Future<String?> import) onAdded;

  /// Signs in to the Vesper account instead of adding a source.
  final bool account;
  final VoidCallback? onSignedIn;

  /// Null means this device has no network. Tests pass their own.
  final Future<PairServer?> Function(String page) open;
  final http.Client? client;
  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _cancelArea = FocusNode(canRequestFocus: false, skipTraversal: true);
  _Stage _stage = _Stage.starting;
  PairServer? _server;
  QrImage? _code;
  PairForm? _form;
  String? _note;
  Timer? _tick;
  Timer? _forget;
  int _run = 0;
  int _shown = 0;
  bool _hint = false;

  /// Set while this screen took Vesper out of full screen.
  bool _leftFull = false;

  int get _secondsLeft => _server == null ? 0 : _server!.expiresAt.difference(DateTime.now()).inSeconds + 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _set(_Stage stage, {String? note}) {
    if (!mounted) return;
    setState(() {
      _stage = stage;
      _note = note;
    });
    // Cancel rebuilds in place, but a button turning off can take focus with it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cancelArea.descendants.where((n) => n.canRequestFocus).firstOrNull?.requestFocus();
    });
  }

  void _dropSession() {
    _tick?.cancel();
    _forget?.cancel();
    unawaited(_server?.close());
    _server = null;
    _code = null;
    _form = null;
  }

  // The first time Vesper listens, Windows asks whether to allow it, and that
  // question can open behind TV mode's full screen window on a PC.
  Future<void> _leaveFullScreen() async {
    if (!isTv || !hasWindow || !Platform.isWindows || _leftFull) return;
    try {
      if (!await windowManager.isFullScreen() || !mounted) return;
      _leftFull = true;
      await windowManager.setFullScreen(false);
    } catch (_) {
      // No window to change, as in a test.
    }
  }

  void _backToFullScreen() {
    if (!_leftFull) return;
    _leftFull = false;
    // Going full screen can leave the window hidden, as main.dart says.
    windowManager.setFullScreen(true).then((_) => windowManager.show()).then((_) => windowManager.focus()).catchError((Object _) {});
  }

  Future<void> _start() async {
    final run = ++_run;
    _dropSession();
    _set(_Stage.starting);
    await _leaveFullScreen();
    if (!mounted || run != _run) return;
    final page = pairPage(bg: hexOf(Ink0.bg), card: hexOf(Ink0.solid), field: hexOf(Ink0.solidRaised), text: hexOf(Ink0.text), dim: hexOf(Ink0.dim), bad: hexOf(Ink0.live), account: widget.account);
    PairServer? server;
    String? problem;
    try {
      server = await widget.open(page);
      problem = server == null ? 'Vesper can\'t find a network on this device. Connect to the same Wi-Fi as your phone, then try again.' : null;
    } catch (_) {
      problem = 'Vesper could not open its page for your phone. Try again.';
    }
    if (!mounted || run != _run) return unawaited(server?.close());
    if (server == null) return _set(_Stage.stopped, note: problem);
    _server = server;
    // Byte mode on its own reads on the widest range of phones.
    _code = QrImage(QrCode(payload: QrPayload.fromTypedData(Uint8List.fromList(utf8.encode(server.url)))));
    _shown = 0;
    _hint = false;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final hint = ++_shown >= pairHintAfter && !(_server?.opened ?? true);
      if ((_secondsLeft <= 60 || hint != _hint) && mounted) setState(() => _hint = hint);
    });
    _set(_Stage.showing);
    unawaited(server.done.then((r) => _ended(run, r)));
  }

  void _ended(int run, PairResult r) {
    if (!mounted || run != _run) return;
    _tick?.cancel();
    _server = null;
    _code = null;
    switch (r.end) {
      case PairEnd.received when r.form?.account != null:
        unawaited(_signIn(r.form!.account!));
      case PairEnd.received:
        _form = r.form;
        // Left alone on this screen, the password doesn't stay in memory.
        _forget = Timer(pairLife, () {
          _form = null;
          _set(_Stage.stopped, note: 'That took a while, so Vesper let go of what your phone sent.');
        });
        _set(_Stage.received);
      case PairEnd.expired:
        _set(_Stage.stopped, note: 'This code has expired.');
      case PairEnd.tooManyTries:
        _set(_Stage.stopped, note: 'Vesper stopped listening after too many failed tries.');
      case PairEnd.closed:
        break;
    }
  }

  Future<void> _add() async {
    final form = _form;
    if (form == null) return;
    final s = context.storeOnce;
    if (s.sameSource(form.guess) != null) return _set(_Stage.received, note: 'This source is already in Vesper.');
    _set(_Stage.checking);
    final check = await checkGuess(form.guess, client: widget.client);
    if (!mounted || _form != form) return;
    if (!check.ok) return _set(_Stage.received, note: check.message);
    _forget?.cancel();
    _form = null;
    final nav = Navigator.of(context);
    final import = s.addChecked(form.guess, check, guides: [?form.guide]);
    nav.pop();
    widget.onAdded(import);
  }

  // An account form is not a source: there is nothing to look over, so it signs
  // in at once. A wrong password says so here, with a new code to try again.
  Future<void> _signIn(({String name, String password}) login) async {
    _set(_Stage.checking);
    final said = await context.storeOnce.signIn(login.name, login.password);
    if (!mounted) return;
    if (said != null) return _set(_Stage.stopped, note: said);
    final nav = Navigator.of(context);
    await VesperSync.running?.syncNow();
    if (!mounted) return;
    nav.pop();
    widget.onSignedIn?.call();
  }

  void _leave() => Navigator.of(context).maybePop();

  @override
  void dispose() {
    _run++;
    _dropSession();
    _backToFullScreen();
    _cancelArea.dispose();
    super.dispose();
  }

  Widget _cancel() => Focus(focusNode: _cancelArea, child: Action0('Cancel', onTap: _leave));

  Widget _title(String text) => Text(text, style: ts(30, w: FontWeight.w700));

  Widget _body(String text) => Text(text, style: ts(16, c: Ink0.dim));

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(
      children: [
        Text(label, style: ts(15, c: Ink0.dim)),
        const SizedBox(width: 24),
        Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: ts(15, w: FontWeight.w500))),
      ],
    ),
  );

  Widget _showing(PairServer server) {
    final left = _secondsLeft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(widget.account ? 'Sign in with your phone' : 'Add with your phone'),
        const SizedBox(height: 10),
        _body(widget.account ? 'Scan this code with your phone, then enter your Vesper username and password there.' : 'Scan this code with your phone, then enter your account there.'),
        const SizedBox(height: 10),
        _body('Your phone must be on the same Wi-Fi as this device.'),
        if (Platform.isWindows) ...[const SizedBox(height: 10), _body('If Windows asks about Vesper, tick both boxes and press Allow.')],
        const SizedBox(height: 22),
        Text('Can\'t scan it? Type this into your phone\'s browser:', style: ts(14, c: Ink0.faint)),
        const SizedBox(height: 4),
        Text(server.typedAddress, style: ts(14)),
        if (_hint) ...[
          const SizedBox(height: 18),
          Text('Phone can\'t open the page?', style: ts(15, w: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            Platform.isWindows
                ? 'Check the phone is on this Wi-Fi, not mobile data or a guest network. Windows may also be blocking Vesper: open Windows Security, then Firewall & network protection, then Allow an app through firewall, and tick both boxes next to Vesper.'
                : 'Check the phone is on this Wi-Fi, not mobile data or a guest network.',
            style: ts(14, c: Ink0.dim),
          ),
        ],
        if (left <= 60) ...[const SizedBox(height: 14), Text('This code closes in $left seconds.', style: ts(14, c: Ink0.dim))],
        const SizedBox(height: 22),
        _cancel(),
      ],
    );
  }

  Widget _received(PairForm form) {
    final busy = _stage == _Stage.checking;
    final failed = _note != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('Received from your phone'),
          const SizedBox(height: 10),
          _body(form.username == null ? 'Check this is yours, then press Add. Nothing is saved until you do.' : 'Check this is yours, then press Add. Nothing is saved until you do, and the password goes to your system keystore.'),
          const SizedBox(height: 18),
          Group0(children: [_detail('Server', form.server), if (form.username != null) _detail('Username', form.username!)]),
          if (failed) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_note!, style: ts(14.5, c: Ink0.live))),
          const SizedBox(height: 22),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              Action0(busy ? 'Checking' : (failed ? 'Try again' : 'Add'), main: true, onTap: busy ? null : _add),
              if (failed) Action0('Show a new code', onTap: _start),
              _cancel(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stopped() => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 480),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(widget.account ? 'Sign in with your phone' : 'Add with your phone'),
        const SizedBox(height: 10),
        _body(_note ?? ''),
        const SizedBox(height: 22),
        Wrap(spacing: 10, runSpacing: 10, children: [Action0('Show a new code', main: true, onTap: _start), _cancel()]),
      ],
    ),
  );

  Widget _content(BoxConstraints box) {
    final server = _server;
    final code = _code;
    final form = _form;
    if (_stage == _Stage.showing && server != null && code != null) {
      // As large as the window allows, for reading across a room.
      final wide = box.maxWidth >= box.maxHeight * 1.15;
      final side = max(220.0, wide ? min(box.maxHeight - 56, box.maxWidth * 0.52) : min(box.maxWidth - 56, box.maxHeight * 0.52));
      final plate = _QrPlate(code, side: side);
      final words = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: _showing(server));
      return wide
          ? Row(mainAxisSize: MainAxisSize.min, children: [plate, const SizedBox(width: 44), Flexible(child: words)])
          : Column(mainAxisSize: MainAxisSize.min, children: [plate, const SizedBox(height: 28), words]);
    }
    if ((_stage == _Stage.received || _stage == _Stage.checking) && form != null) return _received(form);
    if (_stage == _Stage.checking && widget.account) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2, color: context.accent)),
          const SizedBox(height: 18),
          _body('Signing in…'),
        ],
      );
    }
    if (_stage == _Stage.stopped) return _stopped();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2, color: context.accent)),
        const SizedBox(height: 24),
        _cancel(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: CallbackShortcuts(
      // A remote's Back is settled by TvFrame, which pops this route.
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _leave},
      child: Column(
        children: [
          const SizedBox(height: 34, child: DragToMoveArea(child: SizedBox.expand())),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => Center(child: SingleChildScrollView(padding: const EdgeInsets.all(28), child: _content(box))),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Dark squares on a light plate, the way every scanner expects, so the
/// quiet zone stands out from the dark page around it.
class _QrPlate extends StatelessWidget {
  const _QrPlate(this.code, {required this.side});
  final QrImage code;
  final double side;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR code to scan with your phone',
    image: true,
    // The countdown ticks beside it, and the code never changes.
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: side,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: Ink0.text, shape: squircle(18)),
          child: CustomPaint(painter: _QrPainter(code, MediaQuery.devicePixelRatioOf(context))),
        ),
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.code, this.ratio);
  final QrImage code;
  final double ratio;

  /// The standard's quiet zone, in squares, on each side.
  static const quiet = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final n = code.moduleCount;
    // Whole device pixels per square, or a phone's camera sees uneven edges.
    final cell = (size.shortestSide * ratio / (n + quiet * 2)).floorToDouble() / ratio;
    final x0 = ((size.width - cell * n) / 2 * ratio).roundToDouble() / ratio;
    final y0 = ((size.height - cell * n) / 2 * ratio).roundToDouble() / ratio;
    final ink = Paint()
      ..color = Ink0.bg
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      // Runs of dark squares draw as one, which leaves no seams.
      for (var x = 0; x < n; x++) {
        if (!code.isDark(y, x)) continue;
        final from = x;
        while (x + 1 < n && code.isDark(y, x + 1)) {
          x++;
        }
        canvas.drawRect(Rect.fromLTWH(x0 + from * cell, y0 + y * cell, (x - from + 1) * cell, cell), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.code != code || old.ratio != ratio;
}
