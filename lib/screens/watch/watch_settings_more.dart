part of 'watch_settings.dart';

// Movies & Shows settings: You, Services and System, as Nuvio's (the owner's
// ask, 2026-11-10). Only what Vesper can really do is here: no account, watch
// party, crash reports, Discord or OpenGL switch.

/// You: Account, Edit profile and Switch profile, as Nuvio's. Account and
/// Edit profile open inside Settings, with a back arrow.
class _You extends StatefulWidget {
  const _You();
  @override
  State<_You> createState() => _YouState();
}

class _YouState extends State<_You> {
  String? _sub;

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final p = s.openProfile;
    void back() => setState(() => _sub = null);
    if (_sub == 'account') return WatchAccount(onBack: back);
    if (_sub == 'edit') return WatchEditProfile(id: p.id, onBack: back);
    final a = s.accountNow;
    return _Folds(
      'You',
      'Your account, and the profile in use.',
      [
        _Part('account', Icons.person_rounded, 'Account', a == null ? 'Sign in to keep every device the same' : 'Signed in as ${accountName(a.email)}', onTap: (_) => setState(() => _sub = 'account')),
        _Part('edit', Icons.edit_rounded, 'Edit profile', 'Name, picture and PIN lock for ${p.name}', onTap: (_) => setState(() => _sub = 'edit')),
        _Part('switch', Icons.people_alt_rounded, 'Switch profile', 'Change to a different profile, or add one', onTap: (c) => showWhoIsWatching(c)),
      ],
      top: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            WatchProfileFace(p, size: 64),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: wt(20, w: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(p.kids ? 'Kids profile, in use now' : 'In use now', style: wt(13.5, c: W0.text3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Services: keys for other sites, and Trakt.
class _Services extends StatelessWidget {
  const _Services();
  @override
  Widget build(BuildContext context) => const _Folds('Services', 'Other sites Vesper can use with your own keys.', [
    _Part('integrations', Icons.link_rounded, 'Integrations', 'Ratings from MDBList, and your TMDB key', rows: _integrationRows),
    _Part('tracking', Icons.sync_rounded, 'Tracking', 'Link Trakt, so what you watch here is marked there', rows: _trackingRows),
  ]);
}

List<Widget> _integrationRows(BuildContext context) => [
  _Section('Ratings', first: true),
  _Row('Ratings from more sites', about: 'IMDb, TMDB, Rotten Tomatoes, Metacritic, Letterboxd and Trakt on each title. Needs a free key from mdblist.com', child: const MdbListKeyRow()),
  _Section('TMDB'),
  _Row('TMDB key', about: 'For Vesper Catalog and title details, when your own key is wanted. Free from themoviedb.org', child: const _TmdbKey()),
];

List<Widget> _trackingRows(BuildContext context) => [const _Trakt()];

class _TmdbKey extends StatefulWidget {
  const _TmdbKey();
  @override
  State<_TmdbKey> createState() => _TmdbKeyState();
}

class _TmdbKeyState extends State<_TmdbKey> {
  final _key = TextEditingController();
  bool? _set;
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final k = await context.storeOnce.tmdbKey();
    if (mounted) setState(() => _set = k != null && k.isNotEmpty);
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final problem = await context.storeOnce.saveTmdbKey(_key.text);
    if (!mounted) return;
    if (problem == null) _key.clear();
    setState(() {
      _busy = false;
      _note = problem ?? 'Saved.';
    });
    await _read();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_set == true)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Saved',
              style: wt(15, w: FontWeight.w700, c: W0.accent),
            ),
            const SizedBox(width: 12),
            TextButton(
              onPressed: () async {
                await context.storeOnce.removeTmdbKey();
                await _read();
                if (mounted) setState(() => _note = 'Key removed.');
              },
              child: const Text('Remove the key'),
            ),
          ],
        )
      else
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 340,
              child: TextField(
                controller: _key,
                obscureText: true,
                decoration: const InputDecoration(hintText: 'Paste your TMDB API key', isDense: true),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Checking…' : 'Save')),
          ],
        ),
      if (_note case final n?)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(n, style: wt(13, c: W0.text2)),
        ),
    ],
  );
}

