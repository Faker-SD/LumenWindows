import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show SubtitleTrack;

import '../core/data/player_prefs.dart';
import '../core/engine.dart';
import '../core/sources/link_kind.dart';
import '../core/sources/stremio.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import 'player_panels.dart' show trackKey;

Color get _gold => accentNow;

/// Subtitle titles Vesper added from the addons, to mark them apart from the
/// stream's own.
final addonSubtitleTitles = <String>{};

/// The title's backdrop with its logo, what it is, and a loading bar, a little under the middle of the screen
/// (the owner, 2026-12-22: as another app shows a film opening, but in the middle and lower, and clearer).
class LoadingBackdrop extends StatelessWidget {
  const LoadingBackdrop({super.key, required this.item, required this.label});
  final AddonItem item;
  final String label;
  @override
  Widget build(BuildContext context) {
    final name = Text(item.name, textAlign: TextAlign.center, style: ts(44, w: FontWeight.w800));
    final facts = [
      if (item.year != null && item.year!.isNotEmpty) item.year!,
      if (item.genres.isNotEmpty) item.genres.take(2).join(' · '),
      if (item.runtime != null && item.runtime!.isNotEmpty) item.runtime!,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        Art(item.background ?? item.poster, cache: 1920, fallback: const SizedBox()),
        // darker toward the foot, where the logo and the bar sit
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66000000), Color(0x8C000000), Color(0xE6000000)], stops: [0, .45, 1]),
          ),
        ),
        Align(
          alignment: const Alignment(0, 0.5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 520, height: 140, child: item.logo == null ? Center(child: name) : Art(item.logo, cache: 900, fit: BoxFit.contain, fallback: Center(child: name))),
              if (facts.isNotEmpty || (item.rating != null && item.rating!.isNotEmpty)) ...[
                const SizedBox(height: 16),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (item.rating != null && item.rating!.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFF5C518), borderRadius: BorderRadius.circular(4)),
                      child: Text('IMDb', style: ts(12, w: FontWeight.w900, c: Colors.black)),
                    ),
                    const SizedBox(width: 6),
                    Text(item.rating!, style: ts(15, w: FontWeight.w700)),
                    if (facts.isNotEmpty) const SizedBox(width: 14),
                  ],
                  Text(facts.join('  ·  '), style: ts(15, w: FontWeight.w500, c: Ink0.dim)),
                ]),
              ],
              const SizedBox(height: 30),
              SizedBox(
                width: 300,
                child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(minHeight: 5, color: _gold, backgroundColor: Colors.white24)),
              ),
              const SizedBox(height: 12),
              Text(label, style: ts(15, w: FontWeight.w600, c: Ink0.text)),
            ],
          ),
        ),
      ],
    );
  }
}

/// One line of a sheet.
class SheetRow {
  const SheetRow(this.label, {required this.on, required this.onTap, this.note});
  final String label;
  final String? note;
  final bool on;
  final VoidCallback onTap;
}

Widget _scrim({required VoidCallback onClose, required Widget child, double dark = 0.6}) => Positioned.fill(
  child: GestureDetector(
    onTap: onClose,
    child: ColoredBox(color: Colors.black.withValues(alpha: dark), child: child),
  ),
);

Widget _pickRow(String label, String? note, bool on, VoidCallback onTap, {Widget? tag}) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Material(
    color: on ? _gold : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      hoverColor: Colors.white.withValues(alpha: 0.07),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (tag != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: tag),
                  Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16.5, w: FontWeight.w600, c: Colors.white)),
                  if (note != null && note.isNotEmpty) Text(note, style: ts(13.5, c: on ? Colors.white70 : Ink0.dim)),
                ],
              ),
            ),
            if (on) const Icon(Icons.check_rounded, color: Colors.black),
          ],
        ),
      ),
    ),
  ),
);

