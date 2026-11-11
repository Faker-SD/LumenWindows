import 'dart:convert';

import '../store.dart';
import 'addon_data.dart' show AddonData;
import 'player_prefs.dart' show contentLanguages;

// Which subtitle languages the player lists, and in what order: Movies &
// Shows' Playback settings, per profile (the owner's ask, 2026-11-09).

const subLangsPref = 'watch.sub_langs';

/// Most addon subtitles listed per language; 0 lists all (the owner, 2026-11-10).
const subMostPref = 'watch.sub_most';

/// English, then Spanish and Latin American Spanish, until the person sets an order.
const defaultSubOrder = ['English', 'Spanish', 'Spanish (Latin America)'];

/// Every language the settings list, in the default order.
List<String> get subLangChoices {
  final all = <String>{...defaultSubOrder, 'Portuguese (Brazil)', for (final l in contentLanguages) l.name, 'Russian'};
  final rest = all.where((n) => !defaultSubOrder.contains(n)).toList()..sort();
  return [...defaultSubOrder, ...rest];
}

/// The order to list languages in, and the ones never listed.
class SubLangs {
  const SubLangs(this.order, this.hidden);
  final List<String> order;
  final Set<String> hidden;
}

extension SubLangsData on Store {
  int get subMost => int.tryParse(watchPref(subMostPref) ?? '') ?? 0;

  SubLangs get subLangs {
    try {
      final j = jsonDecode(watchPref(subLangsPref) ?? '');
      if (j is Map) {
        final order = [for (final n in j['order'] as List? ?? const []) '$n'];
        return SubLangs(order.isEmpty ? defaultSubOrder : order, {for (final n in j['hidden'] as List? ?? const []) '$n'});
      }
    } catch (_) {
      // Unset or spoiled: the default.
    }
    return const SubLangs(defaultSubOrder, {});
  }

  void setSubLangs(List<String> order, Set<String> hidden) => setWatchPref(subLangsPref, jsonEncode({'order': order, 'hidden': hidden.toList()}));
}