/// Trakt: the owner's own Trakt app, then a code typed at trakt.tv to link.
class _Trakt extends StatefulWidget {
  const _Trakt();
  @override
  State<_Trakt> createState() => _TraktState();
}

class _TraktState extends State<_Trakt> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  bool? _app;
  bool _busy = false;
  String? _note;
  TraktCode? _code;
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final a = await context.storeOnce.traktApp();
    if (mounted) setState(() => _app = a != null);
  }

  @override
  void dispose() {
    _stop = true;
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _saveApp() async {
    setState(() => _busy = true);
    final problem = await context.storeOnce.saveTraktApp(_id.text, _secret.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = problem;
    });
    if (problem == null) {
      _id.clear();
      _secret.clear();
      await _read();
    }
  }

  Future<void> _link() async {
    final s = context.storeOnce;
    setState(() {
      _busy = true;
      _note = null;
      _stop = false;
    });
    try {
      final code = await s.traktStartLink();
      if (!mounted) return;
      setState(() => _code = code);
      final problem = await s.traktFinishLink(code, stop: () => _stop || !mounted);
      if (!mounted) return;
      setState(() {
        _code = null;
        _busy = false;
        _note = problem ?? 'Linked. What you finish here is marked watched on Trakt.';
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _code = null;
          _busy = false;
          _note = '$e';
        });
      }
    }
  }

  Widget _field(TextEditingController c, String hint) => SizedBox(
    width: 380,
    child: TextField(
      controller: c,
      decoration: InputDecoration(hintText: hint, isDense: true),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final user = s.traktUser;
    final code = _code;
    final List<Widget> body;
    if (_app == null) {
      body = const [];
    } else if (_app == false) {
      body = [
        Text('1. Make a Trakt app at trakt.tv/oauth/applications/new. Any name; as Redirect uri put urn:ietf:wg:oauth:2.0:oob', style: wt(13.5, c: W0.text2)),
        const SizedBox(height: 4),
        Text('2. Paste its Client ID and Client Secret here.', style: wt(13.5, c: W0.text2)),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [_field(_id, 'Client ID'), _field(_secret, 'Client Secret')]),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          children: [
            WPill(_busy ? 'Checking' : 'Save app', icon: Icons.check_rounded, onTap: _busy ? null : _saveApp),
            WPill('Open Trakt', icon: Icons.open_in_new_rounded, onTap: () => watchOpenLink('https://trakt.tv/oauth/applications/new')),
          ],
        ),
      ];
    } else if (user != null) {
      body = [
        Text(
          'Linked as $user',
          style: wt(15, w: FontWeight.w700, c: W0.accent),
        ),
        const SizedBox(height: 4),
        Text('Films and episodes you stop past 80% are marked watched on Trakt; others keep their place there.', style: wt(13, c: W0.text3)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          children: [
            WPill(
              'Sync now',
              icon: Icons.sync_rounded,
              onTap: () {
                unawaited(s.traktSync(force: true));
                setState(() => _note = 'Syncing with Trakt.');
              },
            ),
            WPill(
              'Unlink',
              onTap: () async {
                await s.traktUnlink();
                if (mounted) setState(() => _note = 'Unlinked.');
              },
            ),
            WPill(
              'Remove app',
              onTap: () async {
                await s.removeTraktApp();
                await _read();
              },
            ),
          ],
        ),
      ];
    } else if (code != null) {
      body = [
        Text('Go to ${code.url} and type this code:', style: wt(14, c: W0.text2)),
        const SizedBox(height: 10),
        SelectableText(code.user, style: wt(34, w: FontWeight.w800, spacing: 4)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          children: [
            WPill('Open Trakt', icon: Icons.open_in_new_rounded, onTap: () => watchOpenLink(code.url)),
            WPill(
              'Cancel',
              onTap: () => setState(() {
                _stop = true;
                _code = null;
                _busy = false;
              }),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text('Waiting for Trakt…', style: wt(13, c: W0.text3)),
      ];
    } else {
      body = [
        Text('Your Trakt app is saved. Link your account to start.', style: wt(13.5, c: W0.text2)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          children: [
            WPill(_busy ? 'Starting' : 'Link Trakt', icon: Icons.link_rounded, onTap: _busy ? null : _link),
            WPill(
              'Remove app',
              onTap: () async {
                await s.removeTraktApp();
                await _read();
              },
            ),
          ],
        ),
      ];
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(color: W0.card, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Trakt', style: wt(15, w: FontWeight.w600)),
          const SizedBox(height: 10),
          ...body,
          if (_note case final n?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(n, style: wt(13, c: W0.text2)),
            ),
        ],
      ),
    );
  }
}

