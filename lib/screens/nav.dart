import 'package:flutter/material.dart';

/// The places in the side menu, as they start. Settings can hide and reorder
/// them within their group: see `arrangeNav` in look_data.dart.
const appNav = [
  ('Watch', [
    ('/home', 'Home', Icons.home_outlined, Icons.home_rounded),
    ('/live', 'Live', Icons.live_tv_outlined, Icons.live_tv_rounded),
    ('/guide', 'Guide', Icons.calendar_view_day_outlined, Icons.calendar_view_day_rounded),
    ('/sports', 'Sports', Icons.emoji_events_outlined, Icons.emoji_events_rounded),
    ('/multiview', 'Multi', Icons.grid_view_outlined, Icons.grid_view_rounded),
  ]),
  ('Library', [
    ('/movies', 'Movies', Icons.movie_outlined, Icons.movie_rounded),
    ('/series', 'Series', Icons.video_library_outlined, Icons.video_library_rounded),
    ('/saved', 'Saved', Icons.bookmark_outline_rounded, Icons.bookmark_rounded),
    ('/recordings', 'Recordings', Icons.fiber_smart_record_outlined, Icons.fiber_smart_record_rounded),
  ]),
];
