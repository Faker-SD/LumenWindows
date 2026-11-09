import 'package:flutter/material.dart';

import '../core/brain/places.dart';
import '../core/brain/teams.dart';
import '../core/data/for_you_data.dart';
import '../core/data/sports_data.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

/// The For You setup: where you live, the sports you follow, your teams. Every
/// step can be skipped, and closing it any way counts as skipped, so it is
/// offered once.
Future<void> showForYouSetup(BuildContext context, {int step = 0}) async {
  final s = context.storeOnce;
  if (!s.hasForYou) return;
  await showDialog<void>(context: context, builder: (_) => _Setup(step: step));
  if (s.forYouSetup.isEmpty) s.setForYouSetup('skipped');
}

/// Offers the setup once, to a profile that has a source and has not seen it.
void offerForYouSetup(BuildContext context) {
  final s = context.storeOnce;
  // Only once the channels have been read, so the setup has something to show.
  if (!s.hasForYou || !s.hasSource || s.forYouSetup.isNotEmpty || s.pref(forYouMarkedPref) == null || _offered) return;
  _offered = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) showForYouSetup(context);
  });
}

bool _offered = false;

// The leagues a sport's teams come from in the setup's last step.
const _leagueOf = {'Basketball': 'NBA', 'Football': 'NFL', 'Baseball': 'MLB', 'Hockey': 'NHL'};
const _sportsShown = ['Football', 'Basketball', 'Baseball', 'Hockey', 'Soccer', 'Tennis', 'Golf', 'Racing', 'Fighting'];

class _Setup extends StatefulWidget {
  const _Setup({required this.step});
  final int step;
  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late int _step = widget.step;
  late final _was = context.storeOnce.forYouPlace;
  late String _country = _was?.country ?? 'US';
  late String? _state = _was?.state;
  late final _city = TextEditingController(text: _was?.city ?? '');
  final _find = TextEditingController();
  late final Set<String> _sports = context.storeOnce.favoriteSports.toSet();
  late final Set<String> _teams = context.storeOnce.followed;

  @override
  void dispose() {
    _city.dispose();
    _find.dispose();
    super.dispose();
  }

  Place? get _place => _country == 'US' && _state != null ? placeNamed(_city.text.trim(), _state) : null;

  ForYouPlace? get _chosen => switch (_country) {
    'US' => _place == null ? null : ForYouPlace('US', city: _place!.name, state: _place!.state),
    final c => ForYouPlace(c),
  };

  void _next() {
    final s = context.storeOnce;
    switch (_step) {
      case 0:
        final p = _chosen;
        if (p != null) s.setForYouPlace(p);
      case 1:
        for (final sp in {...s.favoriteSports, ..._sports}) {
          if (s.favoriteSports.contains(sp) != _sports.contains(sp)) s.toggleFavoriteSport(sp);
        }
      case 2:
        final had = s.followed;
        for (final t in {...had, ..._teams}) {
          if (had.contains(t) != _teams.contains(t)) s.toggleFollow(t);
        }
    }
    _skip();
  }

  void _skip() {
    if (_step < 2) return setState(() => _step++);
    final s = context.storeOnce;
    s.setForYouSetup('done');
    s.composeForYou();
    Navigator.of(context).pop();
  }

  Widget _dots() => Row(
    children: [
      for (var i = 0; i < 3; i++)
        Container(width: 26, height: 4, margin: const EdgeInsets.only(right: 5), decoration: BoxDecoration(color: i <= _step ? context.accent : Ink0.line, borderRadius: BorderRadius.circular(2))),
      const Spacer(),
      Text('Step ${_step + 1} of 3', style: ts(13, c: Ink0.faint)),
    ],
  );

