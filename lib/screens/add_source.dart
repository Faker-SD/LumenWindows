import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/data/backup_data.dart';
import '../core/data/settings_data.dart';
import '../core/data/source_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'pair_screen.dart';
import 'source_page.dart' show pickLocalFile;

/// The ways in. One shows at a time, and pasting comes first because a link
/// alone is usually enough.
enum AddWay { paste, signIn, portal, tuner, file, backup }

const _wayNames = {
  AddWay.paste: 'Paste a link',
  AddWay.signIn: 'Xtream login',
  AddWay.portal: 'MAC portal',
  AddWay.tuner: 'Antenna tuner',
  AddWay.file: 'Playlist file',
  AddWay.backup: 'Backup',
};

const _gap = 12.0;
const _mainW = 176.0;

Future<void> showAddSource(BuildContext context, {AddWay way = AddWay.paste}) => showDialog(
  context: context,
  builder: (d) => AlertDialog(
    title: Text('Add a source', style: ts(21, w: FontWeight.w600)),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: AddSourceForm(way: way, onAdded: (_) => Navigator.of(d).pop(), onCancel: () => Navigator.of(d).pop()))),
  ),
);

/// Every way of adding a source. Nothing is saved until it passes a check.
/// `onAdded` gets the running import, which finishes in the background.
class AddSourceForm extends StatefulWidget {
  const AddSourceForm({super.key, required this.onAdded, this.onCancel, this.way = AddWay.paste, this.client, this.onAccount});
  final void Function(Future<String?> import) onAdded;
  final VoidCallback? onCancel;

  /// Sign in to a Vesper account, as the first way in, on the welcome (the
  /// owner, 2026-11-17): the account brings the sources with it.
  final VoidCallback? onAccount;
  final AddWay way;

  /// For tests, which never reach a server.
  final http.Client? client;
  @override
  State<AddSourceForm> createState() => _AddSourceFormState();
}

class _AddSourceFormState extends State<AddSourceForm> {
  final _paste = TextEditingController();
  final _server = TextEditingController();
  final _portal = TextEditingController();
  final _tuner = TextEditingController();
  final _file = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _mac = TextEditingController();
  final _name = TextEditingController();
  final _guides = <TextEditingController>[];
  final _ghost = TextEditingController(text: ' ');
  final _ghostFocus = FocusNode(skipTraversal: true, canRequestFocus: false);
  late AddWay _way = widget.way;
  SourceGuess _guess = const SourceGuess(GuessKind.empty);
  bool _busy = false;
  String? _error;
  String? _restored;
  bool _restoreFailed = false;

  bool get _wantsLogin => _way == AddWay.paste && _guess.kind == GuessKind.server;

  bool get _takesGuide => switch (_way) {
    AddWay.paste => _guess.kind != GuessKind.empty && _guess.kind != GuessKind.unknown,
    AddWay.backup => false,
    _ => true,
  };

  // A playlist usually wants one, so the box is already there. Everything else
  // keeps it out of sight until asked for.
  bool get _guideOpen => _way == AddWay.file || (_way == AddWay.paste && (_guess.kind == GuessKind.playlist || _guess.kind == GuessKind.file));

  void _read(String text) => setState(() {
    _guess = guessSource(text);
    _error = null;
  });

  void _pick(AddWay way) => setState(() {
    _way = way;
    _error = null;
    _restored = null;
  });

  Future<void> _browse() async {
    final path = await pickLocalFile(context, title: 'Choose a playlist', ends: const {'.m3u', '.m3u8', '.txt'});
    if (path == null) return;
    setState(() {
      _way == AddWay.paste ? _paste.text = path : _file.text = path;
      if (_way == AddWay.paste) _guess = guessSource(path);
    });
  }

  Future<void> _browseGuide(TextEditingController into) async {
    final path = await pickLocalFile(context, title: 'Choose a guide file', ends: const {'.xml', '.gz', '.xmltv'});
    if (path != null) setState(() => into.text = path);
  }

  Future<void> _restore() async {
    final s = context.storeOnce;
    final path = await pickLocalFile(context, title: 'Choose a backup', ends: const {'.json'});
    if (path == null) return;
    final r = await s.importBackup(path);
    if (!mounted) return;
    setState(() {
      _restored = r.summary;
      _restoreFailed = r.error != null;
    });
  }

  SourceGuess _built() => switch (_way) {
    AddWay.signIn => loginGuess(_server.text, _user.text, _pass.text),
    AddWay.portal => portalGuess(_portal.text, _mac.text),
    AddWay.tuner => tunerGuess(_tuner.text),
    AddWay.file => fileGuess(_file.text),
    _ => _wantsLogin ? _guess.withLogin(_user.text, _pass.text) : _guess,
  };

