import 'package:flutter/material.dart';

import '../ui/look.dart';
import '../ui/tv.dart';
import 'channels_section.dart';
import 'for_you_settings.dart';
import 'highlights_settings.dart';
import 'photos_settings.dart';
import 'profiles.dart' show ProfilesSection;
import 'settings_about.dart';
import 'settings_device.dart';
import 'settings_keyboard.dart';
import 'settings_live_proxy.dart';
import 'settings_look.dart';
import 'settings_playback.dart';
import 'settings_watching.dart';
import 'source_sections.dart';
import 'titles.dart' show MovieDetailsSection;
import 'watch/watch_account.dart' show WatchAccount;

const settingsSections = <(String, IconData)>[
  ('Overview', Icons.space_dashboard_rounded),
  ('Account', Icons.account_circle_rounded),
  ('Sources', Icons.dns_rounded),
  ('VPN for Live TV', Icons.vpn_lock_rounded),
  ('Channels', Icons.format_list_bulleted_rounded),
  ('Guide', Icons.view_timeline_rounded),
  ('Profiles', Icons.people_rounded),
  ('Movie details', Icons.movie_filter_rounded),
  ('Appearance', Icons.palette_rounded),
  ('Interface', Icons.dashboard_customize_rounded),
  ('Keyboard and input', Icons.keyboard_rounded),
  ('Playback', Icons.play_circle_rounded),
  ('Recording', Icons.fiber_smart_record_rounded),
  ('Sports', Icons.emoji_events_rounded),
  ('For You', Icons.near_me_rounded),
  ('Highlights', Icons.smart_display_rounded),
  ('Player photos', Icons.face_retouching_natural_rounded),
  ('Watch history', Icons.history_rounded),
  ('Privacy', Icons.shield_rounded),
  ('Storage', Icons.storage_rounded),
  ('Advanced', Icons.tune_rounded),
  ('Support', Icons.support_rounded),
  ('About', Icons.info_rounded),
];

/// The rail in runs, so a long list stays easy to scan. Null has no heading.
const settingsGroups = <(String?, List<String>)>[
  // The same Vesper account as Movies & Shows' (the owner, 2026-11-17): one
  // sign-in brings profiles, settings, addons and Live TV sources, with their
  // usernames and passwords, to another device.
  (null, ['Overview', 'Account']),
  ('Your library', ['Sources', 'VPN for Live TV', 'Channels', 'Guide', 'Profiles', 'Movie details']),
  ('Look and feel', ['Appearance', 'Interface', 'Keyboard and input']),
  ('Watching', ['Playback', 'Recording', 'Sports', 'For You', 'Highlights', 'Player photos']),
  ('Your data', ['Watch history', 'Privacy', 'Storage']),
  ('Help', ['Advanced', 'Support', 'About']),
];

/// One line on what each section is for.
const settingsBlurbs = {
  'Overview': 'Everything you can change, grouped the way you use it.',
  'Account': 'Sign in to your Vesper account, and your sources, profiles and settings follow you to every device.',
  'Sources': 'Where your channels, movies and series come from.',
  'VPN for Live TV': 'Live TV through your VPN\'s proxy, Movies & Shows without.',
  'Channels': 'Which channels show, and in what order.',
  'Guide': 'Where the schedule comes from, and how it lines up.',
  'Profiles': 'Separate stars and history for each person, and Kids mode.',
  'Movie details': 'Overviews, cast and backdrops, with your own key.',
  'Appearance': 'Theme, accent color and the side menu.',
  'Interface': 'How big things are, where Vesper opens and how times read.',
  'Keyboard and input': 'Shortcuts, and changing any key.',
  'Playback': 'Episodes, buffering, picture, sound and subtitles.',
  'Recording': 'Where recordings go, and their extra time.',
  'Sports': 'How games and scores appear, and which feed comes first.',
  'For You': 'Where you live, and what gathers in For You.',
  'Highlights': 'Game highlights inside Vesper, with your own YouTube key.',
  'Player photos': 'Photos of the players ESPN has none of, with your own API-Football key.',
  'Watch history': 'What Vesper remembers about what you watch.',
  'Privacy': 'Exactly what leaves this device, and deleting your data.',
  'Storage': 'What Vesper keeps here, how much room it takes, and clearing it.',
  'Advanced': 'Backups, settings files, logs and the user agent.',
  'Support': 'Save a problem report you can read first.',
  'About': 'Version, what is new and licenses.',
};

