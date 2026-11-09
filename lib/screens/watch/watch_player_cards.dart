import 'package:flutter/material.dart';

import '../../core/device.dart';
import '../../core/sources/failure.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';

// What sits over the picture besides the controls: the Up next
// card, and the card for a stream that would not open.

/// The next episode, bottom right: its picture, name, where its stream comes
/// from, Play and Cancel.
class UpNextCard extends StatelessWidget {
  const UpNextCard({super.key, required this.name, required this.line, this.picture, required this.onPlay, required this.onCancel});
  final String name;
  final String line;
  final String? picture;
  final VoidCallback onPlay;
  final VoidCallback onCancel;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0.8, end: 1),
    duration: motion(context, W0.enter),
    curve: W0.curve,
    builder: (_, v, c) => Opacity(
      opacity: ((v - 0.8) / 0.2).clamp(0.0, 1.0),
      child: Transform.scale(scale: v, child: c),
    ),
    child: Container(
      width: 430,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xE6191919),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x29FFFFFF)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(width: 124, height: 70, child: picture == null ? WArtGap(name) : NetImage(picture!, failed: WArtGap(name), cacheWidth: 248)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'UP NEXT',
                  style: wt(11, w: FontWeight.w700, c: W0.text3, spacing: 0.6),
                ),
                const SizedBox(height: 3),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(15, w: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: wt(12.5, c: W0.text2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 86,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Small('Play', onTap: onPlay, bright: true, autofocus: isTv),
                const SizedBox(height: 6),
                _Small('Cancel', onTap: onCancel),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Small extends StatelessWidget {
  const _Small(this.label, {required this.onTap, this.bright = false, this.autofocus = false});
  final String label;
  final VoidCallback onTap;
  final bool bright;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => WFocus(
    onTap: onTap,
    autofocus: autofocus,
    radius: 999,
    grow: 1.03,
    builder: (_, lit) => AnimatedContainer(
      duration: motion(context, W0.focus),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(color: bright || lit ? W0.accent : const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: wt(13, w: FontWeight.w700, c: bright || lit ? W0.onAccent : W0.text),
      ),
    ),
  );
}

/// Bottom left over an intro, recap or credits. The bar along its edge runs
/// down over the 10 seconds it shows. Enter or OK skips.
class SkipCard extends StatelessWidget {
  const SkipCard({super.key, required this.label, required this.left, required this.onSkip});
  final String label;

  /// How much of its time is left, from 1 to 0.
  final double left;
  final VoidCallback onSkip;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0.8, end: 1),
    duration: motion(context, W0.enter),
    curve: W0.curve,
    builder: (_, v, c) => Opacity(
      opacity: ((v - 0.8) / 0.2).clamp(0.0, 1.0),
      child: Transform.scale(scale: v, alignment: Alignment.bottomLeft, child: c),
    ),
    child: WFocus(
      onTap: onSkip,
      radius: isTv ? 14 : 10,
      grow: 1.03,
      builder: (_, lit) => ClipRRect(
        borderRadius: BorderRadius.circular(isTv ? 14 : 10),
        child: Container(
          width: isTv ? 230 : 160,
          decoration: BoxDecoration(
            color: lit ? W0.accent : const Color(0xE6191919),
            border: Border.all(color: const Color(0x29FFFFFF)),
            borderRadius: BorderRadius.circular(isTv ? 14 : 10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: isTv ? const EdgeInsets.fromLTRB(18, 14, 18, 12) : const EdgeInsets.fromLTRB(13, 9, 13, 8),
                child: Row(
                  children: [
                    Icon(Icons.skip_next_rounded, size: isTv ? 22 : 17, color: lit ? W0.onAccent : W0.text),
                    SizedBox(width: isTv ? 10 : 7),
                    Expanded(
                      child: Text(
                        label,
                        style: wt(isTv ? 16 : 13.5, w: FontWeight.w700, c: lit ? W0.onAccent : W0.text),
                      ),
                    ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: left.clamp(0.0, 1.0),
                  child: Container(height: isTv ? 3 : 2, color: lit ? W0.onAccent : W0.text),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Asked before the next episode after three in a row with nobody pressing anything.
class StillWatchingCard extends StatelessWidget {
  const StillWatchingCard({super.key, required this.onContinue, required this.onStop});
  final VoidCallback onContinue;
  final VoidCallback onStop;
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 520,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: const Color(0xF0191919),
        borderRadius: BorderRadius.circular(W0.panelR),
        border: Border.all(color: const Color(0x29FFFFFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Still watching?', style: wt(22, w: FontWeight.w700)),
          const SizedBox(height: 10),
          Text('Three episodes have played with no key pressed. The next one starts when you choose Continue.', style: wt(15, c: W0.text2, height: 1.4)),
          const SizedBox(height: 22),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              WPlayPill('Continue', onTap: onContinue, autofocus: isTv),
              WPill('Stop', onTap: onStop),
            ],
          ),
        ],
      ),
    ),
  );
}

/// After 5 seconds paused with the controls away: what is on screen, in large
/// type over a dark fade. Any key or mouse move puts it away.
class PauseScreen extends StatelessWidget {
  const PauseScreen({super.key, required this.name, this.logo, this.year, this.line, this.about, required this.clock, this.below});
  final String name;
  final String? logo;
  final String? year;

  /// "S1 · E3 · Cargo", for an episode.
  final String? line;
  final String? about;
  final String clock;

  /// Under the about text: who is in it (`watch_cast.dart`).
  final Widget? below;
  @override
  Widget build(BuildContext context) {
    final title = Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: wt(isTv ? 46 : 44, w: FontWeight.w800, height: 1.1),
    );
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion(context, W0.hero),
        curve: W0.curve,
        builder: (_, v, c) => Opacity(opacity: v, child: c),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xE6000000), Color(0x8C000000), Color(0x33000000)], stops: [0, 0.55, 1]),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(isTv ? 72 : 96, 48, isTv ? 72 : 56, 0),
            child: Stack(
              children: [
                Positioned(
                  right: 0,
                  top: 0,
                  child: Text(clock, style: wt(40, w: FontWeight.w700)),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "You're watching",
                          style: wt(18, w: FontWeight.w500, c: W0.text2),
                        ),
                        const SizedBox(height: 14),
                        if (logo == null)
                          title
                        else
                          SizedBox(
                            width: 440,
                            height: 140,
                            child: NetImage(logo!, fit: BoxFit.contain, cacheWidth: 880, failed: title),
                          ),
                        if (year != null || line != null) ...[
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 18,
                            children: [
                              for (final t in [?year, ?line])
                                Text(
                                  t,
                                  style: wt(17, w: FontWeight.w600, c: const Color(0xFFE6E6E6)),
                                ),
                            ],
                          ),
                        ],
                        if (about != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            about!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: wt(16, c: W0.text2, height: 1.45),
                          ),
                        ],
                        if (below != null) ...[
                          const SizedBox(height: 28),
                          below!,
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A stream that would not open, in plain words, and a way on.
class WatchFailCard extends StatelessWidget {
  const WatchFailCard({super.key, required this.onOther, required this.onBack});
  final VoidCallback onOther;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 520,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: const Color(0xF0191919),
        borderRadius: BorderRadius.circular(W0.panelR),
        border: Border.all(color: const Color(0x29FFFFFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(watchStreamFailedTitle, style: wt(22, w: FontWeight.w700)),
          const SizedBox(height: 10),
          Text(watchStreamFailedText, style: wt(15, c: W0.text2, height: 1.4)),
          const SizedBox(height: 22),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              WPlayPill('Try another stream', icon: Icons.video_library_outlined, onTap: onOther, autofocus: isTv),
              WPill('Back', onTap: onBack),
            ],
          ),
        ],
      ),
    ),
  );
}