  Widget _where() {
    final s = context.storeOnce;
    final p = _chosen;
    final typed = norm(_city.text);
    final options = _state == null || typed.isEmpty || _place != null ? const <Place>[] : placesIn(_state!).where((x) => norm(x.name).startsWith(typed)).take(6).toList();
    final found = p?.place == null ? 0 : s.homeStationsFor(p!);
    final names = p?.place == null ? const <String>[] : s.homeStationNames(p!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 6, runSpacing: 6, children: [for (final e in forYouCountries.entries) Tag(e.value, on: _country == e.key, onTap: () => setState(() => _country = e.key))]),
        const SizedBox(height: 14),
        if (_country == 'US') ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A menu under a tag rather than a dropdown: it opens in the right
              // place on a TV's scaled screen, and a remote moves through it.
              Builder(
                builder: (c) => Tag(
                  _state == null ? 'Pick your state' : usStates[_state] ?? _state!,
                  icon: Icons.expand_more_rounded,
                  onTap: () async {
                    final v = await showMenuBelow<String>(c, [
                      for (final e in usStates.entries) CheckedPopupMenuItem(value: e.key, checked: e.key == _state, height: 38, child: Text(e.value, style: ts(14))),
                    ]);
                    if (v != null && mounted) setState(() => _state = v);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TvField(
                  child: TextField(
                    controller: _city,
                    enabled: _state != null,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: 'City', isDense: true, hintText: _state == null ? 'Pick a state first' : 'Start typing your city'),
                  ),
                ),
              ),
            ],
          ),
          if (options.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final o in options) Tag(o.name, onTap: () => setState(() => _city.text = o.name))]),
          ],
          if (_state != null && typed.isNotEmpty && _place == null && options.isEmpty) ...[
            const SizedBox(height: 8),
            Text('Vesper does not know that city yet. Try the nearest larger one.', style: ts(13, c: Ink0.dim)),
          ],
          if (p?.place != null) ...[
            const SizedBox(height: 14),
            Card0(
              radius: 13,
              pad: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(found > 0 ? Icons.check_circle_rounded : Icons.info_outline_rounded, size: 18, color: found > 0 ? context.accent : Ink0.dim),
                      const SizedBox(width: 8),
                      Expanded(child: Text(found > 0 ? 'Found $found ${found == 1 ? 'channel' : 'channels'} from ${p!.city} in your sources' : 'None of your sources carry stations from ${p!.city}. Nearby cities still show.', style: ts(14))),
                    ],
                  ),
                  if (names.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [for (final n in names) Tag(n), if (found > names.length) Tag('+${found - names.length} more')]),
                  ],
                ],
              ),
            ),
          ],
        ] else
          Text("For You keeps the channels you add from any channel's menu. Local stations and national channels are for the United States only, for now.", style: ts(14, c: Ink0.dim)),
      ],
    );
  }

  Widget _sportsStep() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final sp in _sportsShown)
        Tag(sp, on: _sports.contains(sp), icon: _sports.contains(sp) ? Icons.check_rounded : null, onTap: () => setState(() => _sports.contains(sp) ? _sports.remove(sp) : _sports.add(sp))),
    ],
  );

  Widget _teamsStep() {
    final me = context.storeOnce.forYouPlace?.place;
    final leagues = {for (final sp in _sports) ?_leagueOf[sp]};
    final pool = teams.where((t) => leagues.isEmpty || leagues.contains(t.league)).toList();
    final q = norm(_find.text);
    double miles(Team t) {
      final h = teamHome(t);
      return me == null || h == null ? double.infinity : milesTo(h, me);
    }

    final shown = q.isEmpty
        ? (pool.where((t) => miles(t) <= regionalMiles || _teams.contains(t.key)).toList()..sort((a, b) => miles(a).compareTo(miles(b))))
        : pool.where((t) => t.aliases.any((a) => a.contains(q))).take(12).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TvField(child: TextField(controller: _find, onChanged: (_) => setState(() {}), decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 18), hintText: 'Find any team'))),
        const SizedBox(height: 10),
        if (shown.isEmpty) Text(q.isEmpty ? 'Search for the teams you follow.' : 'No team by that name.', style: ts(14, c: Ink0.dim)),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final t in shown)
                Card0(
                  radius: 10,
                  color: Colors.transparent,
                  pad: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  onTap: () => setState(() => _teams.contains(t.key) ? _teams.remove(t.key) : _teams.add(t.key)),
                  child: Row(
                    children: [
                      Icon(_teams.contains(t.key) ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: _teams.contains(t.key) ? context.accent : Ink0.dim),
                      const SizedBox(width: 10),
                      Expanded(child: Text(t.name, style: ts(14.5))),
                      Text(t.league, style: ts(12.5, c: Ink0.faint)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Where do you live?', 'Sports you follow', 'Your teams'];
    const notes = [
      'Vesper puts your local channels first. This stays on this device.',
      'Pick any. You can change this later in Settings.',
      'Teams near you come first. Their games lead on Sports and Home.',
    ];
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 600,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _dots(),
              const SizedBox(height: 16),
              Text(titles[_step], style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(notes[_step], style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 18),
              Flexible(child: SingleChildScrollView(child: switch (_step) {
                0 => _where(),
                1 => _sportsStep(),
                _ => _teamsStep(),
              })),
              const SizedBox(height: 20),
              Row(
                children: [
                  // Action0 rather than text buttons, so a remote's focus shows on them.
                  if (_step > 0) Action0('Back', onTap: () => setState(() => _step--)),
                  const Spacer(),
                  Action0('Skip', onTap: _skip),
                  const SizedBox(width: 8),
                  Action0(_step == 2 ? 'Done' : 'Next', main: true, start: isTv, onTap: _next),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

