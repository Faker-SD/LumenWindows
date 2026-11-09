import 'package:flutter/material.dart';

import '../core/data/highlights_data.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'highlights.dart' show highlightsPlayHere;
import 'source_page.dart' show SettingLine;

/// Settings, Highlights: the owner's own YouTube key, so a finished game's
/// highlights play inside Vesper.
class HighlightsSection extends StatefulWidget {
  const HighlightsSection({super.key});
  @override
  State<HighlightsSection> createState() => _HighlightsSectionState();
}

class _HighlightsSectionState extends State<HighlightsSection> {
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
    final k = await context.storeOnce.youtubeKey();
    if (mounted) setState(() => _set = k != null);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    final problem = await context.storeOnce.saveYoutubeKey(_key.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bad = problem != null;
      _note = problem ?? 'Key saved. Official highlights now play inside Vesper.';
      if (problem == null) {
        _set = true;
        _key.clear();
      }
    });
  }

  Future<void> _remove() async {
    await context.storeOnce.removeYoutubeKey();
    if (mounted) {
      setState(() {
        _set = false;
        _bad = false;
        _note = highlightsPlayHere ? 'Key removed. Highlights open in your browser again.' : 'Key removed.';
      });
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  // Off Windows highlights do not play, so a key would do nothing here.
  Widget _elsewhere() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Official highlights play in Vesper on a Windows PC, with a YouTube key added there. They are not available on this TV.', style: ts(14.5, c: Ink0.dim)),
      if (_set == true) ...[
        const SizedBox(height: 14),
        SettingLine('YouTube key', note: 'Saved in your system keystore.', trailing: Action0('Remove', onTap: _remove)),
      ],
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_note!, style: ts(14.5, c: Ink0.good))),
    ],
  );

  @override
  Widget build(BuildContext context) => !highlightsPlayHere ? _elsewhere() : Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Add your own free YouTube Data API v3 key from Google Cloud and Official highlights on a finished game play inside Vesper: the first video YouTube finds for the two teams. Without a key, the button opens the search in your browser.',
        style: ts(14.5, c: Ink0.dim),
      ),
      const SizedBox(height: 14),
      if (_set == true)
        SettingLine('YouTube key', note: 'Saved in your system keystore.', trailing: Action0('Remove', onTap: _remove))
      else if (_set == false) ...[
        TvField(
          child: TextField(
            controller: _key,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            onSubmitted: (_) => _busy ? null : _save(),
            style: ts(15),
            decoration: const InputDecoration(labelText: 'YouTube key'),
          ),
        ),
        const SizedBox(height: 12),
        Action0(_busy ? 'Checking' : 'Check and save', onTap: _busy ? null : _save),
      ],
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_note!, style: ts(14.5, c: _bad ? Ink0.live : Ink0.good))),
      const SizedBox(height: 22),
      Text('Each search uses a little of the key\'s free daily allowance. Vesper searches once per game while it is open.', style: ts(13.5, c: Ink0.faint)),
    ],
  );
}
