import 'package:flutter/material.dart';

import '../core/db.dart' show activeProfile;
import '../core/loose.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'channels_section.dart';
import 'profiles.dart' show ProfilesSection;
import 'settings_about.dart';
import 'settings_device.dart';
import 'settings_keyboard.dart';
import 'settings_look.dart';
import 'settings_looks.dart';
import 'settings_playback.dart';
import 'settings_watching.dart';
import 'settings_iptv.dart';
import 'settings_lights.dart';
import 'source_sections.dart';
import 'titles.dart' show MovieDetailsSection;
import 'watch/watch_account.dart' show WatchAccount;
import 'watch/watch_settings.dart' show WatchSettingsTab, watchSettingsPart;

const settingsSections = <(String, IconData)>[
  ('Account', Icons.account_circle_rounded),
  ('Sports look', Icons.palette_outlined),
  ('Sports', Icons.emoji_events_rounded),
  ('Your IPTV', Icons.live_tv_rounded),
  ('Movies look', Icons.palette_outlined),
  ('Addons', Icons.extension_rounded),
  ('Movies playback', Icons.play_arrow_rounded),
  ('Services', Icons.link_rounded),
  ('Downloads', Icons.download_rounded),
  ('Movie details', Icons.movie_filter_rounded),
  ('Live TV look', Icons.palette_outlined),
  ('Sources', Icons.dns_rounded),
  ('Channels', Icons.format_list_bulleted_rounded),
  ('Guide', Icons.view_timeline_rounded),
  ('Playback', Icons.play_circle_rounded),
  ('Recording', Icons.fiber_smart_record_rounded),
  ('Profiles', Icons.people_rounded),
  ('Appearance', Icons.palette_rounded),
  ('Interface', Icons.dashboard_customize_rounded),
  ('Lights', Icons.lightbulb_rounded),
  ('Keyboard and input', Icons.keyboard_rounded),
  ('Startup and updates', Icons.restart_alt_rounded),
  ('Watch history', Icons.history_rounded),
  ('Privacy', Icons.shield_rounded),
  ('Storage', Icons.storage_rounded),
  ('Advanced', Icons.tune_rounded),
  ('Support', Icons.support_rounded),
  ('About', Icons.info_rounded),
];

/// The rail in runs, as Lumen's phone keeps them: Sports, Movies, Live TV, and the
/// app itself (the owner's ask, 2026-12-02). Null has no heading.
const settingsGroups = <(String?, List<String>)>[
  // The same Lumen account as the phone's and the TV's: one sign-in brings
  // profiles, settings, addons and Live TV sources to another device.
  // Settings opens on the account; Search sits above (the owner, 2026-12-22: no Overview, each part's look first,
  // Highlights and Player photos inside Sports, no For You, no VPN)
  (null, ['Account']),
  ('Sports', ['Sports look', 'Sports']),
  ('Movies', ['Your IPTV', 'Movies look', 'Addons', 'Movies playback', 'Services', 'Downloads', 'Movie details']),
  ('Live TV', ['Live TV look', 'Sources', 'Channels', 'Guide', 'Playback', 'Recording']),
  ('App', ['Profiles', 'Appearance', 'Interface', 'Lights', 'Keyboard and input', 'Startup and updates', 'Watch history', 'Privacy', 'Storage', 'Advanced', 'Support', 'About']),
];

/// Movies' own settings pages, shown as they are (each scrolls by itself). A TV keeps them in Movies.
const watchSettingsParts = {
  'Addons': WatchSettingsTab.addons,
  'Movies playback': WatchSettingsTab.media,
  'Movies look': WatchSettingsTab.look,
  'Services': WatchSettingsTab.services,
  'Downloads': WatchSettingsTab.downloads,
  'Startup and updates': WatchSettingsTab.system,
};

/// Whether a section is shown on this device.
bool sectionHere(String name) => !isTv || !watchSettingsParts.containsKey(name);

