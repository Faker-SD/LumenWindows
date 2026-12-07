import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/data/our_addons.dart';
import '../core/data/addon_prefs.dart';
import '../core/data/play_extras_data.dart';
import '../core/data/stream_badges.dart';
import '../core/sources/stremio.dart';
import '../ui/look.dart';
import '../ui/net_image.dart';
import 'addon_multi_keys.dart' show MultiChip;

const _gold = Color(0xFFFF6A3D);

/// The streams for a film or episode, laid out as Nuvio's Sources: the title,
/// Reload and Close, a key per addon to see only its streams, then a card
/// per stream with its lines and badges. Used on the title page and in the
/// player, where [now] marks the stream playing.
class StreamsBoard extends StatefulWidget {
  const StreamsBoard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.streams,
    required this.done,
    required this.onPick,
    required this.onReload,
    required this.onClose,
    this.now,
    this.heading = 'Sources',
    this.onMulti,
  });

  /// Something live: a Multi key on each stream (the owner, 2026-12-07).
  final ValueChanged<AddonStream>? onMulti;
  final String heading;
  final String title;
  final String subtitle;

  /// Null while the addons are first asked.
  final List<FoundStream>? streams;
  final bool done;
  final String? now;
  final ValueChanged<AddonStream> onPick;
  final VoidCallback onReload;
  final VoidCallback onClose;
  @override
  State<StreamsBoard> createState() => _StreamsBoardState();
}

class _StreamsBoardState extends State<StreamsBoard> {
  String? _addon;

  Widget _key(String label, VoidCallback onTap) => Material(
    color: const Color(0xFF2A2B30),
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(label, style: ts(15, w: FontWeight.w600)),
      ),
    ),
  );

  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Material(
      color: on ? const Color(0xFFFF6A3D) : const Color(0xFF2A2B30),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Text(
            label,
            style: ts(14.5, w: FontWeight.w600, c: Colors.white),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final all = widget.streams;
    final addons = <String>{for (final f in all ?? const <FoundStream>[]) f.addon}.toList();
    final pick = addons.contains(_addon) ? _addon : null;
    final shown = [
      for (final f in all ?? const <FoundStream>[])
        if (pick == null || f.addon == pick) f,
    ];
    final rules = s.badgesOn ? s.badgeRules : const <BadgeRule>[];
    return Material(
      color: const Color(0xF2141519),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 30, 24, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(widget.heading, style: ts(30, w: FontWeight.w600)),
                ),
                _key('Reload', widget.onReload),
                const SizedBox(width: 10),
                _key('Close', widget.onClose),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 8, 24, 0),
            child: Text(
              widget.subtitle.isEmpty ? widget.title : '${widget.title}  ·  ${widget.subtitle}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts(16, c: Ink0.dim),
            ),
          ),
          if (addons.length > 1)
            SizedBox(
              height: 70,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(30, 18, 24, 8),
                children: [
                  _chip('All', pick == null, () => setState(() => _addon = null)),
                  for (final a in addons) _chip(a, pick == a, () => setState(() => _addon = a)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          // Still asking: a quiet line at the top, over what has come so far.
          if (!widget.done)
            Padding(
              padding: const EdgeInsets.fromLTRB(30, 0, 24, 12),
              child: Row(
                children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _gold)),
                  const SizedBox(width: 10),
                  Text('Loading…', style: ts(14.5, c: Ink0.dim)),
                ],
              ),
            ),
          Expanded(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(30),
                    child: widget.done
                        ? Text(
                            'No stream found. Your stream addon, such as AIOStreams, may still be searching: press Reload in a moment.',
                            style: ts(15, c: Ink0.dim),
                          )
                        : const SizedBox(),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => StreamCard(
                      shown[i],
                      rules: rules,
                      details: s.streamDetails,
                      on: shown[i].stream.url == widget.now,
                      onTap: () => widget.onPick(shown[i].stream),
                      multi: widget.onMulti == null ? null : MultiChip(onTap: () => widget.onMulti!(shown[i].stream)),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One stream: its name, its detail lines and its badges.
class StreamCard extends StatelessWidget {
  const StreamCard(this.f, {super.key, required this.rules, required this.details, required this.on, required this.onTap, this.multi});

  /// Multi's key, on the right.
  final Widget? multi;
  final FoundStream f;
  final List<BadgeRule> rules;
  final bool details;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final st = f.stream;
    final name = st.name.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).join('  ');
    final lines = st.title.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    final badges = badgesFor(st, rules);
    return Material(
      color: on ? const Color(0xFF2E2A20) : const Color(0xFF1F2025),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: on ? _gold : Colors.transparent, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: on ? null : onTap,
        mouseCursor: on ? SystemMouseCursors.basic : SystemMouseCursors.click,
        hoverColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? f.addon : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ts(16.5, w: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    if (details) ...[
                      for (final l in lines.take(7))
                        Text(
                          l,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(13.5, c: Ink0.dim).copyWith(height: 1.4),
                        ),
                    ] else if (lines.isNotEmpty)
                      Text(
                        lines.join('  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(13.5, c: Ink0.dim),
                      ),
                    if (badges.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [for (final b in badges) Badge0(b)]),
                    ],
                  ],
                ),
              ),
              if (multi case final m?) Padding(padding: const EdgeInsets.only(left: 8), child: m),
              if (on)
                const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Icon(Icons.check_rounded, color: _gold),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A badge: an outline, or filled in its colour; the size is plain text.
class Badge0 extends StatelessWidget {
  const Badge0(this.b, {super.key});
  final BadgeRule b;
  @override
  Widget build(BuildContext context) {
    final c = b.color;
    if (b.label.startsWith('SIZE ')) {
      return Text(
        b.label,
        style: ts(11.5, w: FontWeight.w800, c: Ink0.dim),
      );
    }
    final word = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: b.border ?? c ?? Colors.white70, width: 1.2),
      ),
      child: Text(
        b.label,
        style: ts(11.5, w: FontWeight.w800, c: b.text ?? (c == null ? Colors.white : (c.computeLuminance() > 0.4 ? Colors.black : Colors.white))),
      ),
    );
    final image = b.image;
    if (image == null) return word;
    // A set's picture, as tall as a word badge; the word if it cannot load.
    return Tooltip(
      message: b.label,
      child: image.toLowerCase().split('?').first.endsWith('.svg')
          ? SvgPicture.network(image, height: 20, placeholderBuilder: (_) => word, errorBuilder: (_, _, _) => word)
          : NetImage(image, height: 20, fit: BoxFit.contain, failed: word, retrying: word),
    );
  }
}

