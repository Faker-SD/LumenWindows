import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/for_you_data.dart';
import '../core/data/settings_data.dart';
import '../ui/found_row.dart';
import '../ui/look.dart';
import '../ui/subtitle_beside.dart';
import '../ui/tv.dart';
import 'settings_sections.dart';
import 'shortcuts_sheet.dart';
import 'source_page.dart';

export 'add_source.dart' show AddSourceForm, AddWay, showAddSource;
export 'welcome.dart' show WelcomeFlow;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _section = settingsSections.first.$1;
  String _query = '';
  int? _source;

  // The setting a search result named, for its page to go to and light; and how many were opened, so the same one
  // opened twice is gone to twice.
  String? _found;
  int _finds = 0;
  final _railPane = FocusScopeNode(debugLabel: 'settings rail');
  final _bodyPane = FocusScopeNode(debugLabel: 'settings body');

  // Whether the remote is inside a section, where Back returns to the list.
  bool _inBody = false;
  void _bodyFocus() {
    if (_bodyPane.hasFocus != _inBody && mounted) setState(() => _inBody = _bodyPane.hasFocus);
  }

  @override
  void initState() {
    super.initState();
    _bodyPane.addListener(_bodyFocus);
    settingsJump.addListener(_jump);
    WidgetsBinding.instance.addPostFrameCallback((_) => _jump());
  }

  void _jump() {
    final to = settingsJump.value;
    if (to == null || !mounted) return;
    settingsJump.value = null;
    _open(to);
  }

  @override
  void dispose() {
    settingsJump.removeListener(_jump);
    _bodyPane.removeListener(_bodyFocus);
    _railPane.dispose();
    _bodyPane.dispose();
    super.dispose();
  }

  // A section with nothing to press keeps focus in the rail.
  void _intoBody() {
    if (_bodyPane.focusedChild != null) return _bodyPane.requestFocus();
    final hit = tvStartIn(_bodyPane);
    if (hit != null) tvReveal(hit);
  }

  void _open(String section, [String? found]) => setState(() {
    _section = section;
    _found = found;
    if (found != null) _finds++;
    _source = null;
    final g = _groupOf(section);
    if (g != null) _unfolded.add(g);
  });

  // On a TV (the owner's Google TV, 2026-11-11): OK goes straight into a
  // section's settings, rather than waiting for Right.
  void _enter(String section, [String? found]) {
    _open(section, found);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final hit = tvStartIn(_bodyPane);
      if (hit != null) tvReveal(hit);
    });
  }

  bool get _tight => MediaQuery.sizeOf(context).width < 880;

  // Only the open section's group is unfolded when Settings opens, so the list starts short
  // (the owner's ask, 2026-12-02); a heading folds and unfolds its group.
  late final _unfolded = <String>{?_groupOf(_section)};
  static String? _groupOf(String section) => settingsGroups.where((g) => g.$2.contains(section)).firstOrNull?.$1;

  Widget _item(String name, IconData icon, {required bool searching, List<String> hits = const []}) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Card0(
      onTap: () => isTv ? _enter(name, hits.firstOrNull) : _open(name, hits.firstOrNull),
      radius: 9,
      color: name == _section && !searching ? Ink0.hover : Colors.transparent,
      hoverColor: name == _section && !searching ? Ink0.hover : Ink0.panel,
      pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        crossAxisAlignment: searching ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: name == _section ? context.accent : Ink0.dim),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sectionLabel(name), style: ts(14, w: name == _section ? FontWeight.w500 : FontWeight.w400)),
                // each opens at itself; the card, at the first
                for (final h in hits.take(4))
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: isTv ? null : () => _open(name, h),
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 1.5), child: Text(h, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim))),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _heading(String group, {required bool open}) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 3),
    child: Card0(
      onTap: () => setState(() => open ? _unfolded.remove(group) : _unfolded.add(group)),
      radius: 9,
      color: Colors.transparent,
      hoverColor: Ink0.panel,
      pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          Expanded(child: Text(group, style: ts(13, w: FontWeight.w700, c: open ? Ink0.text : Ink0.dim))),
          Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: Ink0.dim),
        ],
      ),
    ),
  );

  Widget _rail() {
    final hits = settingsHits(_query);
    final searching = _query.trim().isNotEmpty;
    // A Kids profile has no For You, so no section for it either.
    final kids = !context.store.hasForYou;
    final icons = {for (final (name, icon) in settingsSections) name: icon};
    bool here(String n) => sectionHere(n) && (!kids || n != 'For You') && icons.containsKey(n);
    final found = hits.keys.where(here).toList();
    return SizedBox(
      width: _tight ? 176 : 236,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Settings', style: titleStyle),
          const SizedBox(height: 12),
          TvField(
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              style: ts(14.5),
              decoration: const InputDecoration(isDense: true, hintText: 'Search settings', prefixIcon: Icon(Icons.search_rounded, size: 18)),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: searching && found.isEmpty
                ? Padding(padding: const EdgeInsets.all(8), child: Text('Nothing matches that.', style: ts(14, c: Ink0.dim)))
                : TvStart(
                    child: ListView(
                      padding: tvListPad,
                      children: [
                        if (searching)
                          for (final n in found) _item(n, icons[n]!, searching: true, hits: hits[n]!)
                        else
                          for (final (group, names) in settingsGroups) ...[
                            if (group != null) _heading(group, open: _unfolded.contains(group)),
                            if (group == null || _unfolded.contains(group))
                              for (final n in names.where(here)) _item(n, icons[n]!, searching: false),
                          ],
                      ],
                    ),
                  ),
          ),
          Padding(padding: const EdgeInsets.only(top: 6, left: 10), child: Text('Lumen $vesperVersion', style: ts(12, c: Ink0.faint))),
        ],
      ),
    );
  }

  Widget _page() {
    Widget page = SettingsSection(_section, onOpenSource: (id) => setState(() => _source = id), onOpenSection: _open);
    // how the subtitles will look, in sight the whole time (the owner, 2026-12-25)
    if (_section == 'Playback') page = SubtitleBeside(child: page);
    page = TvRows(child: page);
    return _found == null ? page : FoundRow(key: ValueKey('$_section $_found $_finds'), label: _found!, light: context.accent, child: page);
  }

  @override
  // On a TV, Back inside a section goes back to the list of sections, and only
  // from the list does it leave Settings (the owner's Google TV, 2026-11-11).
  Widget build(BuildContext context) => TvBackScope(
    active: _source != null || (isTv && _inBody),
    onBack: () {
      if (_source != null) {
        setState(() => _source = null);
      } else {
        _railPane.requestFocus();
      }
    },
    child: CallbackShortcuts(
      // With a source open, Esc steps back to the list before it leaves Settings.
      bindings: {if (_source != null) const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _source = null)},
      child: Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left from the list reaches the app's own menu.
          TvPane(node: _railPane, onRight: _intoBody, onLeft: () => tvNav.toBar?.call(), child: _rail()),
          SizedBox(width: _tight ? 16 : 32),
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                // Movies look keeps its small Home beside the choices, so it has room for both
                // (and Playback, the subtitles' sample)
                constraints: BoxConstraints(maxWidth: (_section == 'Movies look' || _section == 'Playback') && _source == null ? 1240 : 780),
                child: TvPane(
                  node: _bodyPane,
                  onLeft: _railPane.requestFocus,
                  child: _source == null
                      ? _page()
                      : SourcePage(key: ValueKey(_source), id: _source!, onBack: () => setState(() => _source = null)),
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    ),
  );
}
