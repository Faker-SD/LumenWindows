import 'package:flutter/material.dart';

import '../core/data/channel_data.dart' show listsOffPref;
import '../core/data/sports_data.dart' show SportsData;
import '../core/data/settings_data.dart';
import '../core/data/source_data.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'add_source.dart';
import 'guide.dart' show GuideShiftKeys, guideAnchorPref;
import 'pair_screen.dart' show showPairScreen;
import 'source_guide.dart';
import 'source_page.dart';

String _sourceLine(Row0 r) {
  final synced = r['synced_at'] as int?;
  if (synced == null) return 'Not synced yet';
  final next = nextRefreshAt(r);
  return '${manyText(r['channels'] as int)} channels, updated ${agoText(synced)}${next == null ? '' : ', next refresh ${untilText(next)}'}';
}

class SourcesSection extends StatelessWidget {
  const SourcesSection(this.onOpen, {super.key});
  final ValueChanged<int> onOpen;
  @override
  Widget build(BuildContext context) {
    final rows = context.store.sourceList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rows.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('No sources yet. Lumen has no channels of its own.', style: ts(15, c: Ink0.dim))),
        // off: Lumen as for someone with addons only (the owner, 2026-12-21)
        if (rows.isNotEmpty)
          SettingLine(
            'Use my lists',
            note: 'Off: Live TV is empty and a game shows its addons where its channels were, as for someone with addons only. Your lists stay saved.',
            trailing: Switch(value: !context.store.listsOff, onChanged: (v) => context.storeOnce.setPref(listsOffPref, v ? '0' : '1')),
          ),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card0(
              onTap: () => onOpen(r['id'] as int),
              pad: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  if (r['color'] != null) ...[SourceDot(r['color'] as String?, size: 12), const SizedBox(width: 10)],
                  if (sourceIcons[r['icon']] != null) ...[Icon(sourceIcons[r['icon']], size: 20, color: Ink0.dim), const SizedBox(width: 10)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${r['name']}', overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          r['last_error'] != null ? plainErrorText(r['last_error'] as String) : _sourceLine(r),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(13.5, c: r['last_error'] != null ? Ink0.live : Ink0.dim),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Ink0.dim),
                ],
              ),
            ),
          ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            Action0('Add a source', icon: Icons.add_rounded, onTap: () => showAddSource(context)),
            Action0('Add with your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPairScreen(context, onAdded: (_) {})),
            Action0('Add an antenna tuner', icon: Icons.settings_input_antenna_rounded, onTap: () => showAddSource(context, way: AddWay.tuner)),
            if (rows.isNotEmpty) Action0('Review matches', onTap: () => goOrPush(context, '/matches')),
          ],
        ),
      ],
    );
  }
}

class GuideSection extends StatelessWidget {
  const GuideSection({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final g = s.guideStats();
    final busy = s.stage != null;
    final sources = s.sourceList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sources.isNotEmpty) ...[
          Text('Guide sources', style: ts(16, w: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('Where each source gets its schedule, such as an XMLTV link.', style: ts(14.5, c: Ink0.dim)),
          const SizedBox(height: 10),
          Group0(
            children: [
              for (final r in sources)
                SettingLine(
                  '${r['name']}',
                  note: _guideLine(s, r),
                  trailing: Action0('Set up the guide', onTap: () => showGuideSetup(context, r['id'] as int)),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        Group0(
      children: [
        const SettingLine('Guide time', note: 'If your guide runs early or late, this moves every programme time to match. Your guide data stays as it is, so you can change this at any time.', trailing: GuideShiftKeys()),
        SettingLine(
          'Guide coverage',
          note: g['channels'] == 0 ? 'No channels yet.' : '${g['linked']} of ${g['channels']} channels have a guide. ${g['manual']} set by hand.',
          trailing: Action0('Review matches', onTap: () => goOrPush(context, '/matches')),
        ),
        SettingLine('Keep the guide on now', note: 'Holds the now line a third of the way in while the schedule moves under it. Scrolling away lets go, and the Now key takes hold again.', trailing: Switch(value: s.pref(guideAnchorPref) == '1', onChanged: (v) => s.setPref(guideAnchorPref, v ? '1' : '0'))),
        SettingLine(
          'Refresh all sources',
          note: 'Reloads channels and the guide now. Each source also refreshes on its own schedule.',
          trailing: Action0(busy ? 'Refreshing' : 'Refresh', onTap: busy ? null : () async {
            for (final r in s.sourceList()) {
              await s.refresh(r['id'] as int);
            }
          }),
        ),
      ],
        ),
      ],
    );
  }

  String _guideLine(Store s, Row0 r) {
    final links = s.guideLinks(r['id'] as int).length;
    final at = r['guide_at'] as int?;
    final own = r['type'] == 'portal' || r['type'] == 'tuner' || r['guide_own'] == 0 ? 'No guide of its own' : 'Its own guide';
    return '$own${links == 0 ? '' : ', $links added'}${at == null ? '' : '. Updated ${agoText(at)}'}.';
  }
}
