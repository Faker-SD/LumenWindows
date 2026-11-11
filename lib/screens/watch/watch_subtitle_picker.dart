import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/addons/watch_subtitles.dart';
import '../../core/data/player_prefs.dart' show ContentLanguage;
import '../../core/data/subtitle_langs_data.dart' show defaultSubOrder;
import '../../core/device.dart';
import '../../core/sources/normalize.dart' show hasWords;
import '../../ui/look.dart';
import '../../ui/tv.dart' show TvStart;
import '../../ui/watch_look.dart';
import 'watch_player_deck.dart' show WTrack;

// The Subtitles panel's Tracks tab, in two columns: the languages on the left,
// and on the right the chosen language's choices, the stream's own first, then
// the addons'. A link is never shown, only the addon's name for it.

/// One language in the panel: the stream's own tracks in it and the addons'.
class SubtitleLanguage {
  SubtitleLanguage(this.name, {this.yours = false});
  final String name;

  /// The person's own language, from the show's choice or Settings, Playback.
  final bool yours;
  final own = <WTrack>[];

  /// Closest to the release first, as the addons' groups have them.
  final addon = <AddonSubtitle>[];

  /// The keys of the addon ones made for this very file.
  final matches = <String>{};
  int get count => own.length + addon.length;
}

/// A track's language: the one it reports, else one its title names, else
/// [unknownLanguage].
String trackLanguage(WTrack t) {
  final code = t.lang?.trim().toLowerCase();
  if (code != null && code.isNotEmpty && code != 'und') return languageName(code);
  return subtitleLanguageName(languageInTitle(t.title ?? t.label));
}

/// The languages to list: [wanted] first, then the one [current] is in, then
/// the rest A to Z, and tracks that say no language last.
List<SubtitleLanguage> subtitleLanguages(List<WTrack> tracks, List<SubtitleGroup> groups, {ContentLanguage? wanted, String? current, List<String> order = defaultSubOrder, Set<String> hidden = const {}}) {
  final by = <String, SubtitleLanguage>{};
  SubtitleLanguage at(String raw) {
    final name = _sameAs[raw.toUpperCase()] ?? raw;
    return by.putIfAbsent(name, () => SubtitleLanguage(name, yours: name == wanted?.name));
  }

  if (wanted != null) at(wanted.name);
  for (final t in tracks) {
    final name = trackLanguage(t);
    at(name).own.add(t);
  }
  final other = languageName('und');
  for (final g in groups) {
    final name = g.name == other ? unknownLanguage : g.name;
    at(name)
      ..addon.addAll(g.subtitles)
      ..matches.addAll(g.matches);
  }
  // The person's order from Movies & Shows' settings (English, then Spanish and
  // Latin American Spanish unless set), then the rest by name; the ones they
  // hid are left out, unless a subtitle of it is on.
  int rank(SubtitleLanguage l) {
    final i = order.indexOf(l.name);
    return i >= 0 ? i : (l.name == unknownLanguage ? 100000 : 50000);
  }

  bool on(SubtitleLanguage l) => l.own.any((t) => t.id == current) || l.addon.any((s) => s.key == current);
  by.removeWhere((name, l) => hidden.contains(name) && !on(l));
  return by.values.toList()..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.name.compareTo(b.name));
}

const _latin = 'Spanish (Latin America)';


// Addons' own names for a language, read as one.
const _sameAs = {
  'LAT': _latin, 'SPANISH (LA)': _latin, 'SPANISH (LATIN AMERICA)': _latin, 'SPL': _latin, 'ES-419': _latin, 'ES-MX': _latin, 'LATINO': _latin,
  'BRE': 'Portuguese (Brazil)', 'POB': 'Portuguese (Brazil)', 'PT-BR': 'Portuguese (Brazil)', 'RUS': 'Russian', 'SPA': 'Spanish', 'ENG': 'English',
};

/// The language the panel opens on: the one of the subtitle on, else the
/// person's own while it has some or the addons may still bring some, else the
/// first with any.
SubtitleLanguage? startLanguage(List<SubtitleLanguage> all, {String? current, bool loading = false}) {
  if (current != null) {
    final on = all.where((l) => l.own.any((t) => t.id == current) || l.addon.any((s) => s.key == current)).firstOrNull;
    if (on != null) return on;
  }
  final yours = all.where((l) => l.yours).firstOrNull;
  if (yours != null && (yours.count > 0 || loading)) return yours;
  return all.where((l) => l.count > 0).firstOrNull ?? all.firstOrNull;
}