  List<String> _guideTexts() => [
    for (final c in _guides)
      if (c.text.trim().isNotEmpty) c.text.trim(),
  ];

  Future<void> _go() async {
    final s = context.storeOnce;
    if (_wantsLogin && (_user.text.trim().isEmpty || _pass.text.isEmpty)) return setState(() => _error = 'Enter your username and password.');
    final g = _built();
    if (g.kind == GuessKind.empty || g.kind == GuessKind.unknown) return setState(() => _error = g.problem ?? 'Paste a link or a server address first.');
    final guides = _takesGuide ? _guideTexts() : const <String>[];
    for (final text in guides) {
      final problem = guideProblem(text);
      if (problem != null) return setState(() => _error = problem);
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    void stop(String why) => setState(() {
      _busy = false;
      _error = why;
    });
    if (await s.sameSourceNow(g) != null) {
      if (mounted) stop('This source is already in Vesper.');
      return;
    }
    final check = await checkGuess(g, client: widget.client);
    if (!mounted) return;
    if (!check.ok) return stop(check.message);
    final targets = <String>[];
    for (final text in guides) {
      final target = guideTarget(text);
      final found = target == null ? const SourceCheck(false, 'That guide link does not look right.') : await checkGuide(target, client: widget.client);
      if (!mounted) return;
      if (!found.ok) return stop('Your guide did not pass: ${found.message}');
      targets.add(target!);
    }
    widget.onAdded(s.addChecked(g, check, guides: targets, name: _name.text));
  }

  String? _hint() => switch (_guess.kind) {
    GuessKind.account => 'Account link: ${_guess.username} on ${_guess.hostName}. The password goes to your system keystore, and the link is not kept.',
    GuessKind.playlist => 'Playlist link. Vesper will check it before saving.',
    GuessKind.server => 'Server address. Enter your login to continue.',
    GuessKind.file => 'Playlist file on this PC.',
    GuessKind.unknown => _guess.problem,
    _ => null,
  };

  @override
  void dispose() {
    for (final c in [_paste, _server, _portal, _tuner, _file, _user, _pass, _mac, _name, _ghost, ..._guides]) {
      c.dispose();
    }
    _ghostFocus.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController c, {bool secret = false, ValueChanged<String>? onChanged, Widget? after}) => TvField(
    child: TextField(
      controller: c,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: false,
      onChanged: onChanged,
      onSubmitted: (_) => _busy ? null : _go(),
      style: ts(15),
      decoration: InputDecoration(labelText: label, fillColor: Ink0.raised, suffixIcon: after),
    ),
  );

  /// Two boxes that belong together, side by side, so the form stays short.
  Widget _pair(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      const SizedBox(width: _gap),
      Expanded(child: b),
    ],
  );

  Widget _browseKey(VoidCallback onTap) => IconButton(tooltip: 'Browse for a file', onPressed: onTap, icon: const Icon(Icons.folder_open_rounded, size: 19));

  /// The one line of words a way has room for: what went wrong, or else what to
  /// do. Two lines at most, so it never pushes the boxes out of the pane.
  (String, Color)? _note() {
    if (_error != null) return (_error!, Ink0.live);
    if (_way == AddWay.backup && _restored != null) return (_restored!, _restoreFailed ? Ink0.live : Ink0.good);
    final text = switch (_way) {
      AddWay.paste => _hint(),
      AddWay.portal => 'The portal address from your provider, and the MAC address it was set up for.',
      AddWay.tuner => 'An HDHomeRun style antenna tuner on your network. Vesper asks only the address you enter.',
      AddWay.backup => 'A backup brings back your settings and followed teams. It holds no sign-ins, so add your source too, then restore again for stars and matches.',
      _ => null,
    };
    return text == null ? null : (text, _way == AddWay.paste && _guess.kind == GuessKind.unknown ? Ink0.live : Ink0.dim);
  }

  Widget _noteLine((String, Color) n) => Text(n.$1, maxLines: _way == AddWay.backup ? 4 : 2, overflow: TextOverflow.ellipsis, style: ts(14, c: n.$2));