/// One line on what each section is for.
const settingsBlurbs = {
  'Sports look': 'How Sports and every scoreboard look.',
  'Live TV look': 'How the guide and channel names look.',
  'Account': 'Sign in to your Lumen account, and your sources, profiles and settings follow you to every device.',
  'Sources': 'Where your channels, movies and series come from.',
  'Channels': 'Which channels show, and in what order.',
  'Guide': 'Where the schedule comes from, and how it lines up.',
  'Profiles': 'Separate stars and history for each person, and Kids mode.',
  'Your IPTV': 'Your IPTV\'s own movies, the add-ons for Movies, Lumen\'s catalog and languages.',
  'Movie details': 'Overviews, cast and backdrops, with your own key.',
  'Appearance': 'Theme, accent color and the side menu.',
  'Interface': 'How big things are, where Lumen opens and how times read.',
  'Keyboard and input': 'Shortcuts, and changing any key.',
  'Lights': 'Your lights go down when a film or an episode starts here, and come back at the end.',
  'Playback': 'The Live TV player: buffering, picture, sound and subtitles.',
  'Addons': 'Where Movies finds films, series and their streams.',
  'Movies playback': 'Starting, picking a stream, skipping intros and subtitles in Movies.',
  'Movies look': 'Movies\' accent, Home rows, posters and collections.',
  'Services': 'Ratings from MDBList, your TMDB key and Trakt.',
  'Downloads': 'Films and episodes kept on this PC.',
  'Startup and updates': 'How Lumen starts, what it keeps, and updates.',
  'Recording': 'Where recordings go, and their extra time.',
  'Sports': 'Scores, feeds, alerts, highlights and player photos.',
  'Watch history': 'What Lumen remembers about what you watch.',
  'Privacy': 'Exactly what leaves this device, and deleting your data.',
  'Storage': 'What Lumen keeps here, how much room it takes, and clearing it.',
  'Advanced': 'Backups, settings files, logs and the user agent.',
  'Support': 'Problem reports: read it first, then send it.',
  'About': 'Version, what is new and licenses.',
};