/// Above this many languages a PC gets a box to find one by name.
const findLanguageAbove = 6;

/// The languages on the left and the chosen one's choices on the right.
class SubtitlePicker extends StatefulWidget {
  const SubtitlePicker({super.key, required this.tracks, required this.current, required this.groups, required this.loading, required this.onPick, required this.onAddon, this.wanted, this.order = defaultSubOrder, this.hidden = const {}, this.most = 0});
  final List<String> order;
  /// Most addon subtitles shown per language; 0 shows all.
  final int most;
  final Set<String> hidden;
  final List<WTrack> tracks;
  final String? current;
  final List<SubtitleGroup> groups;
  final bool loading;
  final ContentLanguage? wanted;
  final ValueChanged<String?> onPick;
  final ValueChanged<AddonSubtitle> onAddon;
  @override
  State<SubtitlePicker> createState() => _SubtitlePickerState();
}

class _SubtitlePickerState extends State<SubtitlePicker> {
  // Null until a language is picked, so the start follows addons as they answer.
  String? _picked;
  String? _land;
  // The one just pressed, ticked until the player says what is on.
  String? _tapped;

  @override
  void didUpdateWidget(SubtitlePicker old) {
    super.didUpdateWidget(old);
    if (widget.current != old.current) _tapped = null;
  }
  final _find = TextEditingController();
  final _offNode = FocusNode(debugLabel: 'subtitles off');
  // One node for each row, kept while the panel is open, so a row that is
  // focused keeps its focus as the lists change around it.
  final _nodes = <String, FocusNode>{};
  FocusNode _node(String key) => _nodes.putIfAbsent(key, FocusNode.new);

