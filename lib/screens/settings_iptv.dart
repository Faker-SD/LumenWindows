import 'package:flutter/material.dart';

import '../core/data/look_data.dart';
import '../core/data/title_data.dart';
import '../ui/look.dart';
import 'source_page.dart' show SettingLine;
import 'vod_languages.dart';

/// Settings → Movies → Your IPTV, first in Movies as on the TV (the owner, 2026-12-23): the IPTV's own movies on
/// or off, the add-ons for Movies on or off, Lumen's catalog, and the languages kept.
class IptvMoviesSection extends StatelessWidget {
  const IptvMoviesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final off = s.moviesAddonsOff;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SettingLine(
        'IPTV movies and series',
        note: 'Your IPTV\'s own movies and series, in the menu beside Movies.',
        trailing: Switch(key: const Key('iptv-vod'), value: s.showProviderVod, onChanged: s.setProviderVod),
      ),
      SettingLine(
        'Use add-ons in Movies',
        note: 'Off: Movies plays everything from your IPTV, as for someone with no add-ons. Your add-ons stay saved, and Sports still uses them.',
        trailing: Switch(key: const Key('iptv-addons'), value: !off, onChanged: (v) => s.setPref(moviesAddonsOffPref, v ? '0' : '1')),
      ),
      if (off)
        SettingLine(
          'Lumen\'s catalog in Movies',
          note: 'On: Lumen\'s rows and spotlight, played from your IPTV. Off: your IPTV\'s own movies, as your provider has them.',
          trailing: Switch(key: const Key('iptv-lumen'), value: s.moviesLumenRows, onChanged: (v) => s.setPref(moviesLumenRowsPref, v ? '1' : '0')),
        ),
      SettingLine(
        'Languages of your IPTV\'s movies',
        note: 'Which come first when a movie is there in several languages, and which show at all.',
        trailing: TextButton(onPressed: () => showVodLanguages(context), child: Text(vodLangsLabel(s.vodLangs))),
      ),
    ]);
  }
}
