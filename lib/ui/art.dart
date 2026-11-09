import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/device.dart';
import 'look.dart';
import 'net_image.dart';

export 'net_image.dart' show artFailed, artUrl, webArt;
export 'shelf.dart';
export 'strip.dart';

/// Decode widths. One width per kind of art means a poster shown in two places
/// is downloaded and decoded once, which keeps big accounts fast.
int get posterCache => budget.posterWidth;
int get logoCache => budget.logoWidth;
int get crestCache => budget.crestWidth;

final _espnArt = RegExp(r'^https://a\.espncdn\.com(/i/[^?]+)$');

/// The same logo at the size it is shown. The score feed links 500 pixel files of
/// up to 80 KB, and the sized one is about 6 KB, which adds up on a cheap box.
String? sizedLogo(String? raw, int px) {
  final m = _espnArt.firstMatch(raw?.trim() ?? '');
  return m == null ? raw : 'https://a.espncdn.com/combiner/i?img=${m[1]}&h=$px&w=$px';
}

int seedOf(String s) => s.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x7fffffff);

/// A muted color for a title, drawn from the whole wheel so a shelf of missing
/// posters still looks varied.
Color tintOf(Color accent, String seed, {double lightness = 0.2}) => HSLColor.fromAHSL(1, (seedOf(seed) % 360).toDouble(), 0.22, lightness).toColor();

String initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  return words.take(2).map((w) => w[0].toUpperCase()).join();
}

/// A network image that shows [fallback] while loading, and for good if it fails.
class Art extends StatelessWidget {
  const Art(this.url, {super.key, required this.cache, required this.fallback, this.fit = BoxFit.cover, this.failed});
  final String? url;
  final int cache;
  final Widget fallback;
  final BoxFit fit;

  /// What to show if it fails, when that differs from what shows while loading.
  final Widget? failed;
  @override
  Widget build(BuildContext context) {
    // A resting address still gets its NetImage, which tries it again once the rest is over.
    final u = webArt(url);
    if (u == null) return failed ?? fallback;
    return NetImage(
      u,
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: cache,
      failed: failed ?? fallback,
      frameBuilder: (_, child, frame, sync) => sync
          ? child
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              layoutBuilder: (c, prev) => Stack(fit: StackFit.expand, children: [...prev, ?c]),
              child: KeyedSubtree(key: ValueKey((u, frame != null)), child: frame != null ? child : fallback),
            ),
    );
  }
}

/// Designed cover for a title with no usable poster.
class TitleArt extends StatelessWidget {
  const TitleArt(this.title, {super.key, this.icon = Icons.movie_rounded});
  final String title;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = tintOf(context.accent, title);
    final glow = tintOf(context.accent, title, lightness: 0.3);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [glow, c])),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(icon, size: 18, color: Ink0.text.withValues(alpha: 0.55)),
                const SizedBox(height: 8),
                Text(title, maxLines: 4, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A channel logo centered on a tinted plate. Falls back to initials.
class LogoPlate extends StatelessWidget {
  const LogoPlate(this.url, this.name, {super.key, this.logo = 72});
  final String? url;
  final String name;
  final double logo;
  @override
  Widget build(BuildContext context) {
    final c = tintOf(context.accent, name, lightness: 0.2);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c, Ink0.raised])),
      child: Center(
        child: SizedBox.square(
          dimension: logo,
          child: Art(
            url,
            cache: logoCache,
            fit: BoxFit.contain,
            fallback: Center(child: Text(initials(name), style: ts(logo * 0.42, w: FontWeight.w600, c: Ink0.text.withValues(alpha: 0.82)))),
          ),
        ),
      ),
    );
  }
}

/// Fills a box from one image, heavily softened, for use behind other art.
class Wash extends StatelessWidget {
  const Wash(this.url, {super.key, required this.cache, this.sigma = 18, this.opacity = 0.6});
  final String? url;
  final int cache;
  final double sigma;
  final double opacity;
  @override
  Widget build(BuildContext context) {
    final u = artUrl(url);
    // A big blur costs a TV box too much, and whatever sits behind this is fine alone.
    if (u == null || isTv) return const SizedBox.expand();
    // Its own layer, so scrolling past it never pays for the blur again.
    return RepaintBoundary(
      child: Opacity(
        opacity: opacity,
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: Transform.scale(scale: 1.25, child: Art(u, cache: cache, fallback: const SizedBox.expand())),
        ),
      ),
    );
  }
}

