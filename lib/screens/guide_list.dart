import '../core/data/channel_data.dart';
import '../core/data/for_you_data.dart';
import '../core/data/my_group_data.dart';
import '../core/store.dart';
import 'channel_dialogs.dart' show ChannelList;

// The list the Guide shows, kept between visits: For You, Starred, Recently
// watched, one of your groups or a channel group. All channels keeps nothing.

const guideListPref = 'guide.list';

String? _keyOf(ChannelView v) => switch (v) {
  ChannelView(myGroup: forYouGroup) => 'for-you',
  ChannelView(myGroup: final int m) => 'm:$m',
  ChannelView(group: final int g) => 'g:$g',
  ChannelView(starred: true) => 'starred',
  ChannelView(recent: true) => 'recent',
  _ => null,
};

/// Keeps [list] as the Guide's list, and gives it back. Null is All channels.
ChannelList? keepGuideList(Store s, ChannelList? list) {
  s.setPref(guideListPref, list == null ? '' : _keyOf(list.view) ?? '');
  return list;
}

/// The list the Guide was left on, while it is still there: a group that was
/// deleted, or For You on a profile without it, falls back to All channels.
ChannelList? keptGuideList(Store s) {
  final k = s.pref(guideListPref) ?? '';
  int? id(String prefix) => k.startsWith(prefix) ? int.tryParse(k.substring(prefix.length)) : null;
  final mine = id('m:'), group = id('g:');
  if (k == 'for-you') return s.hasForYou ? const ChannelList(ChannelView(myGroup: forYouGroup), 'For You') : null;
  if (k == 'starred') return const ChannelList(ChannelView(starred: true), 'Starred');
  if (k == 'recent') return const ChannelList(ChannelView(recent: true), 'Recently watched');
  if (mine != null) {
    final g = s.myGroups().where((g) => g['id'] == mine).firstOrNull;
    return g == null ? null : ChannelList(ChannelView(myGroup: mine), '${g['name']}');
  }
  if (group != null) {
    final g = s.categories('live').where((g) => g['id'] == group).firstOrNull;
    return g == null ? null : ChannelList(ChannelView(group: group), '${g['name']}');
  }
  return null;
}

/// Lists whose order means something keep it, whatever the Guide's starred
/// first setting says: Recently watched, and For You in the order Live shows.
bool keepsOwnOrder(ChannelView v) => v.recent || v.myGroup == forYouGroup;

/// Whether the list [v] still has somewhere to come from.
bool guideListThere(Store s, ChannelView v) {
  if (v.myGroup == forYouGroup) return s.hasForYou;
  if (v.myGroup != null) return s.myGroups().any((g) => g['id'] == v.myGroup);
  if (v.group != null) return s.categories('live').any((g) => g['id'] == v.group);
  return true;
}
