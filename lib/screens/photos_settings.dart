import 'package:flutter/material.dart';

import '../core/data/photos_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'source_page.dart' show SettingLine;

/// Settings, Player photos: the owner's own API-Football key, so players ESPN
/// has no photo of get one on a game's lineups.
class PhotosSection extends StatefulWidget {
  const PhotosSection({super.key});
  @override
  State<PhotosSection> createState() => _PhotosSectionState();
}

class _PhotosSectionState extends State<PhotosSection> {
  final _key = TextEditingController();
  bool? _set;
  bool _busy = false;
  String? _note;
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final k = await context.storeOnce.apiFootballKey();
    if (mounted) setState(() => _set = k != null);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    final problem = await context.storeOnce.saveApiFootballKey(_key.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bad = problem != null;
      _note = problem ?? 'Key saved. Players ESPN has no photo of now get one on the lineups.';
      if (problem == null) {
        _set = true;
        _key.clear();
      }
    });
  }

  Future<void> _remove() async {
    await context.storeOnce.removeApiFootballKey();
    if (mounted) {
      setState(() {
        _set = false;
        _bad = false;
        _note = 'Key removed. Lineups show ESPN\'s photos only.';
      });
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'ESPN has photos of only some players. Add your own free API-Football key from dashboard.api-football.com and the rest get one on a game\'s lineups, from the team\'s squad. Only team names and the key are sent.',
        style: ts(14.5, c: Ink0.dim),
      ),
      const SizedBox(height: 14),
      if (_set == true)
        SettingLine('API-Football key', note: 'Saved in your system keystore.', trailing: Action0('Remove', onTap: _remove))
      else if (_set == false) ...[
        TvField(
          child: TextField(
            controller: _key,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            onSubmitted: (_) => _busy ? null : _save(),
            style: ts(15),
            decoration: const InputDecoration(labelText: 'API-Football key'),
          ),
        ),
        const SizedBox(height: 12),
        Action0(_busy ? 'Checking' : 'Check and save', onTap: _busy ? null : _save),
      ],
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_note!, style: ts(14.5, c: _bad ? Ink0.live : Ink0.good))),
      const SizedBox(height: 22),
      Text('A free key allows 100 requests a day. Vesper asks twice per team, keeps each squad for a week, and stops at 90 a day.', style: ts(13.5, c: Ink0.faint)),
    ],
  );
}
