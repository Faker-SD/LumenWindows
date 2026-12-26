import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/addons/stremio.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../../ui/net_image.dart';
import '../../ui/watch_look.dart';
import 'watch_preview.dart' show watchMetaShared;
import 'watch_title_more.dart' show watchLogoArt;

final _tmdbSize = RegExp(r'/t/p/(original|w500)/');

/// A picture address at the size Home draws it. TMDB-style links name their
/// size in the path, so a poster asks for w342 and a backdrop for w1280 rather
/// than the full original. Every other link is left alone.
String? watchArt(String? url, {bool wide = false}) {
  // Cinemeta's medium wide picture is soft on any big screen.
  if (wide && url != null && url.contains('metahub.space/background/medium/')) return url.replaceFirst('/background/medium/', '/background/large/');
  if (url == null || !url.contains('/t/p/')) return url;
  return url.replaceFirst(_tmdbSize, wide ? '/t/p/w1280/' : '/t/p/w342/');
}

final _anyTmdbSize = RegExp(r'/t/p/(original|w\d+)/');

/// A wide picture for a whole screen [px] pixels across: TMDB's original past
/// 1600, its 1280 below, and Cinemeta's large. Other links pass through.
String? watchBigArt(String? url, double px) => webArt(url?.replaceFirst(_anyTmdbSize, px > 1600 ? '/t/p/original/' : '/t/p/w1280/').replaceFirst('metahub.space/background/medium/', 'metahub.space/background/large/'));

/// [url], unless it is likely a cut-out. Addons send see-through pictures, such
/// as artwork with no background, as PNG, and on a card those show as odd
/// shapes with dark edges, so the card picks another picture instead.
String? watchSolidArt(String? url) => url == null || (Uri.tryParse(url)?.path.toLowerCase().endsWith('.png') ?? false) ? null : url;

/// What kind of title it is, for a details line.
String watchKind(String type) => switch (type) {
  'movie' => 'Movie',
  'series' => 'Series',
  '' => '',
  final t => '${t[0].toUpperCase()}${t.substring(1)}',
};

/// Type, genres and year joined by dots, then the IMDb rating in gold.
class WFacts extends StatelessWidget {
  const WFacts(this.m, {super.key, this.size = 15, this.genres = 1});
  final MetaPreview m;
  final double size;
  final int genres;
  @override
  Widget build(BuildContext context) {
    final parts = [watchKind(m.type), ...m.genres.take(genres), ?m.releaseInfo].where((p) => p.isNotEmpty).join(' · ');
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (parts.isNotEmpty) Text(parts, style: wt(size, c: W0.text2)),
        if (m.imdbRating != null)
          Text(
            'IMDb ${m.imdbRating}',
            style: wt(size, w: FontWeight.w700, c: W0.rating),
          ),
      ],
    );
  }
}

// Logos from titles' full details, for catalog entries that come without one,
// as most do. Kept while Vesper runs, so a banner coming round again has it.
final _logoOf = <String, String?>{};

/// [m]'s own logo, the way the title's page shows it: from its catalog entry,
/// else from its details once [findTitleLogo] looked.
String? titleLogo(MetaPreview m) => watchLogoArt(m.logo) ?? watchLogoArt(_logoOf['${m.type}/${m.id}']);

/// Looks in [m]'s details for its logo, once, when its catalog entry has none.
/// True when it found one just now.
Future<bool> findTitleLogo(Store s, MetaPreview m) async {
  final key = '${m.type}/${m.id}';
  if (titleLogo(m) != null || _logoOf.containsKey(key) || s.closed) return false;
  final full = await watchMetaShared(s, m);
  // Not found now may be an addon that failed, so it may be asked again later.
  if (full != null && !_logoOf.containsKey(key)) _logoOf[key] = full.logo;
  return titleLogo(m) != null;
}

/// The title's own logo, as Nuvio shows it, or its name in big letters while
/// the logo is found and loads, or when it has none.
class WTitleMark extends StatefulWidget {
  const WTitleMark(this.m, {super.key, required this.size, this.logoHeight = 120, this.lines = 2});
  final MetaPreview m;
  final double size;
  final double logoHeight;
  final int lines;
  @override
  State<WTitleMark> createState() => _WTitleMarkState();
}

class _WTitleMarkState extends State<WTitleMark> {
  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(WTitleMark old) {
    super.didUpdateWidget(old);
    if (old.m.id != widget.m.id) _find();
  }