  /// The boxes of the way picked, top to bottom. The note goes under the first
  /// box when it explains what was typed there, and above the boxes otherwise.
  List<Widget> _rows() {
    final note = _note();
    final explainsBox = _way == AddWay.paste && _error == null;
    return [
      if (note != null && !explainsBox) _noteLine(note),
      ...switch (_way) {
        // Masked once it is known to hold a password. A TV box has no folder of playlists to browse.
        AddWay.paste => [
          _field('Paste a playlist link, account link or server address', _paste, secret: _guess.kind == GuessKind.account, onChanged: _read, after: isTv ? null : _browseKey(_browse)),
          if (note != null && explainsBox) _noteLine(note),
          if (_wantsLogin) _pair(_field('Username', _user), _field('Password', _pass, secret: true)),
        ],
        AddWay.signIn => [_field('Server', _server), _pair(_field('Username', _user), _field('Password', _pass, secret: true))],
        AddWay.portal => [_pair(_field('Portal address', _portal), _field('MAC address', _mac, secret: true))],
        AddWay.tuner => [_field('Tuner address, such as 192.168.1.50', _tuner)],
        AddWay.file => [_field('Playlist file', _file, after: isTv ? null : _browseKey(_browse))],
        AddWay.backup => <Widget>[],
      },
      if (_takesGuide) _extras(),
    ];
  }

  /// The tallest any way gets, two lines of note and three rows of boxes, drawn
  /// unseen and untouchable. Only its size is used.
  Widget _tallest() {
    // A real box, filled in, as the tallest a box gets: its label floats and
    // keeps room for it. Only a real one measures exactly like the others.
    Widget box() => TextField(
      controller: _ghost,
      focusNode: _ghostFocus,
      readOnly: true,
      style: ts(15),
      decoration: InputDecoration(labelText: ' ', fillColor: Ink0.raised, suffixIcon: isTv ? null : _browseKey(() {})),
    );
    return ExcludeFocus(
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(' \n ', maxLines: 2, style: ts(14)), for (var i = 0; i < 3; i++) ...[const SizedBox(height: _gap), box()]],
            ),
          ),
        ),
      ),
    );
  }

  /// The name and one guide, on one row. More guides can be added later from
  /// the source's own page, where there is room for a list of them.
  Widget _extras() {
    if (_guides.isEmpty && _guideOpen) _guides.add(TextEditingController());
    final guide = _guides.isEmpty ? null : _guides.first;
    return _pair(
      _field('Name (optional)', _name),
      guide != null
          ? _field('Guide link (optional)', guide, after: isTv ? null : _browseKey(() => _browseGuide(guide)))
          : Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton.icon(onPressed: () => setState(() => _guides.add(TextEditingController())), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add a guide')),
              ),
            ),
    );
  }

  Widget _main() => switch (_way) {
    AddWay.backup => Action0('Choose a backup', main: true, onTap: _restore),
    // Left live while checking, so a remote's focus stays here for the answer.
    _ => Action0(_busy ? 'Checking' : 'Check and add', main: true, onTap: _busy ? () {} : _go),
  };

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (widget.onAccount case final account?) Tag('Sign in', icon: Icons.person_rounded, onTap: account),
          for (final way in AddWay.values) ...[
            // A TV box has no folder of playlists to browse.
            if (way != AddWay.file || !isTv) Tag(_wayNames[way]!, on: _way == way, onTap: () => _pick(way)),
            // Where Sign in is offered (the welcome), the code signs in to the
            // Vesper account from the phone (the owner's ask, 2026-11-24).
            if (way == AddWay.paste)
              Tag('QR code', icon: Icons.qr_code_2_rounded, onTap: () => widget.onAccount != null ? showAccountPairScreen(context) : showPairScreen(context, onAdded: widget.onAdded)),
          ],
        ],
      ),
      const SizedBox(height: 16),
      TvStart(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6),
              // Every way gets the room of the tallest, so the buttons stay put when
              // you switch between them, and nothing has to scroll, on a TV least of
              // all. The room is measured from an unseen copy of that tallest way.
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, row) in _rows().indexed) ...[if (i > 0) const SizedBox(height: _gap), row],
                      ],
                    ),
                  ),
                  // After the real boxes, so anything finding the first box finds a real one.
                  _tallest(),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text('Passwords and MAC addresses stay in your system keystore.', style: ts(12.5, c: Ink0.faint)),
            const SizedBox(height: 10),
            Row(
              // Straight under the boxes on a TV, or Down passes it by.
              mainAxisAlignment: isTv ? MainAxisAlignment.start : MainAxisAlignment.end,
              children: [
                if (widget.onCancel != null) ...[TextButton(onPressed: widget.onCancel, child: const Text('Cancel')), const SizedBox(width: 8)],
                // Wide enough for every label, so Cancel doesn't slide when it changes.
                ConstrainedBox(constraints: const BoxConstraints(minWidth: _mainW), child: Align(alignment: isTv ? Alignment.centerLeft : Alignment.centerRight, widthFactor: 1, child: _main())),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}
