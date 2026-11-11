import 'package:flutter/material.dart';

import '../../core/data/tracking_data.dart';
import '../../core/sources/mdblist.dart';
import '../../ui/look.dart';
import '../../ui/watch_look.dart';

// Ratings from several sites on a title's page, as Nuvio shows them (the
// owner's ask, 2026-11-10): IMDb, TMDB, Rotten Tomatoes, the audience score,
// Metacritic, Letterboxd, Trakt and MAL, all through one MDBList key the
// person saves in Movies & Shows' settings. Kept a week per title on this PC.
// Without a key, nothing shows here and the page keeps IMDb's own.

const _colors = {
  'imdb': Color(0xFFF5C518),
  'tmdb': Color(0xFF01B4E4),
  'tomatoes': Color(0xFFFA320A),
  'popcorn': Color(0xFFFA6E0A),
  'metacritic': Color(0xFF66CC33),
  'letterboxd': Color(0xFF40BCF4),
  'trakt': Color(0xFFED1C24),
  'mal': Color(0xFF2E51A2),
};

const _short = {'imdb': 'IMDb', 'tmdb': 'TMDB', 'tomatoes': 'RT', 'popcorn': 'Audience', 'metacritic': 'Meta', 'letterboxd': 'Letterboxd', 'trakt': 'Trakt', 'mal': 'MAL'};

class WatchRatings extends StatefulWidget {
  const WatchRatings({super.key, required this.id, required this.show, required this.size, this.imdb});
  /// The addon's own IMDb rating, shown alone while MDBList has none.
  final String? imdb;
  final String id;
  final bool show;
  final double size;
  @override
  State<WatchRatings> createState() => _WatchRatingsState();
}

class _WatchRatingsState extends State<WatchRatings> {
  late final Future<List<Rating>> _got = context.storeOnce.mdbRatings(widget.id, show: widget.show);

  Widget _one(Rating r) {
    final c = _colors[r.source] ?? W0.text2;
    return Tooltip(
      message: ratingNames[r.source] ?? r.source,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
            child: Text(_short[r.source] ?? r.source, style: wt(widget.size * 0.7, w: FontWeight.w900, c: Colors.black)),
          ),
          const SizedBox(width: 6),
          Text(ratingText(r), style: wt(widget.size, w: FontWeight.w700, c: c)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Rating>>(
    future: _got,
    builder: (_, snap) {
      var got = snap.data ?? const <Rating>[];
      if (got.isEmpty && widget.imdb != null && snap.connectionState == ConnectionState.done) got = [(source: 'imdb', value: double.tryParse(widget.imdb!), score: null)];
      if (got.isEmpty || got.first.value == null && got.first.score == null) return const SizedBox.shrink();
      return Padding(padding: const EdgeInsets.only(top: 12), child: Wrap(spacing: 16, runSpacing: 8, children: [for (final r in got) _one(r)]));
    },
  );
}

/// The MDBList key, in Movies & Shows' settings: paste, check, keep in the keystore.
class MdbListKeyRow extends StatefulWidget {
  const MdbListKeyRow({super.key});
  @override
  State<MdbListKeyRow> createState() => _MdbListKeyRowState();
}

class _MdbListKeyRowState extends State<MdbListKeyRow> {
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
    final k = await context.storeOnce.mdbListKey();
    if (mounted) setState(() => _set = k != null);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final problem = await context.storeOnce.saveMdbListKey(_key.text);
    if (!mounted) return;
    if (problem == null) _key.clear();
    setState(() {
      _busy = false;
      _note = problem ?? 'Connected. Each title\'s page now shows ratings from several sites.';
    });
    await _read();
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
      if (_set == true)
        Row(
          children: [
            Text('Connected', style: wt(15, w: FontWeight.w700, c: W0.accent)),
            const SizedBox(width: 12),
            TextButton(
              onPressed: () async {
                await context.storeOnce.removeMdbListKey();
                await _read();
                if (mounted) setState(() => _note = 'Key removed.');
              },
              child: const Text('Remove the key'),
            ),
          ],
        )
      else
        Row(
          children: [
            SizedBox(
              width: 340,
              child: TextField(controller: _key, obscureText: true, decoration: const InputDecoration(hintText: 'Paste your key from mdblist.com/preferences', isDense: true)),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Checking…' : 'Save')),
          ],
        ),
      if (_note case final n?) Padding(padding: const EdgeInsets.only(top: 6), child: Text(n, style: ts(13.5, c: Ink0.dim))),
    ],
  );
}
