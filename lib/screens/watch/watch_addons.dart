import 'package:flutter/material.dart';

import '../../core/addons/addon_client.dart';
import '../../core/addons/stremio.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/look_data.dart';
import '../../core/sources/failure.dart';
import '../../core/sources/tmdb.dart' show tmdbCredit;
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';
import '../../ui/watch_menu.dart';
import '../highlights.dart' show highlightsPlayHere, openInBrowser;
import 'watch_addon_web.dart' show configureInVesper;
import 'watch_missed.dart';
import '../source_page.dart' show askFirst;

/// Opens an addon's own settings page. Tests hand in their own.
Future<void> Function(String url) watchOpenLink = openInBrowser;

// The desktop reference's error color.
const _bad = Color(0xFFE36A8A);

/// "3 lists · movie, series".
String addonAbout(AddonManifest m) {
  final n = m.catalogs.length;
  final lists = n == 1 ? '1 list' : '$n lists';
  return m.types.isEmpty ? lists : '$lists · ${m.types.join(', ')}';
}

/// Movies & Shows: paste an addon link to add it, then turn each one on or off,
/// put them in order, check them, open their settings or remove them. An addon's
/// link holds the person's debrid key, so it is never shown here.
class WatchAddons extends StatefulWidget {
  const WatchAddons({super.key, this.inset});

  /// Its own margins, when it sits inside Settings.
  final EdgeInsets? inset;
  @override
  State<WatchAddons> createState() => _WatchAddonsState();
}

class _WatchAddonsState extends State<WatchAddons> {
  final _field = TextEditingController();
  final _install = FocusNode(debugLabel: 'addon install');
  final _nodes = <String, FocusNode>{};
  final _notes = <int, ({String text, bool bad})>{};
  final _checking = <int>{};
  bool _busy = false;
  String? _fix;
  String? _said;