  @override
  void dispose() {
    _find.dispose();
    _offNode.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _pick(String name) {
    if (_picked != name) setState(() => _picked = name);
  }

  // Left and Right go across, to the chosen language or to its choices.
  KeyEventResult Function(FocusNode, KeyEvent) _across(LogicalKeyboardKey key, FocusNode? to) => (_, e) {
    if (e is KeyUpEvent || e.logicalKey != key) return KeyEventResult.ignored;
    final n = to;
    if (n == null || n.context == null) return KeyEventResult.ignored;
    n.requestFocus();
    return KeyEventResult.handled;
  };

  // Typed letters belong to the box, not to the player's keys around it.
  KeyEventResult _typing(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown) {
      _offNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final v = _find.value;
      final at = (v.selection.extentOffset + (k == LogicalKeyboardKey.arrowLeft ? -1 : 1)).clamp(0, v.text.length);
      _find.selection = TextSelection.collapsed(offset: at);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) return KeyEventResult.skipRemainingHandlers;
    final c = e.character;
    final held = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isAltPressed || HardwareKeyboard.instance.isMetaPressed;
    if (!held && c != null && c.isNotEmpty && c.codeUnitAt(0) >= 0x20 && c.codeUnitAt(0) != 0x7f) return KeyEventResult.skipRemainingHandlers;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final all = subtitleLanguages(w.tracks, w.groups, wanted: w.wanted, current: w.current, order: w.order, hidden: w.hidden);
    final words = _find.text.trim();
    final shown = words.isEmpty ? all : [for (final l in all) if (hasWords(words, [l.name])) l];
    final chosen = all.where((l) => l.name == _picked).firstOrNull ?? startLanguage(all, current: w.current, loading: w.loading);
    final finding = !isTv && all.length > findLanguageAbove;
    // A remote lands on what is on, or on its language when that is not in
    // view. Kept from the first build, so the row it marks never changes.
    _land ??= w.current == null
        ? 'off'
        : (chosen != null && (chosen.own.any((t) => t.id == w.current) || chosen.addon.any((s) => s.key == w.current)) ? 'pick ${w.current}' : 'lang ${chosen?.name}');

    final left = <Widget>[
      _Line(
        key: const ValueKey('subtitle off'),
        on: w.current == null,
        focusNode: _offNode,
        start: _land == 'off',
        onTap: () => w.onPick(null),
        child: Row(
          children: [
            Expanded(child: Text('Off', style: wt(15, w: FontWeight.w600))),
            if (w.current == null) const Icon(Icons.check_rounded, size: 20, color: W0.text),
          ],
        ),
      ),
      for (final l in shown)
        _Line(
          key: ValueKey('subtitle lang ${l.name}'),
          on: identical(l, chosen),
          focusNode: _node('lang ${l.name}'),
          start: _land == 'lang ${l.name}',
          onTap: () => _pick(l.name),
          // On a remote the choices follow the language as it is moved through.
          onFocus: isTv
              ? (v) {
                  if (v) _pick(l.name);
                }
              : null,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600)),
                    if (l.yours) Text('Your language', maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12, c: W0.text3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('${l.count}', style: wt(13, w: FontWeight.w600, c: W0.text3)),
            ],
          ),
        ),
      if (shown.isEmpty && words.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 14, top: 4), child: Text('No language by that name', style: wt(14, c: W0.text2))),
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: isTv ? 190 : 200,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (finding)
                Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 10),
                  child: Focus(
                    onKeyEvent: _typing,
                    canRequestFocus: false,
                    skipTraversal: true,
                    child: _FindBox(
                      controller: _find,
                      onChanged: (_) => setState(() {}),
                      // Enter takes the first language left.
                      onSubmitted: (_) {
                        if (shown.isNotEmpty) _pick(shown.first.name);
                      },
                    ),
                  ),
                ),
              Expanded(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: _across(LogicalKeyboardKey.arrowRight, _landing(chosen) == null ? null : _node('pick ${_landing(chosen)}')),
                  child: ListView(children: left),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _across(LogicalKeyboardKey.arrowLeft, chosen != null && shown.contains(chosen) ? _node('lang ${chosen.name}') : _offNode),
            child: ListView(children: _choices(chosen)),
          ),
        ),
      ],
    );
  }

  // Where Right lands: the choice on, else the first.
  String? _landing(SubtitleLanguage? l) {
    if (l == null) return null;
    final keys = [for (final t in l.own) t.id, for (final s in l.addon) s.key];
    return keys.contains(widget.current) ? widget.current : keys.firstOrNull;
  }

  List<Widget> _choices(SubtitleLanguage? l) {
    final w = widget;
    Widget head(String text, {bool first = false}) => Padding(
      padding: EdgeInsets.fromLTRB(14, first ? 0 : 14, 14, 8),
      child: Text(text, style: wt(13, w: FontWeight.w700, c: W0.text3, spacing: 0.4)),
    );
    Widget note(String text) => Padding(padding: const EdgeInsets.only(left: 14, bottom: 8), child: Text(text, style: wt(14, c: W0.text2)));
    if (l == null) {
      return [
        if (w.loading) ...[head('From addons', first: true), note('Looking for subtitles')] else note(w.tracks.isEmpty ? 'This stream has no subtitles of its own' : 'No subtitles were found'),
      ];
    }
    Widget choice(String key, String label, String? under, VoidCallback tap) {
      // The tick moves at once, while an addon's file still comes (owner, 2026-11-10).
      final on = (_tapped ?? w.current) == key;
      return _Line(
        key: ValueKey('subtitle pick $key'),
        on: on,
        focusNode: _node('pick $key'),
        start: _land == 'pick $key',
        onTap: () {
          setState(() => _tapped = key);
          tap();
        },
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(15, w: FontWeight.w600)),
                  if (under != null) Text(under, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12, c: W0.text3)),
                ],
              ),
            ),
            if (on) const Icon(Icons.check_rounded, size: 20, color: W0.text),
          ],
        ),
      );
    }

    return [
      if (l.own.isNotEmpty) ...[
        head('In the video', first: true),
        for (final t in l.own) choice(t.id, ownLabel(t, l.name), ownUnder(t, l.name), () => w.onPick(t.id)),
      ],
      if (l.addon.isNotEmpty || w.loading) head('From addons', first: l.own.isEmpty),
      if (l.addon.isEmpty && w.loading) note('Looking for subtitles'),
      // Short names, Spanish 1, Spanish 2, with only what tells them apart below
      // (the owner's ask, 2026-11-10).
      for (final (i, s) in (w.most > 0 ? l.addon.take(w.most) : l.addon).indexed) choice(s.key, l.name == unknownLanguage ? 'Subtitle ${i + 1}' : '${l.name} ${i + 1}', addonUnder(s, match: l.matches.contains(s.key)), () => w.onAddon(s)),
      if (l.count == 0 && !w.loading) note(l.name == unknownLanguage ? 'No subtitles were found' : 'No subtitles in ${l.name} were found'),
    ];
  }
}