/// A list over the foot of the picture, at the left, as Nuvio's Audio
/// Tracks: for audio, speed, picture size and the stream's details.
class PlayerListSheet extends StatelessWidget {
  const PlayerListSheet({super.key, required this.title, required this.rows, required this.onClose, this.body});
  final String title;
  final List<SheetRow> rows;
  final Widget? body;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) => _scrim(
    onClose: onClose,
    child: Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(52, 40, 52, 230),
        child: GestureDetector(
          onTap: () {},
          child: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: ts(34, w: FontWeight.w400)),
                const SizedBox(height: 20),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
                  child: body ??
                      (rows.isEmpty
                          ? Text('This stream has none.', style: ts(16, c: Ink0.dim))
                          : ListView(shrinkWrap: true, children: [for (final r in rows) _pickRow(r.label, r.note, r.on, r.onTap)])),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

const _langNames = {
  'en': 'English', 'eng': 'English', 'es': 'Spanish', 'spa': 'Spanish', 'fr': 'French', 'fre': 'French', 'fra': 'French',
  'de': 'German', 'ger': 'German', 'deu': 'German', 'it': 'Italian', 'ita': 'Italian', 'pt': 'Portuguese', 'por': 'Portuguese',
  'pob': 'Portuguese (Brazil)', 'pb': 'Portuguese (Brazil)', 'nl': 'Dutch', 'dut': 'Dutch', 'nld': 'Dutch', 'sv': 'Swedish', 'swe': 'Swedish',
  'no': 'Norwegian', 'nor': 'Norwegian', 'nob': 'Norwegian', 'da': 'Danish', 'dan': 'Danish', 'fi': 'Finnish', 'fin': 'Finnish',
  'pl': 'Polish', 'pol': 'Polish', 'tr': 'Turkish', 'tur': 'Turkish', 'ar': 'Arabic', 'ara': 'Arabic', 'ru': 'Russian', 'rus': 'Russian',
  'uk': 'Ukrainian', 'ukr': 'Ukrainian', 'ja': 'Japanese', 'jpn': 'Japanese', 'ko': 'Korean', 'kor': 'Korean', 'zh': 'Chinese', 'chi': 'Chinese',
  'zho': 'Chinese', 'el': 'Greek', 'gre': 'Greek', 'ell': 'Greek', 'he': 'Hebrew', 'heb': 'Hebrew', 'hi': 'Hindi', 'hin': 'Hindi',
  'cs': 'Czech', 'cze': 'Czech', 'ces': 'Czech', 'hu': 'Hungarian', 'hun': 'Hungarian', 'ro': 'Romanian', 'rum': 'Romanian', 'ron': 'Romanian',
  'bg': 'Bulgarian', 'bul': 'Bulgarian', 'hr': 'Croatian', 'hrv': 'Croatian', 'sr': 'Serbian', 'srp': 'Serbian', 'sk': 'Slovak', 'slo': 'Slovak',
  'sl': 'Slovenian', 'slv': 'Slovenian', 'et': 'Estonian', 'est': 'Estonian', 'lv': 'Latvian', 'lav': 'Latvian', 'lt': 'Lithuanian', 'lit': 'Lithuanian',
  'id': 'Indonesian', 'ind': 'Indonesian', 'ms': 'Malay', 'may': 'Malay', 'th': 'Thai', 'tha': 'Thai', 'vi': 'Vietnamese', 'vie': 'Vietnamese',
  'is': 'Icelandic', 'ice': 'Icelandic', 'isl': 'Icelandic', 'fa': 'Persian', 'per': 'Persian', 'ca': 'Catalan', 'cat': 'Catalan',
};

/// A language code as a name, such as eng as English; the code itself when unknown.
String languageName(String? code) {
  if (code == null || code.trim().isEmpty) return 'Unknown';
  final c = code.trim().toLowerCase();
  return _langNames[c] ?? _langNames[c.split(RegExp(r'[-_]')).first] ?? code;
}

/// Subtitles over the whole picture, as Nuvio's: the languages, that
/// language's subtitles, each marked Built-in or Addon, and the style.
class SubtitleSheet extends StatefulWidget {
  const SubtitleSheet({super.key, required this.engine, required this.store, required this.itemId, required this.delay, required this.onDelay, required this.onSynced, required this.onClose, this.picker});

  /// Movies & Shows' languages and subtitles, in place of the two lists here.
  final Widget? picker;

  /// The delay mpv set itself, from a sync key.
  final ValueChanged<double> onSynced;
  final Engine engine;
  final Store store;
  final String itemId;
  final double delay;
  final ValueChanged<double> onDelay;
  final VoidCallback onClose;
  @override
  State<SubtitleSheet> createState() => _SubtitleSheetState();
}

class _SubtitleSheetState extends State<SubtitleSheet> {
  String? _lang;

  // A column that keeps presses on what it shows, at most [most] wide.
  Widget _keep(int flex, double most, Widget child) => Flexible(
    flex: flex,
    child: ConstrainedBox(constraints: BoxConstraints(maxWidth: most), child: GestureDetector(onTap: () {}, child: child)),
  );

  Widget _head(String t) => Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(t, style: ts(17, w: FontWeight.w600, c: Ink0.dim)));

  Widget _step(String value, VoidCallback less, VoidCallback more, {VoidCallback? reset}) => Row(
    children: [
      _box('–', less),
      const SizedBox(width: 8),
      Container(width: 100, height: 46, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF1F2025), borderRadius: BorderRadius.circular(10)), child: Text(value, style: ts(16, w: FontWeight.w600))),
      const SizedBox(width: 8),
      _box('+', more),
      if (reset != null) ...[const SizedBox(width: 8), _box('Reset', reset, wide: true)],
    ],
  );

  Widget _box(String t, VoidCallback onTap, {bool wide = false}) => Material(
    color: const Color(0xFF1F2025),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: SizedBox(width: wide ? 76 : 46, height: 46, child: Center(child: Text(t, style: ts(16, w: FontWeight.w700)))),
    ),
  );

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 10), child: Text(t, style: ts(16, w: FontWeight.w600)));

  Widget _style() {
    final s = widget.store;
    final size = int.tryParse(s.pref(subtitleSizePref) ?? '') ?? defaultSubtitleSize;
    final i = subtitleSizes.indexOf(size);
    final color = s.pref(subtitleColorPref) ?? subtitleColors.keys.first;
    final back = SubtitleBack.named(s.pref(subtitleBackPref));
    final pos = int.tryParse(s.pref(subtitlePositionPref) ?? '') ?? 100;
    final d = widget.delay;
    return ListView(
      shrinkWrap: true,
      children: [
        _head('Style'),
        Text('Subtitle Delay', style: ts(16, w: FontWeight.w600)),
        const SizedBox(height: 10),
        _step('${d >= 0 ? '+' : ''}${d.toStringAsFixed(3)}s', () => widget.onDelay(d - 0.25), () => widget.onDelay(d + 0.25), reset: () => widget.onDelay(0)),
        _label('Sync'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip('Previous line now', false, () => _step1(-1)),
          _chip('Next line now', false, () => _step1(1)),
          _chip('Reload', false, _reload),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Words late? Press Next line now as the line is spoken. Too early? Previous line now. Reload reads the subtitle file again.', style: ts(13, c: Ink0.faint).copyWith(height: 1.4)),
        ),
        _label('Font Size'),
        _step('$size', () => s.setPref(subtitleSizePref, '${subtitleSizes[(i < 0 ? 2 : i - 1).clamp(0, subtitleSizes.length - 1)]}'), () => s.setPref(subtitleSizePref, '${subtitleSizes[(i < 0 ? 2 : i + 1).clamp(0, subtitleSizes.length - 1)]}')),
        _label('Color'),
        Wrap(
          spacing: 12,
          children: [
            for (final e in subtitleColors.entries)
              Tooltip(
                message: e.key,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => s.setPref(subtitleColorPref, e.key),
                  child: Container(width: 42, height: 42, decoration: BoxDecoration(color: e.value, shape: BoxShape.circle, border: Border.all(color: color == e.key ? _gold : Colors.transparent, width: 3))),
                ),
              ),
          ],
        ),
        _label('Background'),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final b in SubtitleBack.values) _chip(b.label, back == b, () => s.setPref(subtitleBackPref, b.name))]),
        _label('Position'),
        _step(pos == 100 ? 'Bottom' : '$pos', () => s.setPref(subtitlePositionPref, '${(pos - 5).clamp(subtitlePositionLeast, 100)}'), () => s.setPref(subtitlePositionPref, '${(pos + 5).clamp(subtitlePositionLeast, 100)}')),
        const SizedBox(height: 30),
      ],
    );
  }

  // mpv moves the timing so the next or the last line shows now, then says the delay it set.
  Future<void> _step1(int by) async {
    final n = widget.engine.player.mpv;
    if (n == null) return;
    try {
      await n.command(['sub-step', '$by']);
      final v = double.tryParse(await n.getProperty('sub-delay'));
      if (v != null) widget.onSynced(v);
    } on Object {
      // A picture subtitle cannot be stepped.
    }
  }

  Future<void> _reload() async {
    try {
      await widget.engine.player.mpv?.command(['sub-reload']);
    } on Object {
      // Only a subtitle from a file can be read again.
    }
  }

  Widget _chip(String t, bool on, VoidCallback onTap) => Material(
    color: on ? _gold : const Color(0xFF1F2025),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), child: Text(t, style: ts(14.5, w: FontWeight.w600, c: Colors.white))),
    ),
  );

  Widget _tag(String t, bool on) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: on ? Colors.black26 : const Color(0xFF2A2B30), borderRadius: BorderRadius.circular(8)),
    child: Text(t, style: ts(11.5, w: FontWeight.w700, c: on ? Colors.black : Colors.white70)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (_, _) => StreamBuilder<Object?>(
      stream: widget.engine.player.stream.track,
      builder: (_, _) {
        final p = widget.engine.player.state;
        final tracks = p.tracks.subtitle.where((x) => x.id != 'no' && x.id != 'auto').toList();
        final now = p.track.subtitle;
        final byLang = <String, List<SubtitleTrack>>{};
        for (final x in tracks) {
          byLang.putIfAbsent(languageName(x.language), () => []).add(x);
        }
        final langs = byLang.keys.toList()..sort((a, b) => a == 'English' ? -1 : (b == 'English' ? 1 : a.compareTo(b)));
        final off = now.id == 'no' || !tracks.any((x) => x.id == now.id);
        final nowLang = off ? null : languageName(tracks.firstWhere((x) => x.id == now.id).language);
        final lang = byLang.containsKey(_lang) ? _lang! : (nowLang ?? (langs.isEmpty ? null : langs.first));
        return _scrim(
          onClose: widget.onClose,
          dark: 0.82,
          // Only the lists and the style keep a press; one anywhere else closes it.
          child: Builder(
            builder: (_) => Padding(
              padding: const EdgeInsets.fromLTRB(52, 56, 52, 110),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [Expanded(child: Text('Subtitles', style: ts(36, w: FontWeight.w400))), IconButton(onPressed: widget.onClose, tooltip: 'Close', icon: const Icon(Icons.close_rounded, size: 28))]),
                  const SizedBox(height: 24),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.picker case final picker?) _keep(8, 900, picker) else ...[
                        _keep(3, 340, ListView(
                            shrinkWrap: true,
                            children: [
                              _head('Languages'),
                              _pickRow('None', null, off && _lang == null, () {
                                widget.engine.player.setSubtitleTrack(SubtitleTrack.no());
                                widget.store.setPref('subs.addon:${widget.itemId}', 'off');
                                setState(() => _lang = null);
                              }),
                              for (final l in langs)
                                _pickRow(l, '${byLang[l]!.length} subtitle${byLang[l]!.length == 1 ? '' : 's'}', lang == l && !(off && _lang == null), () => setState(() => _lang = l)),
                            ],
                          )),
                        const SizedBox(width: 30),
                        _keep(5, 560, ListView(
                            shrinkWrap: true,
                            children: [
                              _head('Subtitles'),
                              if (lang == null) Text('This stream has no subtitles.', style: ts(16, c: Ink0.dim)),
                              for (final x in byLang[lang] ?? const <SubtitleTrack>[])
                                _pickRow(x.title ?? languageName(x.language), x.language, x.id == now.id, () {
                                  widget.engine.player.setSubtitleTrack(x);
                                  widget.store.setPref('subs.addon:${widget.itemId}', trackKey(x.id, x.title, x.language));
                                }, tag: _tag(addonSubtitleTitles.contains(x.title) ? 'Addon' : 'Built-in', x.id == now.id)),
                            ],
                          )),
                        ],
                        const SizedBox(width: 30),
                        _keep(4, 440, _style()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Details: where the playing stream comes from (moved out of addon_player.dart, which was past its size).
Widget addonDetailsSheet(AddonStream stream, VoidCallback onClose) => PlayerListSheet(
  title: 'Details',
  onClose: onClose,
  rows: const [],
  body: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(stream.name.isEmpty ? stream.addon : stream.name.replaceAll('\n', '  '), style: ts(17, w: FontWeight.w700, c: accentNow)),
      const SizedBox(height: 8),
      Text(stream.title, style: ts(15, c: Ink0.dim).copyWith(height: 1.45)),
      const SizedBox(height: 12),
      Text('From ${stream.addon}\n${linkKind(stream.url)}', style: ts(14, c: Ink0.faint).copyWith(height: 1.5)),
    ],
  ),
);
