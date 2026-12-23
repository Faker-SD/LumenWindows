import 'package:flutter/material.dart';

import '../core/device.dart';

/// The places in the side menu, as they start. Settings can hide and reorder
/// them within their group: see `arrangeNav` in look_data.dart.
const appNav = [
  ('Watch', [
    ('/home', 'Home', Icons.home_outlined, Icons.home_rounded),
    ('/live', 'Live', Icons.live_tv_outlined, Icons.live_tv_rounded),
    ('/guide', 'Guide', Icons.calendar_view_day_outlined, Icons.calendar_view_day_rounded),
    ('/sports', 'Sports', Icons.sports_soccer_outlined, Icons.sports_soccer_rounded),
    ('/multiview', 'Multi', Icons.grid_view_outlined, Icons.grid_view_rounded),
  ]),
  ('Library', [
    ('/movies', 'Movies', Icons.movie_outlined, Icons.movie_rounded),
    ('/series', 'Series', Icons.video_library_outlined, Icons.video_library_rounded),
    ('/saved', 'Saved', Icons.bookmark_outline_rounded, Icons.bookmark_rounded),
    ('/recordings', 'Recordings', Icons.fiber_smart_record_outlined, Icons.fiber_smart_record_rounded),
  ]),
];

/// Lumen on a PC (the owner's ask, 2026-12-02): Movies is a tab under Watch, as on
/// the phone and the TV, rather than an app of its own above the menu. The
/// provider's own films and series keep their place under Library.
// In the owner's order (2026-12-21): Home, Sports, Movies, Live TV, Guide; then Library and Downloads.
const pcNav = [
  ('Watch', [
    ('/home', 'Home', Icons.home_outlined, Icons.home_rounded),
    ('/sports', 'Sports', Icons.sports_soccer_outlined, Icons.sports_soccer_rounded),
    ('/watch', 'Movies', Icons.local_movies_outlined, Icons.local_movies_rounded),
    // the IPTV's own, beside Movies when on (the owner, 2026-12-23: they weren't to be found under Library)
    ('/movies', 'IPTV movies', Icons.movie_outlined, Icons.movie_rounded),
    ('/series', 'IPTV series', Icons.video_library_outlined, Icons.video_library_rounded),
    ('/live', 'Live TV', Icons.live_tv_outlined, Icons.live_tv_rounded),
    ('/guide', 'Guide', Icons.calendar_view_day_outlined, Icons.calendar_view_day_rounded),
    ('/multiview', 'Multi', Icons.grid_view_outlined, Icons.grid_view_rounded),
  ]),
  ('Library', [
    ('/saved', 'Saved', Icons.bookmark_outline_rounded, Icons.bookmark_rounded),
    ('/watch/downloads', 'Downloads', Icons.download_outlined, Icons.download_rounded),
    ('/recordings', 'Recordings', Icons.fiber_smart_record_outlined, Icons.fiber_smart_record_rounded),
  ]),
];

/// The side menu's places on this device.
List<(String, List<(String, String, IconData, IconData)>)> get menuNav => isTv ? appNav : pcNav;
