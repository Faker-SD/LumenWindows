import 'package:flutter/material.dart';

import '../../core/addons/streams.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../ui/watch_look.dart';

/// "4K", "1080p", or null when the stream doesn't say.
String? qualityText(int? q) => q == null ? null : (q >= 2160 ? '4K' : '${q}p');

/// "14.2 GB", "850 MB".
String sizeText(int bytes) {
  const mb = 1024 * 1024;
  const gb = 1024 * mb;
  return bytes >= gb ? '${(bytes / gb).toStringAsFixed(1)} GB' : '${(bytes / mb).round()} MB';
}

/// One way to watch, as the addon describes it. Never its link.
class WatchStreamRow extends StatelessWidget {
  const WatchStreamRow(this.s, {super.key, required this.onTap, this.last = false, this.focusNode, this.onMenu});
  final WatchStream s;

  /// Null for a stream Vesper cannot play, such as a torrent.
  final VoidCallback? onTap;

  /// The stream chosen last time.
  final bool last;
  final FocusNode? focusNode;

  /// A right-click, or the remote's menu key: Play, Download.
  final void Function(BuildContext at)? onMenu;

  @override
  Widget build(BuildContext context) {
    final title = s.lines.firstOrNull ?? s.filename ?? s.label;
    final rest = s.lines.skip(1).take(3).toList();
    final q = qualityText(s.quality);
    final tags = [
      if (s.instant) const _Tag('Instant', fast: true),
      if (s.sizeBytes != null) _Tag(sizeText(s.sizeBytes!)),
      if (s.needsTorrent) const _Tag('Needs a debrid service'),
    ];
    final menu = onMenu;
    final row = Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: WFocus(
        focusNode: focusNode,
        onTap: onTap,
        radius: 12,
        grow: 1.01,
        builder: (_, lit) => AnimatedContainer(
          duration: motion(context, W0.focus),
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            // the one played last, lit in orange as the owner asked (2026-12-06)
            color: lit ? const Color(0x1FFFFFFF) : (last ? const Color(0x1FFF6A3D) : const Color(0x0DFFFFFF)),
            borderRadius: BorderRadius.circular(12),
            border: last ? Border.all(color: const Color(0xFFFF6A3D), width: 1.5) : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 70,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (q != null) Text(q, style: wt(15, w: FontWeight.w800, height: 1.2)),
                    if (s.hdr) Padding(padding: const EdgeInsets.only(top: 2), child: Text('HDR', style: wt(11, w: FontWeight.w600, c: W0.text2))),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(14.5, w: FontWeight.w600))),
                        if (last)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: const Color(0xFFFF6A3D), borderRadius: BorderRadius.circular(6)),
                            child: Text('LAST PLAYED', style: wt(10.5, w: FontWeight.w800, c: Colors.white, spacing: 0.4)),
                          ),
                      ],
                    ),
                    for (final l in rest) Padding(padding: const EdgeInsets.only(top: 3), child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: wt(12.5, c: W0.text2))),
                    if (tags.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Wrap(spacing: 6, runSpacing: 6, children: tags)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 130,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(s.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: wt(12, c: W0.text3)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (menu == null) return row;
    return Builder(
      builder: (at) => TvMenu(
        onMenu: () => menu(at),
        child: GestureDetector(onSecondaryTap: () => menu(at), child: row),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.fast = false});
  final String text;
  final bool fast;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: fast ? const Color(0xFF13321F) : const Color(0xFF0A0C0C),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: fast ? const Color(0xFF1E5A34) : const Color(0xFF2A2A2A)),
    ),
    child: Text(text, style: wt(11, w: FontWeight.w700, c: fast ? const Color(0xFF9BE3B4) : const Color(0xFFDDDDDD))),
  );
}

/// A chip over the list: Refresh, All, an addon, Resume. One still asking
/// shimmers; one that failed goes quiet and says why when pointed at.
class WatchChip extends StatelessWidget {
  const WatchChip(this.label, {super.key, this.onTap, this.on = false, this.icon, this.loading = false, this.problem, this.focusNode});
  final String label;
  final VoidCallback? onTap;
  final bool on;
  final IconData? icon;
  final bool loading;
  final String? problem;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final quiet = problem != null;
    Widget chip(bool lit, double glow) => AnimatedContainer(
      duration: motion(context, W0.focus),
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: on ? W0.accent : Color.lerp(lit ? const Color(0x33FFFFFF) : const Color(0x14FFFFFF), const Color(0x29FFFFFF), glow),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null || quiet) ...[Icon(quiet ? Icons.error_outline_rounded : icon, size: 16, color: on ? W0.onAccent : (quiet ? W0.text3 : W0.text)), const SizedBox(width: 6)],
          Text(label, style: wt(14, w: FontWeight.w600, c: on ? W0.onAccent : (quiet || loading ? W0.text3 : const Color(0xFFCCCCCC)))),
        ],
      ),
    );
    return WFocus(
      onTap: onTap,
      focusNode: focusNode,
      radius: 16,
      grow: 1.03,
      tooltip: problem,
      builder: (_, lit) => loading ? _Shimmer(key: ValueKey('watch chip loading $label'), builder: (g) => chip(lit, g)) : chip(lit, 0),
    );
  }
}

/// A soft pulse for something still on its way.
class _Shimmer extends StatefulWidget {
  const _Shimmer({super.key, required this.builder});
  final Widget Function(double glow) builder;
  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (_, _) => widget.builder(MediaQuery.disableAnimationsOf(context) ? 0.5 : _c.value));
}

/// A row's room while its addon is still asked.
class WatchRowGap extends StatelessWidget {
  const WatchRowGap({super.key});
  @override
  Widget build(BuildContext context) => Container(
    height: 68,
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(color: const Color(0x0AFFFFFF), borderRadius: BorderRadius.circular(12)),
  );
}

/// "Still loading from Comet and Zilean", softly pulsing, under the streams
/// already in, for the addons still asked.
class WatchStillAsking extends StatelessWidget {
  const WatchStillAsking(this.names, {super.key});
  final List<String> names;

  static String words(List<String> names) {
    final n = names.length;
    final who = n == 1 ? names.first : '${names.take(n - 1).join(', ')} and ${names.last}';
    return 'Still loading from $who';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 16),
    child: _Shimmer(
      builder: (g) => Row(
        children: [
          Icon(Icons.hourglass_top_rounded, size: 16, color: Color.lerp(W0.text3, W0.text2, g)),
          const SizedBox(width: 8),
          Expanded(child: Text(words(names), maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(14, c: Color.lerp(W0.text3, W0.text2, g)!))),
        ],
      ),
    ),
  );
}

/// "Playing 4K from Test Streams" with a 3, 2, 1, and Cancel.
class WatchCountdown extends StatelessWidget {
  const WatchCountdown({super.key, required this.count, required this.what, required this.onCancel, this.cancelNode});
  final int count;
  final String what;
  final VoidCallback onCancel;
  final FocusNode? cancelNode;
  @override
  Widget build(BuildContext context) => Glass0(
    radius: 20,
    tint: const Color(0xE61C1C1E),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x1FFFFFFF)),
            child: Text('$count', style: wt(22, w: FontWeight.w800)),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(what, maxLines: 2, overflow: TextOverflow.ellipsis, style: wt(16, w: FontWeight.w700))),
          const SizedBox(width: 12),
          WPill('Cancel', focusNode: cancelNode, autofocus: isTv, onTap: onCancel),
        ],
      ),
    ),
  );
}
