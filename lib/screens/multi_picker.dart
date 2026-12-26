import 'dart:async';

import 'package:flutter/material.dart';

import '../core/brain/finder.dart';
import '../core/data/channel_data.dart';
import '../core/data/play_data.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'addon_multi_pick.dart' show GameMinute;
import 'channel_menu.dart' show ChannelNumber;
import 'flag_logo.dart';

/// What the picker hands back. `why` is set when the brain chose the channel.
class PickedChannel {
  const PickedChannel(this.id, [this.why]);
  final String id;
  final String? why;
}

const _rowH = 66.0;
const _inGroup = 40;

/// Find a channel by name or number, or a live game by what is on. Before any
/// typing, the rest of [near]'s group comes first, since a second tile is
/// usually a sibling of the first.
class ChannelPicker extends StatefulWidget {
  const ChannelPicker({super.key, required this.store, this.near});
  final Store store;
  final String? near;
  @override
  State<ChannelPicker> createState() => _ChannelPickerState();
}

class _ChannelPickerState extends State<ChannelPicker> {
  static const _page = 60;
  final _rows = <Row0>[];
  final _feeds = <String, List<Feed>>{};
  late final _games = widget.store.liveGames();
  late final _nearRow = widget.near == null ? null : widget.store.channelRow(widget.near!);
  late final _group = () {
    final cat = _nearRow?['category_id'] as int?;
    if (cat == null) return const <Row0>[];
    return widget.store.channelPage(ChannelView(group: cat), limit: _inGroup).where((r) => r['id'] != widget.near).toList();
  }();
  late final _groupIds = {for (final r in _group) r['id']};
  Timer? _wait;
  String _text = '';
  bool _sports = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _more();
  }

  void _more() {
    if (_done) return;
    final got = widget.store.pickChannels(_text, limit: _page, offset: _rows.length);
    _rows.addAll(got);
    _done = got.length < _page;
  }

  void _search(String s) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() {
        _text = s;
        _rows.clear();
        _done = false;
        _more();
      });
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _nearRow?['label'];
    return Dialog(
      child: SizedBox(
        width: 720,
        height: 600,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(name == null ? 'Add a channel' : 'Watch alongside $name', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(19, w: FontWeight.w600))),
                  const SizedBox(width: 12),
                  Picker0<bool>(items: const {false: 'Channels', true: 'Sports'}, value: _sports, onPick: (v) => setState(() => _sports = v)),
                ],
              ),
              const SizedBox(height: 12),
              if (!_sports)
                TvField(
                  child: TextField(
                    autofocus: !isTv,
                    onChanged: _search,
                    style: ts(15),
                    decoration: InputDecoration(isDense: true, hintText: 'Name or number', hintStyle: ts(15, c: Ink0.faint), prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Ink0.dim)),
                  ),
                ),
              const SizedBox(height: 10),
              Expanded(child: TvStart(child: _sports ? _gameList() : _channelList())),
            ],
          ),
        ),
      ),
    );
  }

  Widget _head(String text) => Padding(padding: const EdgeInsets.only(left: 8, top: 8, bottom: 6), child: Text(text, style: ts(12.5, w: FontWeight.w500, c: Ink0.faint)));

  Widget _channelList() {
    final top = _text.trim().isEmpty ? _group : const <Row0>[];
    final rest = top.isEmpty ? _rows : _rows.where((r) => !_groupIds.contains(r['id'])).toList();
    if (top.isEmpty && rest.isEmpty) return Center(child: Text('Nothing matches.', style: ts(14.5, c: Ink0.dim)));
    final entries = <Object>[
      if (top.isNotEmpty) 'In this group',
      ...top,
      if (top.isNotEmpty) 'All channels',
      ...rest,
    ];
    return ListView.builder(
      padding: tvListPad,
      itemCount: entries.length,
      itemBuilder: (_, i) {
        if (i == entries.length - 1) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_done) setState(_more);
          });
        }
        final e = entries[i];
        return e is String ? _head(e) : _ChannelRow(e as Row0, onTap: () => Navigator.of(context).pop(PickedChannel((e)['id'] as String)));
      },
    );
  }

  Widget _gameList() {
    if (_games.isEmpty) return Center(child: Text('No games are live right now.', style: ts(14.5, c: Ink0.dim)));
    return ListView.builder(
      itemCount: _games.length,
      itemBuilder: (_, i) {
        final g = _games[i];
        final feeds = _feeds[g['id'] as String] ??= widget.store.scout.feeds(g);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // the teams' whole names, the score beside each (the owner, 2026-12-21: GW 50 at USU 50 said little)
              Row(children: [
                GameMinute(g),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g['kind'] == 'team' || g['kind'] == null ? '${g['away'] ?? g['away_short']} ${g['away_score'] ?? ''}  at  ${g['home'] ?? g['home_short']} ${g['home_score'] ?? ''}' : gameTitle(g), style: ts(15, w: FontWeight.w600)),
              Text('${g['league']}', style: ts(12.5, c: Ink0.faint)),
                ])),
              ]),
              if (feeds.isEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('No channel found for this game.', style: ts(13, c: Ink0.dim))),
              // The reason and certainty sit on each row, and nothing plays until one is pressed.
              // the three channels that carry it best (the owner, 2026-12-21)
              for (final f in feeds.take(3))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: FlagLogo.of(context, Logo0(f.logo, f.title, size: 30), f.id, flag: 16),
                  title: Text(f.title, overflow: TextOverflow.ellipsis, style: ts(14)),
                  subtitle: Text('${f.certainty}: ${f.why}', overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.dim)),
                  onTap: () => Navigator.of(context).pop(PickedChannel(f.id, '${f.certainty}: ${f.why}')),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A channel with what is on it now and what comes next.
class _ChannelRow extends StatelessWidget {
  const _ChannelRow(this.r, {required this.onTap});
  final Row0 r;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final start = r['now_start'] as int?;
    final end = r['now_end'] as int?;
    final next = r['next_title'] as String?;
    final nextAt = r['next_start'] as int?;
    return SizedBox(
      height: _rowH,
      child: Card0(
        onTap: onTap,
        radius: 12,
        color: Colors.transparent,
        pad: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            ChannelNumber(r['number'] as int?, width: 46),
            const SizedBox(width: 8),
            Logo0(r['logo'] as String?, r['title'] as String, size: 38),
            const SizedBox(width: 12),
            Expanded(flex: 4, child: Text('${r['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500))),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text((r['now_title'] as String?) ?? 'Nothing listed', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, c: r['now_title'] == null ? Ink0.faint : Ink0.text)),
                  if (start != null && end != null && end > start) ...[const SizedBox(height: 4), Bar0((nowS() - start) / (end - start), height: 2, color: Ink0.dim)],
                  if (next != null && nextAt != null) ...[const SizedBox(height: 3), Text('Next ${clock(nextAt)}  $next', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint))],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