/// Settings, Streams: badges on/off, and the owner's own rules as JSON.
class BadgesSetting extends StatefulWidget {
  const BadgesSetting({super.key});
  @override
  State<BadgesSetting> createState() => _BadgesSettingState();
}

class _BadgesSettingState extends State<BadgesSetting> {
  final _from = TextEditingController();
  String? _note;
  bool _busy = false;

  @override
  void dispose() {
    _from.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = context.storeOnce;
    setState(() => _busy = true);
    try {
      final n = await s.loadBadges(_from.text);
      _from.clear();
      _note = '$n badge${n == 1 ? '' : 's'} read.';
    } on Object catch (e) {
      _note = e is FormatException ? e.message : 'That did not read as badges.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final own = s.badgeJson.isNotEmpty;
    return Group0(
      children: [
        ListTile(
          title: Text('Show badges', style: ts(15.5, w: FontWeight.w600)),
          subtitle: Text('4K, WebDL, Vision, HEVC, Atmos, 5.1 and the size, read from each stream\'s name and details.', style: ts(13, c: Ink0.dim)),
          trailing: Switch(value: s.badgesOn, onChanged: (v) => s.badgesOn = v),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                own ? 'Your own badges are in use, before Lumen\'s.' : 'Your own badges: a JSON file\'s path, a web address to one, or the JSON itself.',
                style: ts(13.5, c: Ink0.dim),
              ),
              const SizedBox(height: 4),
              Text(
                '[{"pattern": "remux", "label": "REMUX", "color": "#D4A84A"}]  ·  add {"builtIn": false, "badges": [...]} to use only yours.',
                style: ts(12.5, c: Ink0.faint),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _from,
                      style: ts(14.5),
                      maxLines: 1,
                      decoration: const InputDecoration(labelText: r'C:\Users\you\badges.json, https://… or [ … ]'),
                      onSubmitted: (_) => _load(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(onPressed: _busy ? null : _load, child: Text(_busy ? 'Reading' : 'Load')),
                  if (own) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => setState(() {
                        s.clearBadges();
                        _note = 'Back to Lumen\'s badges.';
                      }),
                      child: const Text('Remove mine'),
                    ),
                  ],
                ],
              ),
              if (_note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_note!, style: ts(13.5, c: Ink0.dim)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sources in the player: the streams for what is playing, asked again on Reload.
class PlayerSources extends StatefulWidget {
  const PlayerSources({
    super.key,
    required this.item,
    required this.type,
    required this.id,
    required this.subtitle,
    required this.now,
    required this.onPick,
    required this.onClose,
    this.onMulti,
  });
  final ValueChanged<AddonStream>? onMulti;
  final AddonItem item;
  final String type;
  final String id;
  final String subtitle;
  final AddonStream now;
  final ValueChanged<AddonStream> onPick;
  final VoidCallback onClose;
  @override
  State<PlayerSources> createState() => _PlayerSourcesState();
}

class _PlayerSourcesState extends State<PlayerSources> {
  List<FoundStream>? _all;
  bool _done = false;
  void Function()? _stop;

  @override
  void initState() {
    super.initState();
    _find();
  }

  // The streams asked for as the title's page opened, or as it began, show at
  // once; Reload asks the addons again.
  void _find({bool fresh = false}) {
    final s = context.storeOnce;
    _stop?.call();
    var first = true;
    _stop = s.streamsNow(widget.type, widget.id, (got, done) {
      final all = got.isEmpty && !done ? null : arrangeStreams(got, sort: s.streamSort, hide: s.streamHide);
      if (first) {
        _all = all;
        _done = done;
      } else if (mounted) {
        setState(() {
          _all = all;
          _done = done;
        });
      }
    }, fresh: fresh);
    first = false;
    if (fresh && mounted) setState(() {});
  }

  @override
  void dispose() {
    _stop?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamsBoard(
    title: widget.item.name,
    subtitle: widget.subtitle,
    streams: _all,
    done: _done,
    now: widget.now.url,
    onPick: widget.onPick,
    onReload: () => _find(fresh: true),
    onClose: widget.onClose,
    onMulti: widget.onMulti,
  );
}