// What the search box can find. Each entry names something on that section's page.
const _searchable = <String, Map<String, String>>{
  'Overview': {'Everything in Settings': 'start summary all'},
  'Account': {'Sign in': 'vesper account login log in username email password sync devices sign out'},
  'Sources': {'Add a source': 'account playlist m3u xtream server login phone qr code stalker portal mac antenna tuner hdhomerun file backup restore', 'Edit sign-in': 'server username password change link', 'Name and color': 'rename colour icon mark', 'Choose groups': 'hide show categories', 'Set up the guide': 'epg xmltv gz link file programmes refresh interval offset time', 'Rename, refresh and remove': 'interval stream limit expiry expires check connection sync next'},
  'VPN for Live TV': {'Use a proxy for Live TV': 'vpn nordvpn socks5 socks http https proxy split tunnel blocked provider surfshark', 'Test': 'check connection ip country'},
  'Channels': {'Hidden channels': 'restore review show', 'Clean up channels': 'hide country language kind show everything again', 'Group order': 'sort arrange move'},
  'Appearance': {'Theme': 'dark black oled look nightfall harbor moss hearth plum', 'Accent color': 'theme colour look', 'Menu labels': 'sidebar side menu collapse icons only narrow', 'Side menu': 'menu items hide reorder order move reset', 'Movies and Series': 'movies series vod films shows library provider source menu home'},
  'Interface': {'Interface size': 'zoom scale bigger smaller larger ctrl wheel percent', 'Density': 'compact comfortable large rows spacing room', 'Open Vesper on': 'start launch startup first screen last', 'Clock': '12 24 hour time am pm format', 'Guide layout': 'grid list', 'Guide rows': 'size compact standard large height', 'Guide style': 'channel numbers logos time left mark sports', 'Movies sort order': 'recently added title year rating', 'Series sort order': 'recently added title year rating', 'Home sections': 'customize reset rows layout', 'Clean up channel names': 'prefix country vip tags raw provider', 'Group channel copies': 'variants uhd fhd hd sd duplicates one row', 'Start Vesper with the TV': 'tv box boot power on wake startup launch automatically', 'Use Vesper as the home screen': 'home button launcher default apps tv box'},
  'Keyboard and input': {'Shortcuts': 'keys hotkeys f1 help list', 'Change a key': 'remap rebind assign custom', 'Reset all keys': 'default restore'},
  'Playback': {'Auto-play next episode': 'autoplay series binge', 'Next episode button': 'skip credits card', 'Open to last channel': 'instant start launch startup', 'Keep playing when I leave the player': 'pop out mini player picture in picture floating window', 'Buffer': 'cache seconds delay behind live interruptions', 'Live rewind buffer': 'memory timeshift rewind', 'Channel switching delay': 'zap zapping pause ms', 'Offer to switch freezing streams': 'stall buffering feed fallback', 'Check feeds before offering': 'spare stream background', 'Lower quality to stop buffering': 'resolution adaptive', 'Hide the controls after': 'timeout overlay never seconds', 'Show stream details': 'codec bitrate readout info', 'Resume': 'continue position', 'Deinterlace': 'combing interlaced picture', 'Picture shape': 'aspect ratio fit fill stretch 16:9 4:3', 'Zoom': 'crop picture', 'Preferred audio language': 'track sound dub', 'Previews start with sound': 'mute muted', 'Remember volume': 'level sound', 'Audio delay': 'sync lips lag', 'Volume boost': 'louder gain quiet', 'Dolby and DTS passthrough': 'surround receiver soundbar hdmi spdif optical', 'Preferred subtitle language': 'captions cc', 'Turn subtitles on automatically': 'captions cc', 'Subtitle size': 'captions text font', 'Subtitle color': 'captions text white yellow green cyan pink orange', 'Subtitle outline color': 'captions edge border black navy', 'Subtitle outline thickness': 'captions edge border stroke', 'Subtitle background box': 'captions shade opacity dark', 'Subtitle position': 'captions height', 'Video decoding': 'hardware software safe mode gpu green black broken', 'Simple rendering': 'flicker glitches graphics', 'Decoding threads': 'software cpu', 'Reset playback settings': 'default restore'},
  'Recording': {'Recordings folder': 'clips capture save choose open location', 'Start early': 'padding before', 'End late': 'padding after extra time'},
  'Guide': {'Guide sources': 'epg xmltv listings link file add a guide programmes interval source', 'Guide time': 'epg early late shift offset hours minutes', 'Guide coverage': 'epg xmltv listings', 'Review matches': 'epg link fix suggestions accept lock', 'Keep the guide on now': 'anchor now line follow scroll', 'Refresh all sources': 'reload update epg'},
  'Sports': {'Hide scores': 'spoiler', 'Delay scores to match my stream': 'spoiler lag behind live', 'Update live scores every': 'refresh interval rate', 'Preview games automatically': 'muted game page', 'Scores and schedules': 'espn games turn off offline public', 'Game alerts': 'notification goal score started finished', 'Preferred feed language': 'spanish english best feed ranking', 'Home area': 'local station city state', 'Upcoming reminders': 'notification cancel programme game', 'Followed teams': 'favorite unfollow add a team'},
  'For You': {'Where you live': 'location city state country local stations home area', 'Sports and teams': 'follow favorite', 'Show nearby cities': 'markets distance close', 'Removed from For You': 'put back restore', 'Start over': 'reset clear'},
  'Watch history': {'Clear history': 'channels movies episodes resume recently watched delete'},
  'Storage': {'Image and poster cache': 'memory posters logos clear disk', 'Guide data': 'disk space clear database listings epg', 'Score schedule': 'games cache clear', 'Log files': 'clear size total'},
  'Profiles': {'Add or remove a profile': 'people family user account', 'Kids mode': 'children parental control pin adult lock groups'},
  'Movie details': {'TMDB key': 'themoviedb api overview cast trailer rating backdrop'},
  'Highlights': {'YouTube key': 'google api video goals recap official highlights'},
  'Player photos': {'API-Football key': 'api sports lineup faces headshots pictures squad'},
  'Privacy': {'What leaves this PC': 'telemetry tracking data network provider tmdb', 'Reset Vesper': 'delete everything erase wipe start over factory', 'Passwords and keys': 'keystore secrets'},
  'Advanced': {'Back up': 'export save json preferences stars teams matches', 'Restore from a file': 'import load json', 'Daily backups': 'automatic seven restore go back', 'Export settings': 'move another pc json', 'Import settings': 'load', 'Detailed logging': 'debug verbose', 'Log files': 'open folder rotation', 'Default user agent': 'provider name sign in', 'Copy diagnostics': 'clipboard logs'},
  'Support': {'Report a problem': 'bug help logs diagnostics file'},
  'About': {'Version': 'legal build', 'What\'s new': 'changes release notes', 'Playback engine': 'mpv ffmpeg', 'Open-source licenses': 'license licence legal'},
};

