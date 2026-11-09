import 'dart:async';

import 'package:flutter/material.dart';

import '../core/data/for_you_data.dart';
import '../core/data/title_data.dart';
import '../core/db.dart';
import '../ui/look.dart';
import '../ui/tv.dart';

/// Find channels by name and add them to For You without leaving it.
Future<void> showAddToForYou(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _AddChannels());

class _AddChannels extends StatefulWidget {
  const _AddChannels();
  @override
  State<_AddChannels> createState() => _AddChannelsState();
}

class _AddChannelsState extends State<_AddChannels> {
  final _text = TextEditingController();
  Timer? _typing;
  List<Row0> _hits = const [];
  final _added = <String>{};

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _find(String t) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 160), () {
      if (mounted) setState(() => _hits = t.trim().isEmpty ? const [] : context.storeOnce.searchChannels(t, limit: 30));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        width: 560,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add channels to For You', style: ts(21, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('They join For You under Added by you, and stay through refreshes.', style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 16),
              TvField(
                open: true,
                child: TextField(
                  controller: _text,
                  autofocus: !isTv,
                  onChanged: _find,
                  style: ts(15),
                  decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 18), hintText: 'Search your channels'),
                ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: _hits.isEmpty
                    ? Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Text(_text.text.trim().isEmpty ? 'Type a channel name.' : 'No channel by that name.', style: ts(14, c: Ink0.dim)))
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: tvListPad,
                        itemCount: _hits.length,
                        itemBuilder: (_, i) {
                          final c = _hits[i];
                          final id = c['id'] as String;
                          final there = _added.contains(id) || s.inForYou(id);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Logo0(c['logo'] as String?, c['label'] as String, size: 34),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('${c['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5)),
                                      if (c['group_name'] != null) Text('${c['group_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                there
                                    ? Tag('Added', icon: Icons.check_rounded, on: true)
                                    : Tag(
                                        'Add',
                                        icon: Icons.add_rounded,
                                        onTap: () {
                                          s.addToForYou(id);
                                          setState(() => _added.add(id));
                                        },
                                      ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: Action0('Done', main: true, onTap: () => Navigator.of(context).pop()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