  @override
  void dispose() {
    _field.dispose();
    _install.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _node(int id, String what) => _nodes['$id $what'] ??= FocusNode(debugLabel: 'addon $id $what');

  Future<void> _add() async {
    if (_busy) return;
    final store = context.storeOnce;
    if (_field.text.trim().isEmpty) return setState(() => _fix = const AddonFailure(AddonProblem.notAddon).message);
    final had = {for (final a in store.watchAddons()) a.id};
    setState(() {
      _busy = true;
      _fix = null;
      _said = null;
    });
    String? fix;
    String? said;
    try {
      final id = await store.addAddon(_field.text);
      // The link can hold a key, so it leaves the field once it is saved.
      _field.clear();
      final name = store.watchAddons().where((a) => a.id == id).firstOrNull?.manifest.name ?? 'The addon';
      // a word either way, so it's plain it went in (the owner, 2026-12-21)
      said = had.contains(id) ? 'That addon is already installed.' : '$name is installed.';
    } on AddonFailure catch (e) {
      fix = e.message;
    } catch (_) {
      fix = const AddonFailure(AddonProblem.unreachable).message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _fix = fix;
      _said = said;
    });
    final word = fix == null ? said : 'Not installed. $fix';
    if (word != null) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(word), width: 460, behavior: SnackBarBehavior.floating));
  }

  void _move(WatchAddon a, int to, String key) {
    final had = _node(a.id, key).hasFocus;
    context.storeOnce.moveAddon(a.id, to);
    if (!had) return;
    // At the top or bottom that key stops working, so focus goes to its partner.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final same = _node(a.id, key);
      (same.canRequestFocus ? same : _node(a.id, key == 'up' ? 'down' : 'up')).requestFocus();
    });
  }

  Future<void> _check(WatchAddon a) async {
    if (_checking.contains(a.id)) return;
    setState(() {
      _checking.add(a.id);
      _notes.remove(a.id);
    });
    ({String text, bool bad}) note;
    try {
      await context.storeOnce.refreshAddon(a.id);
      note = (text: 'This addon is working, and its lists are up to date.', bad: false);
    } on AddonFailure catch (e) {
      note = (text: e.message, bad: true);
    } catch (_) {
      note = (text: const AddonFailure(AddonProblem.unreachable).message, bad: true);
    }
    if (!mounted) return;
    setState(() {
      _checking.remove(a.id);
      _notes[a.id] = note;
    });
  }

  Future<void> _configure(WatchAddon a) async {
    // The link is read from the keystore only now, and goes straight to the browser.
    final c = await context.storeOnce.addonClient(a.id);
    if (!mounted) return;
    if (c == null) return setState(() => _notes[a.id] = (text: const AddonFailure(AddonProblem.notAddon).message, bad: true));
    try {
      await watchOpenLink(c.configureUrl);
    } catch (_) {
      // The browser is the person's own, and Vesper has nothing to add if it does not open.
    }
  }

  // The addon's own page in a window inside Vesper; what it saves updates it.
  Future<void> _configureHere(WatchAddon a) async {
    final s = context.storeOnce;
    final c = await s.addonClient(a.id);
    if (!mounted) return;
    if (c == null) return setState(() => _notes[a.id] = (text: const AddonFailure(AddonProblem.notAddon).message, bad: true));
    final link = await configureInVesper(context, c.configureUrl, name: a.manifest.name);
    if (link == null || !mounted) return;
    setState(() => _checking.add(a.id));
    String note;
    var bad = false;
    try {
      await s.replaceAddonLink(a.id, link);
      note = 'Saved: ${a.manifest.name} uses its new settings.';
    } on AddonFailure catch (e) {
      note = e.message;
      bad = true;
    } catch (_) {
      note = 'The new settings could not be read. Try again, or Configure in browser.';
      bad = true;
    }
    if (!mounted) return;
    setState(() {
      _checking.remove(a.id);
      _notes[a.id] = (text: note, bad: bad);
    });
  }

  Future<void> _remove(WatchAddon a) async {
    final ok = await askFirst(
      context,
      'Remove ${a.manifest.name}?',
      'Its lists leave Movies & Shows, and its link is deleted from this device. You can add it again later.',
      'Remove addon',
    );
    if (!ok || !mounted) return;
    await context.storeOnce.removeAddon(a.id);
    _notes.remove(a.id);
  }

  Widget _line(String title, String note, bool on, ValueChanged<bool> set) => Expanded(
    child: Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: wt(15, w: FontWeight.w700)),
          Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12.5, c: W0.text2)),
        ]),
      ),
      Switch(value: on, onChanged: set),
    ]),
  );

  /// Side by side, one line high: every add-on, and the IPTV's own films.
  Widget _switches() {
    final s = context.store;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
      decoration: BoxDecoration(color: W0.variant, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        _line('Use add-ons', 'Off: Movies plays from your IPTV', !s.moviesAddonsOff, (v) => s.setPref(moviesAddonsOffPref, v ? '0' : '1')),
        const SizedBox(width: 16),
        // add-ons off: Lumen's catalog, or the IPTV's own Movies as the provider has them (the owner, 2026-12-23)
        s.moviesAddonsOff
            ? _line('Lumen\'s catalog', 'Off: your IPTV\'s own Movies', s.moviesLumenRows, (v) => s.setPref(moviesLumenRowsPref, v ? '1' : '0'))
            : _line('IPTV movies and series', 'Your IPTV\'s own, in the menu', s.showProviderVod, s.setProviderVod),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final addons = context.store.watchAddons();
    return ListView(
      padding: widget.inset ?? EdgeInsets.fromLTRB(W0.side(context), isTv ? tvSafe.top + 16 : W0.top, W0.side(context), 48),
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // every add-on off at once, and the IPTV's own films on, beside the title (the owner, 2026-12-23)
                Row(children: [Text('Addons', style: wt(34, w: FontWeight.w800, spacing: -0.8)), const SizedBox(width: 24), Expanded(child: _switches())]),
                const SizedBox(height: 6),
                Text('Addons bring the lists, details and streams. Lumen asks each one straight from this device.', style: wt(15, c: W0.text2)),
                const SizedBox(height: 22),
                _installCard(),
                const SizedBox(height: 28),
                const MissedAddons(),
                if (addons.isEmpty)
                  Text('No addons yet. Paste an addon link above to add one.', style: wt(15, c: W0.text2))
                else ...[
                  Text('Installed · ${addons.length}', style: wt(18, w: FontWeight.w700)),
                  const SizedBox(height: 14),
                  for (final (i, a) in addons.indexed) _card(a, i, addons.length),
                ],
                const SizedBox(height: 28),
                Text(tmdbCredit, style: wt(13, c: W0.text3)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _installCard() => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: W0.raised, borderRadius: BorderRadius.circular(W0.panelR)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add an addon', style: wt(17, w: FontWeight.w700)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TvField(
                radius: 26,
                child: TextField(
                  controller: _field,
                  onSubmitted: (_) => _add(),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: wt(16),
                  cursorColor: W0.text,
                  decoration: InputDecoration(
                    hintText: 'Paste an addon link',
                    hintStyle: wt(16, c: W0.text3),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: 16, right: 8),
                      child: Icon(Icons.link_rounded, color: W0.text3, size: 22),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 46, minHeight: 52),
                    filled: true,
                    fillColor: W0.card,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(26),
                      borderSide: const BorderSide(color: W0.line, width: 1.5),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            WPlayPill(_busy ? 'Installing' : 'Install', icon: Icons.add_rounded, focusNode: _install, onTap: _add),
          ],
        ),
        if (_fix != null)
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Text(_fix!, style: wt(14, c: _bad)),
          ),
        if (_said != null)
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Text(_said!, style: wt(14, c: W0.text2)),
          ),
      ],
    ),
  );

  Widget _card(WatchAddon a, int i, int n) {
    final m = a.manifest;
    final note = _notes[a.id];
    final checking = _checking.contains(a.id);
    final info = Opacity(
      opacity: a.enabled ? 1 : 0.55,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Logo(m),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        m.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: wt(18, w: FontWeight.w700),
                      ),
                    ),
                    if (m.version.isNotEmpty) ...[const SizedBox(width: 8), Text('v${m.version}', style: wt(13, c: W0.text3))],
                  ],
                ),
                if (m.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    m.description.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: wt(14, c: W0.text2, height: 1.35),
                  ),
                ],
                const SizedBox(height: 4),
                Text(addonAbout(m), style: wt(13, c: W0.text3)),
                if (context.storeOnce.noResumeIds().contains(a.id)) Text('Not in Continue watching', style: wt(13, c: W0.text3)),
              ],
            ),
          ),
        ],
      ),
    );
    final keys = Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          toggled: a.enabled,
          // a switch that slides, as on the TV and the phone (the owner, 2026-12-20)
          child: GestureDetector(
            onTap: () => context.storeOnce.setAddonOn(a.id, !a.enabled),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  value: a.enabled,
                  activeTrackColor: W0.accent,
                  focusNode: _node(a.id, 'switch'),
                  onChanged: (v) => context.storeOnce.setAddonOn(a.id, v),
                ),
                const SizedBox(width: 6),
                Text(a.enabled ? 'On' : 'Off', style: wt(14, c: a.enabled ? W0.text : W0.text3)),
              ],
            ),
          ),
        ),
        _key(a, 'up', Icons.arrow_upward_rounded, 'Move up', i == 0 ? null : () => _move(a, i - 1, 'up')),
        _key(a, 'down', Icons.arrow_downward_rounded, 'Move down', i == n - 1 ? null : () => _move(a, i + 1, 'down')),
        // the rest in one list (the owner, 2026-12-04: too many buttons): refresh, its settings (in Lumen or
        // in the browser), Continue watching, remove
        Builder(builder: (b) => _key(a, 'more', checking ? Icons.hourglass_top_rounded : Icons.more_horiz_rounded, 'More', () => _more(b, a))),
      ],
    );
    return Container(
      key: ValueKey('addon ${a.id}'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: W0.card, borderRadius: BorderRadius.circular(W0.cardR)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wide, the keys sit on the right, under Install, so a remote goes straight down them.
          LayoutBuilder(
            builder: (_, box) => box.maxWidth >= 720
                ? Row(
                    children: [
                      Expanded(child: info),
                      const SizedBox(width: 16),
                      keys,
                    ],
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [info, const SizedBox(height: 14), keys]),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 4),
              child: Text(note.text, style: wt(14, c: note.bad ? _bad : W0.text2)),
            ),
        ],
      ),
    );
  }

  Future<void> _more(BuildContext anchor, WatchAddon a) async {
    final s = context.storeOnce;
    final out = s.noResumeIds().contains(a.id);
    final conf = a.manifest.configurable && highlightsPlayHere;
    final acts = <(String, VoidCallback)>[
      ('Refresh', () => _check(a)),
      if (conf) ('Configure in Lumen', () => _configureHere(a)),
      if (conf) ('Configure in browser', () => _configure(a)),
      (
        out ? 'Put back in Continue watching' : 'Keep out of Continue watching',
        () {
          s.setNoResume(a.id, !out);
          setState(() {});
        },
      ),
      ('Remove', () => _remove(a)),
    ];
    final i = await showWatchMenu(anchor, labels: [for (final x in acts) x.$1], current: -1, name: a.manifest.name);
    if (i != null && mounted) acts[i].$2();
  }

  Widget _key(WatchAddon a, String what, IconData icon, String tip, VoidCallback? onTap) => Opacity(
    opacity: onTap == null ? 0.35 : 1,
    child: WRound(icon, tip: tip, size: 44, focusNode: _node(a.id, what), onTap: onTap),
  );
}

/// The addon's logo, or its first letter when it has none.
class _Logo extends StatelessWidget {
  const _Logo(this.m);
  final AddonManifest m;
  @override
  Widget build(BuildContext context) {
    final name = m.name.trim();
    final letter = Container(
      color: W0.variant,
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: wt(24, w: FontWeight.w800, c: W0.text2),
      ),
    );
    final logo = m.logo;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 56,
        height: 56,
        child: logo == null ? letter : NetImage(logo, fit: BoxFit.contain, cacheWidth: 112, failed: letter),
      ),
    );
  }
}
