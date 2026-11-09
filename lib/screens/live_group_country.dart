import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/data/explore_data.dart';
import '../core/sources/normalize.dart';
import '../ui/look.dart';
import 'live_explore.dart';

/// Picks by hand the country a channel group is from, for names that do not
/// say it, as GENERAL or FORMULA 1 ONBOARDS. Kept by the group's name, so it
/// holds through a playlist refresh. Automatic goes back to reading the name.
Future<void> pickGroupCountry(BuildContext context, String group) async {
  final s = context.storeOnce;
  final picked = await showDialog<String>(context: context, builder: (_) => _CountryPick(group));
  if (picked == null) return;
  final map = <String, Object?>{};
  try {
    map.addAll((jsonDecode(s.pref(groupCountryPref) ?? '{}') as Map).cast<String, Object?>());
  } catch (_) {}
  picked.isEmpty ? map.remove(group) : map[group] = picked;
  s.setPref(groupCountryPref, jsonEncode(map));
  s.changed();
}

class _CountryPick extends StatefulWidget {
  const _CountryPick(this.group);
  final String group;
  @override
  State<_CountryPick> createState() => _CountryPickState();
}

class _CountryPickState extends State<_CountryPick> {
  final _all = allCountries;
  var _text = '';

  Widget _row(Widget lead, String label, bool on, String value) => ListTile(
    leading: SizedBox(width: 26, child: Center(child: lead)),
    title: Text(label, style: ts(14.5, w: on ? FontWeight.w600 : FontWeight.w400)),
    trailing: on ? Icon(Icons.check_rounded, size: 18, color: context.accent) : null,
    dense: true,
    onTap: () => Navigator.pop(context, value),
  );

  @override
  Widget build(BuildContext context) {
    final now = countryOf(widget.group);
    final hand = countryPicked(widget.group);
    final t = norm(_text);
    final list = [for (final c in _all) if (t.isEmpty || norm(c.name).contains(t) || c.code.toLowerCase() == t) c];
    return Dialog(
      child: SizedBox(
        width: 420,
        height: 600,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Country', style: ts(22, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(plainLabel(widget.group), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: Ink0.dim)),
              const SizedBox(height: 12),
              TextField(autofocus: true, style: ts(14.5), decoration: const InputDecoration(hintText: 'Find a country', prefixIcon: Icon(Icons.search_rounded, size: 19)), onChanged: (v) => setState(() => _text = v.trim())),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: [
                    if (t.isEmpty) _row(const Icon(Icons.auto_awesome_rounded, size: 17, color: Ink0.dim), 'Automatic, from its name', !hand, ''),
                    for (final c in list) _row(foldMark(Fold(c.code, c.name, country: c)), c.name, hand && now?.code == c.code, c.code),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
