import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/data/for_you_data.dart';
import '../core/data/settings_data.dart';
import '../ui/look.dart';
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

  void _open(String section) => setState(() {
    _section = section;
    _source = null;
  });

  // On a TV (the owner's Google TV, 2026-11-11): OK goes straight into a
  // section's settings, rather than waiting for Right.
  void _enter(String section) {
    _open(section);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final hit = tvStartIn(_bodyPane);
      if (hit != null) tvReveal(hit);
    });
  }

  bool get _tight => MediaQuery.sizeOf(context).width < 880;

  Widget _rail() {
    final hits = settingsHits(_query);
    final searching = _query.trim().isNotEmpty;
    // A Kids profile has no For You, so no section for it either.
    final kids = !context.store.hasForYou;
    final shown = (searching ? settingsSections.where((x) => hits.containsKey(x.$1)) : settingsSections).where((x) => !kids || x.$1 != 'For You').toList();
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
            child: searching && shown.isEmpty
                ? Padding(padding: const EdgeInsets.all(8), child: Text('Nothing matches that.', style: ts(14, c: Ink0.dim)))
                : TvStart(
                    child: ListView(
                    padding: tvListPad,
                    children: [
                      for (final (name, icon) in shown) ...[
                        if (!searching)
                          for (final g in settingsGroups.where((g) => g.$1 != null && g.$2.first == name))
                            Padding(padding: const EdgeInsets.fromLTRB(10, 12, 0, 4), child: Text(g.$1!, style: ts(12, w: FontWeight.w600, c: Ink0.faint))),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Card0(
                            onTap: () => isTv ? _enter(name) : _open(name),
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
                                      if (searching)
                                        for (final h in hits[name]!.take(3)) Text(h, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                    ),
                  ),
          ),
          Padding(padding: const EdgeInsets.only(top: 6, left: 10), child: Text('Vesper $vesperVersion', style: ts(12, c: Ink0.faint))),
        ],
      ),
    );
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
                constraints: const BoxConstraints(maxWidth: 780),
                child: TvPane(
                  node: _bodyPane,
                  onLeft: _railPane.requestFocus,
                  child: _source == null
                      ? TvRows(child: SettingsSection(_section, onOpenSource: (id) => setState(() => _source = id), onOpenSection: _open))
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