/// A portrait poster shown whole inside a wide tile, over a wash of itself.
class PosterPlate extends StatelessWidget {
  const PosterPlate(this.url, this.title, {super.key});
  final String? url;
  final String title;
  @override
  Widget build(BuildContext context) {
    if (artUrl(url) == null) return TitleArt(title);
    return ColoredBox(
      color: tintOf(context.accent, title, lightness: 0.16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Wash(url, cache: posterCache, sigma: 14),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Art(url, cache: posterCache, fallback: TitleArt(title))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A team logo on a soft light disc, so dark logos still read on black.
class TeamCrest extends StatelessWidget {
  const TeamCrest(this.url, this.name, {super.key, this.short, this.size = 32});
  final String? url;
  final String name;
  final String? short;
  final double size;
  @override
  Widget build(BuildContext context) {
    final letters = Center(
      child: FittedBox(child: Text(short == null || short!.isEmpty ? initials(name) : short!, style: ts(size * 0.3, w: FontWeight.w600, c: Ink0.dim))),
    );
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(shape: BoxShape.circle, color: Ink0.text.withValues(alpha: 0.1)),
      child: Art(
        sizedLogo(url, crestCache),
        cache: crestCache,
        fit: BoxFit.contain,
        fallback: letters,
        // The sized copy failing is no reason to give up on the logo itself.
        failed: Art(url, cache: crestCache, fit: BoxFit.contain, fallback: letters),
      ),
    );
  }
}

/// Two team logos blurred side by side, used as a game's background. Nothing
/// clips the halves, so their blurred edges melt into each other mid-way.
class CrestWash extends StatelessWidget {
  const CrestWash(this.left, this.right, {super.key});
  final String? left;
  final String? right;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final u in [left, right])
        Expanded(child: Wash(u, cache: crestCache, sigma: 34, opacity: 0.42)),
    ],
  );
}

class LiveDot extends StatelessWidget {
  const LiveDot({super.key, this.size = 8});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(color: Ink0.live, shape: BoxShape.circle),
  );
}

/// Focusable artwork. It rises a little under the pointer or a remote, with a
/// soft shadow and no outline, and gives slightly when pressed.
class Lift extends StatefulWidget {
  const Lift({super.key, required this.child, this.onTap, this.radius = 12, this.scale = 1.03});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final double scale;
  @override
  State<Lift> createState() => _LiftState();
}

class _LiftState extends State<Lift> {
  bool _hover = false;
  bool _focus = false;
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final hot = (_hover || _focus) && widget.onTap != null;
    final far = isTv && _focus;
    final shape = BorderRadius.circular(widget.radius);
    final live = widget.onTap != null;
    return FocusableActionDetector(
      enabled: widget.onTap != null,
      mouseCursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
      // Read from the pointer itself. A tap inside a list reports its press late.
      child: Listener(
        onPointerDown: live ? (_) => setState(() => _down = true) : null,
        onPointerUp: live ? (_) => setState(() => _down = false) : null,
        onPointerCancel: live ? (_) => setState(() => _down = false) : null,
        child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.98 : (far ? widget.scale + 0.04 : (hot ? widget.scale : 1)),
          duration: snap,
          curve: ease,
          child: AnimatedContainer(
            duration: quick,
            curve: ease,
            decoration: BoxDecoration(
              borderRadius: shape,
              boxShadow: [if (hot) BoxShadow(color: Ink0.text.withValues(alpha: far ? 0.24 : 0.08), blurRadius: 28, offset: const Offset(0, 10))],
            ),
            foregroundDecoration: BoxDecoration(borderRadius: shape, border: Border.all(color: _focus ? Ink0.text : Colors.transparent, width: far ? 3 : 2)),
            child: Clip0(radius: widget.radius, child: widget.child),
          ),
        ),
        ),
      ),
    );
  }
}

/// A round glass control for sitting on top of artwork.
class GlassKey extends StatelessWidget {
  const GlassKey(this.icon, {super.key, required this.onTap, required this.tip, this.size = 42});
  final IconData icon;
  final VoidCallback? onTap;
  final String tip;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Lift(
      radius: size / 2,
      scale: 1.08,
      onTap: onTap,
      child: Glass0(
        radius: size / 2,
        blur: 14,
        child: SizedBox.square(dimension: size, child: Icon(icon, size: size * 0.5, color: Ink0.text)),
      ),
    ),
  );
}

class PosterTile extends StatelessWidget {
  const PosterTile(this.title, this.logo, {super.key, this.caption, this.icon = Icons.movie_rounded, required this.onTap});
  final String title;
  final String? logo;
  final String? caption;
  final IconData icon;
  final VoidCallback onTap;

  static const width = 164.0;
  static const artHeight = 246.0;
  static const height = artHeight + 50;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: width,
        height: artHeight,
        child: Lift(onTap: onTap, child: Art(logo, cache: posterCache, fallback: TitleArt(title, icon: icon))),
      ),
      const SizedBox(height: 9),
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w500)),
      if (caption != null) Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, c: Ink0.faint)),
    ],
  );
}

/// A 16:9 tile: artwork above, two lines below, optional progress on the art.
class WideTile extends StatelessWidget {
  const WideTile({super.key, required this.title, required this.art, required this.onTap, this.subtitle, this.progress, this.live = false, this.width = 288});
  final String title;
  final String? subtitle;
  final Widget art;
  final VoidCallback onTap;
  final double? progress;
  final bool live;
  final double width;

  static double heightFor(double width) => width * 9 / 16 + 54;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Lift(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              art,
              if (live)
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: Ink0.live, borderRadius: BorderRadius.circular(5)),
                    child: Text('Live', style: ts(11.5, w: FontWeight.w600, c: Colors.white)),
                  ),
                ),
              if (progress != null) Positioned(left: 0, right: 0, bottom: 0, child: Bar0(progress!, height: 4)),
            ],
          ),
        ),
      ),
      const SizedBox(height: 9),
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500)),
      if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: Ink0.dim)),
    ],
  );
}