/// Entries that only a TV shows.
const _tvOnly = {'Start Vesper with the TV', 'Use Vesper as the home screen'};

/// A section's name on screen. On a TV the shortcuts are a remote's.
String sectionLabel(String name) => isTv && name == 'Keyboard and input' ? 'Remote' : name;

/// Sections that match, with the entries that matched.
Map<String, List<String>> settingsHits(String query) {
  final words = query.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
  final out = <String, List<String>>{};
  _searchable.forEach((section, entries) {
    entries.forEach((label, keys) {
      final hay = '$section $label $keys'.toLowerCase();
      if (!isTv && _tvOnly.contains(label)) return;
      if (words.every(hay.contains)) (out[section] ??= []).add(label);
    });
  });
  return out;
}

class SettingsSection extends StatelessWidget {
  const SettingsSection(this.name, {super.key, required this.onOpenSource, this.onOpenSection});
  final String name;
  final ValueChanged<int> onOpenSource;

  /// Opens another section, for a row that links to one.
  final ValueChanged<String>? onOpenSection;

  Widget _body(BuildContext context) => switch (name) {
    'Overview' => OverviewSection(onOpenSection: onOpenSection ?? (_) {}, onOpenSource: onOpenSource),
    'Account' => const WatchAccount(onBack: null),
    'Sources' => SourcesSection(onOpenSource),
    'VPN for Live TV' => const LiveProxySection(),
    'Channels' => const ChannelsSection(),
    'Appearance' => const AppearanceSection(),
    'Interface' => const InterfaceSection(),
    'Keyboard and input' => const KeyboardSection(),
    'Playback' => const PlaybackSection(),
    'Recording' => const RecordingSection(),
    'Guide' => const GuideSection(),
    'Sports' => SportsSection(onOpenSection: onOpenSection),
    'For You' => const ForYouSection(),
    'Watch history' => const HistorySection(),
    'Storage' => const StorageSection(),
    'Profiles' => const ProfilesSection(),
    'Movie details' => const MovieDetailsSection(),
    'Highlights' => const HighlightsSection(),
    'Player photos' => const PhotosSection(),
    'Privacy' => PrivacySection(onOpenSection: onOpenSection),
    'Advanced' => const AdvancedSection(),
    'Support' => const SupportSection(),
    _ => AboutSection(onOpenSection: onOpenSection),
  };

  @override
  Widget build(BuildContext context) => ListView(
    key: ValueKey(name),
    padding: EdgeInsets.fromLTRB(tvListPad.left, 6, 8, 30),
    children: [
      Text(name == 'Overview' ? 'Settings' : sectionLabel(name), style: ts(23, w: FontWeight.w600)),
      if (settingsBlurbs[name] != null) ...[const SizedBox(height: 2), Text(settingsBlurbs[name]!, style: ts(14, c: Ink0.dim))],
      const SizedBox(height: 16),
      _body(context),
    ],
  );
}