// What the search box can find. Each entry names something on that section's page.
const _searchable = <String, Map<String, String>>{
  'Sports look': {'Sports page': 'board classic look style', 'Cards': 'teams colours colors dark rows scoreboard', 'Games a row': 'one two columns', 'Order on the board': 'sort time latest competition teams'},
  'Live TV look': {'Guide layout': 'grid list', 'Guide rows': 'size compact standard large height', 'Guide style': 'channel numbers logos time left mark sports', 'Clean up channel names': 'prefix country vip tags raw provider', 'Group channel copies': 'variants uhd fhd hd sd duplicates one row'},
  'Your IPTV': {'IPTV movies and series': 'vod provider films', 'Use add-ons in Movies': 'addons off', 'Lumen\'s catalog in Movies': 'catalog spotlight rows', 'Languages': 'english spanish language'},
  'Addons': {'Add an addon': 'stremio addon install manifest link torrentio catalog remove order'},
  'Movies playback': {'Starting': 'autoplay next episode resume from start', 'Picking a stream': 'quality resolution 4k size biggest leave out', 'Skip intro': 'recap outro credits introdb', 'Subtitles': 'captions language', 'Continue watching': 'resume progress'},
  'Movies look': {'Accent': 'colour color', 'Continue watching style': 'posters wide cards', 'Collections': 'folders home rows', 'Home rows': 'catalogs order hide'},
  'Services': {'Integrations': 'mdblist tmdb ratings imdb rotten tomatoes', 'Tracking': 'trakt scrobble watched'},
  'Downloads': {'Download folder': 'offline save quality'},
  'Startup and updates': {'Startup': 'launch start windows', 'Cache': 'clear images', 'Updates': 'update version new'},
  'Account': {'Sign in': 'vesper account login log in username email password sync devices sign out'},
  'Sources': {'Use my lists': 'turn off playlists channels addons only free test', 'Add a source': 'account playlist m3u xtream server login phone qr code stalker portal mac antenna tuner hdhomerun file backup restore', 'Edit sign-in': 'server username password change link', 'Name and color': 'rename colour icon mark', 'Choose groups': 'hide show categories', 'Set up the guide': 'epg xmltv gz link file programmes refresh interval offset time', 'Rename, refresh and remove': 'interval stream limit expiry expires check connection sync next'},
  'Channels': {'Hidden channels': 'restore review show', 'Clean up channels': 'hide country language kind show everything again', 'Group order': 'sort arrange move'},
  'Appearance': {'Theme': 'dark black oled look nightfall harbor moss hearth plum', 'Accent color': 'theme colour look', 'Menu labels': 'sidebar side menu collapse icons only narrow', 'Side menu': 'menu items hide reorder order move reset', 'Movies and Series': 'movies series vod films shows library provider source menu home'},
  'Interface': {'Interface size': 'zoom scale bigger smaller larger ctrl wheel percent', 'Density': 'compact comfortable large rows spacing room', 'Open Lumen on': 'start launch startup first screen last', 'Clock': '12 24 hour time am pm format', 'Movies sort order': 'recently added title year rating', 'Series sort order': 'recently added title year rating', 'Home sections': 'customize reset rows layout', 'Start Lumen with the TV': 'tv box boot power on wake startup launch automatically', 'Use Lumen as the home screen': 'home button launcher default apps tv box'},
  'Lights': {'Find my Lutron box': 'lights luces lamp smart home dim caseta hub apagar', 'Connect Alexa': 'voice monkey routine rutina luces kasa any brand', 'Find my Philips Hue bridge': 'lights luces hue bridge', 'Find my Wi-Fi lights': 'lights luces led strip govee wiz lifx lan control'},
  'Keyboard and input': {'Shortcuts': 'keys hotkeys f1 help list', 'Change a key': 'remap rebind assign custom', 'Reset all keys': 'default restore'},
  'Playback': {'Auto-play next episode': 'autoplay series binge', 'Are you still watching?': 'asleep sleep stop ask episodes in a row', 'Next episode button': 'skip credits card', 'Open to last channel': 'instant start launch startup', 'Keep playing when I leave the player': 'pop out mini player picture in picture floating window', 'Buffer': 'cache seconds delay behind live interruptions', 'Live rewind buffer': 'memory timeshift rewind', 'Channel switching delay': 'zap zapping pause ms', 'Offer to switch freezing streams': 'stall buffering feed fallback', 'Check feeds before offering': 'spare stream background', 'Lower quality to stop buffering': 'resolution adaptive', 'Hide the controls after': 'timeout overlay never seconds', 'Show stream details': 'codec bitrate readout info', 'Resume': 'continue position', 'Smooth motion': 'judder 60 hz frames', 'Keep the last few minutes for clips': 'clip buffer disk', 'Deinterlace': 'combing interlaced picture', 'Picture shape': 'aspect ratio fit fill stretch 16:9 4:3', 'Zoom': 'crop picture', 'Preferred audio language': 'track sound dub', 'Previews start with sound': 'mute muted', 'Remember volume': 'level sound', 'Audio delay': 'sync lips lag', 'Volume boost': 'louder gain quiet', 'Dolby and DTS passthrough': 'surround receiver soundbar hdmi spdif optical', 'Preferred subtitle language': 'captions cc', 'Turn subtitles on automatically': 'captions cc', 'Subtitle font': 'captions letters typeface', 'Anime uses its own font': 'subtitle captions', 'Subtitle size': 'captions text font', 'Subtitle color': 'captions text white yellow green cyan pink orange', 'Subtitle outline color': 'captions edge border black navy', 'Subtitle outline thickness': 'captions edge border stroke', 'Subtitle background box': 'captions shade opacity dark', 'Subtitle position': 'captions height', 'Video decoding': 'hardware software safe mode gpu green black broken', 'Simple rendering': 'flicker glitches graphics', 'Decoding threads': 'software cpu', 'Reset playback settings': 'default restore'},
  'Recording': {'Recordings folder': 'clips capture save choose open location', 'Start early': 'padding before', 'End late': 'padding after extra time'},
  'Guide': {'Guide sources': 'epg xmltv listings link file add a guide programmes interval source', 'Guide time': 'epg early late shift offset hours minutes', 'Guide coverage': 'epg xmltv listings', 'Review matches': 'epg link fix suggestions accept lock', 'Keep the guide on now': 'anchor now line follow scroll', 'Refresh all sources': 'reload update epg'},
  'Sports': {'Hide scores': 'spoiler', 'Delay scores to match my stream': 'spoiler lag behind live', 'Update live scores every': 'refresh interval rate', 'Preview games automatically': 'muted game page', 'Addons open full screen': 'addon preview click again full', 'Open a game\'s addon at once': 'lists off straight play addons', 'Scores and schedules': 'espn games turn off offline public', 'Game alerts': 'notification goal score started finished', 'Preferred feed language': 'spanish english best feed ranking', 'Home area': 'local station city state', 'Upcoming reminders': 'notification cancel programme game', 'Followed teams': 'favorite unfollow add a team', 'Highlights': 'youtube key google api video goals recap official', 'Player photos': 'api-football key api sports lineup faces headshots pictures squad'},
  'Watch history': {'Clear history': 'channels movies episodes resume recently watched delete'},
  'Storage': {'Image and poster cache': 'memory posters logos clear disk', 'Guide data': 'disk space clear database listings epg', 'Score schedule': 'games cache clear', 'Log files': 'clear size total'},
  'Profiles': {'Add or remove a profile': 'people family user account', 'Kids mode': 'children parental control pin adult lock groups'},
  'Movie details': {'TMDB key': 'themoviedb api overview cast trailer rating backdrop'},
  'Privacy': {'What leaves this PC': 'telemetry tracking data network provider tmdb', 'Reset Lumen': 'delete everything erase wipe start over factory', 'Passwords and keys': 'keystore secrets'},
  'Advanced': {'Back up': 'export save json preferences stars teams matches', 'Restore from a file': 'import load json', 'Daily backups': 'automatic seven restore go back', 'Export settings': 'move another pc json', 'Import settings': 'load', 'Detailed logging': 'debug verbose', 'Log files': 'open folder rotation', 'Default user agent': 'provider name sign in', 'Copy diagnostics': 'clipboard logs'},
  'Support': {'Check Lumen': 'revisar comprobar que falla internet no funciona test diagnose failing down', 'Report a problem': 'bug help logs diagnostics file send report problems issue github'},
  'About': {'Version': 'legal build', 'New versions first': 'versiones nuevas primero prueba beta early test', 'What\'s new': 'changes release notes', 'Playback engine': 'mpv ffmpeg', 'Open-source licenses': 'license licence legal'},
};