/// An own track's first line: its language, or what it calls itself when it says none.
String ownLabel(WTrack t, String language) => language == unknownLanguage ? (t.title ?? t.label) : language;

/// An own track's second line: what kind it is when its title says, else its
/// title, else its format.
String? ownUnder(WTrack t, String language) {
  final title = t.title?.trim();
  final kind = subtitleKind(title);
  if (kind != null) return kind;
  if (language != unknownLanguage && title != null && title.isNotEmpty && title.toLowerCase() != language.toLowerCase()) return title;
  final codec = t.codec;
  return codec == null || codec.isEmpty ? null : subtitleCodecName(codec);
}

/// An addon subtitle's second line: the addon, and whether it was made for this file.
String? addonUnder(AddonSubtitle s, {required bool match}) {
  final label = s.label ?? '';
  // Where it came from: the site after the last •, else the addon.
  final cut = label.lastIndexOf('•');
  final from = cut < 0 ? s.addonName : label.substring(cut + 1).trim();
  final site = _sites[from.toLowerCase()] ?? from;
  final tags = {for (final m in _tagWords.allMatches(label)) _tagNames[m.group(0)!.toUpperCase()] ?? m.group(0)!};
  final parts = [if (match) 'Matches your file', ...tags, if (site.isNotEmpty) site];
  return parts.isEmpty ? null : parts.join(' · ');
}

const _sites = {'opensubtitles-v3': 'OpenSubtitles', 'opensubtitles': 'OpenSubtitles', 'subdl': 'SubDL', 'subsource': 'SubSource', 'the subtitle database': 'Subtitle Database'};
final _tagWords = RegExp(r'\b(2160p|1080p|720p|480p|AMZN|NF|CR|DSNP|HMAX|ATVP|WEB-?DL|WEBRip|Blu-?ray|BDRip|HDTV|CAMRIP|Forced|Forzado|SDH)\b', caseSensitive: false);
const _tagNames = {
  'AMZN': 'Amazon', 'NF': 'Netflix', 'CR': 'Crunchyroll', 'DSNP': 'Disney+', 'HMAX': 'Max', 'ATVP': 'Apple TV+', 'WEB-DL': 'WEB', 'WEBDL': 'WEB', 'WEBRIP': 'WEB',
  'BLURAY': 'Blu-ray', 'BLU-RAY': 'Blu-ray', 'BDRIP': 'Blu-ray', 'CAMRIP': 'Cam', 'FORCED': 'Forced', 'FORZADO': 'Forced', 'SDH': 'SDH',
};

/// One pressable line, lit while hovered or focused and filled while on.
class _Line extends StatelessWidget {
  const _Line({super.key, required this.child, required this.onTap, this.on = false, this.start = false, this.focusNode, this.onFocus});
  final Widget child;
  final VoidCallback onTap;
  final bool on;

  /// Where a remote lands as the panel opens. Fixed once the panel is up.
  final bool start;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocus;
  @override
  Widget build(BuildContext context) {
    final line = Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 8),
      child: WFocus(
        onTap: onTap,
        focusNode: focusNode,
        autofocus: isTv && start,
        onFocus: onFocus,
        radius: 12,
        builder: (_, lit) => AnimatedContainer(
          duration: motion(context, W0.focus),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: on ? const Color(0x24FFFFFF) : (lit ? const Color(0x14FFFFFF) : Colors.transparent),
            borderRadius: BorderRadius.circular(12),
          ),
          child: child,
        ),
      ),
    );
    // The player puts a remote's focus on the marked start as the panel opens.
    return start ? TvStart(child: line) : line;
  }
}

/// The small box that finds a language by name.
class _FindBox extends StatelessWidget {
  const _FindBox({required this.controller, required this.onChanged, required this.onSubmitted});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  @override
  Widget build(BuildContext context) {
    final edge = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none);
    return TextField(
      key: const ValueKey('subtitle find'),
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      autocorrect: false,
      enableSuggestions: false,
      style: wt(14),
      cursorColor: W0.text,
      decoration: InputDecoration(
        hintText: 'Find a language',
        hintStyle: wt(14, c: W0.text3),
        prefixIcon: const Icon(Icons.search_rounded, color: W0.text3, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 40),
        filled: true,
        fillColor: W0.card,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: edge,
        enabledBorder: edge,
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: W0.line, width: 1.5)),
      ),
    );
  }
}