  void _find() {
    final m = widget.m;
    findTitleLogo(context.storeOnce, m).then((found) {
      if (found && mounted && widget.m.id == m.id) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final size = widget.size, logoHeight = widget.logoHeight, lines = widget.lines;
    final name = Text(
      m.name.toUpperCase(),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: wt(size, w: FontWeight.w800, height: 1.0, spacing: -0.5),
    );
    final logo = titleLogo(m);
    if (logo == null) return name;
    return LayoutBuilder(
      builder: (_, box) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: logoHeight, maxWidth: math.min(box.maxWidth, 520)),
        child: NetImage(logo, fit: BoxFit.contain, failed: name, frameBuilder: (_, child, frame, _) => frame == null ? name : child),
      ),
    );
  }
}

/// [m]'s wide picture for this window, and how many pixels of it are kept. As many pixels as the screen has, up to
/// 4K: TMDB's original on a big screen rather than its 1280 copy, which looked soft (the owner's report, 2026-11-10).
({String? url, int width}) watchBackdropArt(BuildContext context, MetaPreview? m) {
  final px = MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context);
  return (url: watchBigArt(m?.background, px) ?? webArt(m?.poster), width: math.min(px, 3840).round());
}

/// A title's wide picture, anchored right and faded into the page on the left
/// and at the bottom. A new title crossfades in.
class WatchBackdrop extends StatelessWidget {
  const WatchBackdrop(this.m, {super.key, this.tv = false, this.deep = false, this.clip});
  final MetaPreview? m;
  final bool tv;

  /// A picture that reaches down behind the rows: clearer at the top, and gone by its foot.
  final bool deep;

  /// Over the picture and under its fades, such as a TV banner's preview.
  final Widget? clip;

  @override
  Widget build(BuildContext context) {
    // Pure black or the usual near-black, from Settings, Look.
    final bg = wlook(context).background;
    final m = this.m;
    final (:url, :width) = watchBackdropArt(context, m);
    final art = url == null
        ? const SizedBox.expand(key: ValueKey('none'))
        : NetImage(url, key: ValueKey(url), fit: BoxFit.cover, alignment: tv ? Alignment.center : Alignment.topCenter, cacheWidth: width, failed: const SizedBox.expand());
    return Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.topRight,
          child: FractionallySizedBox(
            widthFactor: tv ? 0.78 : 1,
            heightFactor: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(duration: motion(context, Duration(milliseconds: deep ? 700 : 400)), layoutBuilder: wCover, child: art),
                ?clip,
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [for (final a in deep ? const [.94, .72, .38, .1, .0] : const [1.0, .86, .5, .12, .0]) bg.withValues(alpha: a)],
              stops: const [0, .22, .42, .62, .8],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: deep ? [for (final a in const [.35, .0, .0, .55, .86, 1.0]) bg.withValues(alpha: a)] : tv ? [bg.withValues(alpha: 0), bg.withValues(alpha: 0), bg] : [bg.withValues(alpha: .35), bg.withValues(alpha: 0), bg.withValues(alpha: 0), bg],
              stops: deep ? const [0, .14, .4, .64, .84, 1] : tv ? const [0, .4, .62] : const [0, .18, .6, 1],
            ),
          ),
        ),
      ],
    );
  }
}

/// The words over the banner: logo or name, details and a short description.
/// On a PC it adds Play and More info; a TV banner has no keys.
class WatchHeroText extends StatelessWidget {
  const WatchHeroText(this.m, {super.key, this.tv = false, this.onOpen, this.facts});
  final MetaPreview m;
  final bool tv;
  final ValueChanged<MetaPreview>? onOpen;

  /// In place of the usual details line, such as a TV banner's fuller facts.
  final Widget? facts;
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WTitleMark(m, size: tv ? 44 : (w * 0.04).clamp(34, 64), logoHeight: tv ? 100 : 120),
        SizedBox(height: tv ? 14 : 18),
        facts ?? WFacts(m, size: tv ? 14 : 15),
        if (m.description != null) ...[
          SizedBox(height: tv ? 10 : 14),
          Text(
            m.description!,
            maxLines: tv ? 4 : 3,
            overflow: TextOverflow.ellipsis,
            style: wt(tv ? 15 : 16, c: const Color(0xFFCFCFCF), height: 1.5),
          ),
        ],
        if (!tv && onOpen != null) ...[
          const SizedBox(height: 22),
          // Streams arrive in phase 2, so Play opens the title's page for now.
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              WPlayPill('Play', onTap: () => onOpen!(m)),
              WPill('More info', icon: Icons.info_outline_rounded, onTap: () => onOpen!(m)),
            ],
          ),
        ],
      ],
    );
  }
}

/// On a wide window the title, its line and keys grow with it, as they look on
/// a 1700-wide one, so the banner keeps its weight on a big screen (the
/// owner's ask, 2026-11-10).
double watchHeroScale(double width) => (width / 1700).clamp(1.0, 1.6);