/// Entries that only a TV shows.
const _tvOnly = {'Start Lumen with the TV', 'Use Lumen as the home screen'};

/// A section's name on screen. On a TV the shortcuts are a remote's.
String sectionLabel(String name) => isTv && name == 'Keyboard and input' ? 'Remote' : name;

final _near = [
  for (final s in _searchable.entries)
    for (final e in s.value.entries) LooseEntry((s.key, e.key), e.key, '${e.value} ${s.key}'),
];

/// Sections that match, with the entries that matched. Words that are written there exactly come first and alone;
/// with none, the nearest settings do, the nearest first: a slip of the keys, another word for it, Spanish (the
/// owner's ask, 2026-12-25).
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
  if (out.isEmpty) {
    for (final (section, label) in looseFind(_near, query)) {
      if (isTv || !_tvOnly.contains(label)) (out[section] ??= []).add(label);
    }
  }
  return out;
}

class SettingsSection extends StatelessWidget {
  const SettingsSection(this.name, {super.key, required this.onOpenSource, this.onOpenSection});
  final String name;
  final ValueChanged<int> onOpenSource;

  /// Opens another section, for a row that links to one.
  final ValueChanged<String>? onOpenSection;

  Widget _body(BuildContext context) => switch (name) {
    'Addons' || 'Movies playback' || 'Movies look' || 'Services' || 'Downloads' || 'Startup and updates' => watchSettingsPart(watchSettingsParts[name]!),
    'Sports look' => const SportsLookSection(),
    'Live TV look' => const LiveLookSection(),
    'Account' => const WatchAccount(onBack: null),
    'Sources' => SourcesSection(onOpenSource),
    'Channels' => const ChannelsSection(),
    'Appearance' => const AppearanceSection(),
    'Interface' => const InterfaceSection(),
    'Lights' => const LightsSection(),
    'Keyboard and input' => const KeyboardSection(),
    'Playback' => const PlaybackSection(),
    'Recording' => const RecordingSection(),
    'Guide' => const GuideSection(),
    'Sports' => SportsSection(onOpenSection: onOpenSection),
    'Watch history' => const HistorySection(),
    'Storage' => const StorageSection(),
    'Profiles' => const ProfilesSection(),
    'Movie details' => const MovieDetailsSection(),
    'Your IPTV' => const IptvMoviesSection(),
    'Privacy' => PrivacySection(onOpenSection: onOpenSection),
    'Advanced' => const AdvancedSection(),
    'Support' => const SupportSection(),
    _ => AboutSection(onOpenSection: onOpenSection),
  };

  @override
  Widget build(BuildContext context) => watchSettingsParts.containsKey(name)
      // Movies' pages carry their own title and scroll by themselves.
      ? KeyedSubtree(key: ValueKey('$name ${activeProfile(context.store.db)}'), child: _body(context))
      : ListView(
    key: ValueKey(name),
    padding: EdgeInsets.fromLTRB(tvListPad.left, 6, 8, 30),
    children: [
      Text(sectionLabel(name), style: ts(23, w: FontWeight.w600)),
      if (settingsBlurbs[name] != null) ...[const SizedBox(height: 2), Text(settingsBlurbs[name]!, style: ts(14, c: Ink0.dim))],
      const SizedBox(height: 16),
      _body(context),
    ],
  );
}