/// System: how Vesper starts, what it keeps, and updates.
class _System extends StatefulWidget {
  const _System();
  @override
  State<_System> createState() => _SystemState();
}

class _SystemState extends State<_System> {
  bool _looking = false;
  String? _update;
  String? _pictures;

  Future<void> _check() async {
    setState(() => _looking = true);
    final u = await checkForUpdateNow();
    if (!mounted) return;
    setState(() {
      _looking = false;
      _update = u != null
          ? 'Vesper ${u.version} is ready. It is at the top of the screen.'
          : updateFeed.isEmpty
          ? 'This copy of Vesper does not update by itself. A new version comes as a new build.'
          : lastCheckReached
          ? 'Vesper $runningVersion is the newest version.'
          : 'The update page could not be reached. Check the internet connection and try again.';
    });
  }

  Future<void> _clearContinue() async {
    final s = context.storeOnce;
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: W0.raised,
        title: Text('Clear Continue watching?', style: wt(20, w: FontWeight.w700)),
        content: Text('Every title leaves Continue watching for this profile. Finished episodes stay marked.', style: wt(14.5, c: W0.text2)),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Clear')),
        ],
      ),
    );
    if (sure != true) return;
    for (final w in s.continueWatching(limit: 1000)) {
      s.forgetWatchProgress(w.type, w.id);
    }
  }

  Future<void> _clearPictures() async {
    PaintingBinding.instance.imageCache.clear();
    final dir = netImageDir == null ? null : Directory(netImageDir!);
    var n = 0;
    if (dir != null && dir.existsSync()) {
      for (final f in dir.listSync()) {
        try {
          f.deleteSync();
          n++;
        } on FileSystemException {
          // In use: it goes next time.
        }
      }
    }
    setState(() => _pictures = '$n pictures removed. Posters come down again as you browse.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return _page('System', 'For this computer: how Vesper starts, what it keeps, and updates.', [
      _Section('Startup', first: true),
      _Row(
        'Remember last profile',
        about: 'Open straight into the profile used last, without asking who is watching',
        child: _Switch(label: 'Remember last profile', on: s.rememberProfile, onChanged: (v) => setState(() => s.rememberProfile = v)),
      ),
      _Section('Cache'),
      _Row(
        'Clear Continue watching',
        about: 'Takes every title off Continue watching for this profile',
        child: WPill('Clear', icon: Icons.delete_sweep_rounded, onTap: _clearContinue),
      ),
      if (netImageDir != null)
        _Row(
          'Clear saved posters',
          about: _pictures ?? 'Posters kept on this computer so Home opens fast. Clearing frees the space',
          child: WPill('Clear', icon: Icons.image_not_supported_rounded, onTap: _clearPictures),
        ),
      _Section('Updates'),
      _Row(
        'Check for updates',
        about: _update ?? 'Vesper $runningVersion',
        child: WPill(_looking ? 'Checking' : 'Check for updates', icon: Icons.system_update_rounded, onTap: _looking ? null : _check),
      ),
    ]);
  }
}
