import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:media_kit_video/media_kit_video.dart' show SubtitleViewConfiguration;

import '../core/data/subtitle_data.dart';
import '../core/store.dart';
import 'look.dart';

// How subtitles are drawn. Vesper draws them itself rather than libass, so the
// settings are plain text styling, a screen resize can't break them, and every
// change shows on the next frame with nothing asked of the player underneath.

/// What the Style tab is doing right now, for the picture behind it.
class SubtitleLive extends ChangeNotifier {
  int? _position;
  bool _styling = false;

  /// Where the position slider is while it is being moved, before it is saved.
  int? get position => _position;
  set position(int? v) {
    if (v == _position) return;
    _position = v;
    notifyListeners();
  }

  /// The Style tab is open, so a sample line shows when no subtitles do.
  bool get styling => _styling;
  set styling(bool v) {
    if (v == _styling) return;
    _styling = v;
    notifyListeners();
  }
}

final subtitleLive = SubtitleLive();

/// The words shown while styling with no subtitles on.
const subtitleSample = 'This is how your subtitles will look';

/// An outline drawn as shadows on every side, since one Text can't be stroked.
List<Shadow>? subtitleEdge(Color color, double width) {
  if (width <= 0) return null;
  return [
    for (var i = 0; i < 8; i++) Shadow(color: color, blurRadius: width * 0.6, offset: Offset(math.cos(i * math.pi / 4) * width, math.sin(i * math.pi / 4) * width)),
  ];
}

/// Each subtitle font's face: its family and the weight it is drawn at. Easy
/// to read, Clean and Classic come with Vesper (see pubspec.yaml), each free
/// under the SIL Open Font License. Standard is the app's own Windows font, and
/// Anime is Trebuchet MS, which comes with Windows, bold like anime subtitles
/// usually are. Letters a face lacks, such as another script's, come from the
/// system's own fonts.
const subtitleFaces = <SubtitleFont, (String?, FontWeight)>{
  SubtitleFont.standard: (null, FontWeight.w500),
  SubtitleFont.easy: ('VesperSubEasy', FontWeight.w700),
  SubtitleFont.clean: ('VesperSubClean', FontWeight.w600),
  SubtitleFont.classic: ('VesperSubClassic', FontWeight.w800),
  SubtitleFont.anime: ('Trebuchet MS', FontWeight.w700),
};

/// [f]'s face as a style, to draw subtitles or a sample of the font.
TextStyle subtitleFace(SubtitleFont f) {
  final (family, weight) = subtitleFaces[f]!;
  return TextStyle(fontFamily: family ?? uiFont, fontFamilyFallback: [?uiFont, if (Platform.isWindows) 'Segoe UI'], fontWeight: weight);
}

/// The three bundled fonts' licenses, beside the packages' on the About page.
void addSubtitleFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (name, file) in const [('Atkinson Hyperlegible (subtitle font)', 'AtkinsonHyperlegible'), ('Inter (subtitle font)', 'Inter'), ('Archivo (subtitle font)', 'Archivo')]) {
      yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString('assets/fonts/OFL-$file.txt'));
    }
  });
}

/// How subtitles in [st] look.
SubtitleViewConfiguration subtitleLookOf(SubtitleStyle st) {
  final box = st.box.clamp(0, 100);
  return SubtitleViewConfiguration(
    style: subtitleFace(st.font).copyWith(
      height: 1.4,
      fontSize: st.size.toDouble(),
      color: subtitleColors[st.color] ?? subtitleColors.values.first,
      backgroundColor: box == 0 ? null : subtitleBox.withValues(alpha: box / 100),
      shadows: subtitleEdge(subtitleOutlines[st.outline] ?? subtitleOutlines.values.first, st.edge.width),
    ),
    padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + (subtitlePositionMost - st.position) * 8.0),
  );
}

/// How subtitles look from the settings, with the position slider where it is
/// while it is being moved. With [anime], in the Anime font when that is on.
SubtitleViewConfiguration subtitleLook(Store s, {bool anime = false}) {
  final st = s.subtitleStyle.forTitle(anime: anime);
  final live = subtitleLive.position;
  return subtitleLookOf(live == null ? st : st.withPosition(live));
}

/// The picture, redrawn with the subtitle look each time a setting or the
/// position slider moves. Nothing else is rebuilt, and playback is never asked
/// to do anything. With [sample] and the Style tab open, a sample line shows.
/// [anime] is whether what plays is anime, for its font.
class LiveSubtitles extends StatelessWidget {
  const LiveSubtitles({super.key, required this.view, this.adjust, this.sample = false, this.anime = false});
  final Widget Function(SubtitleViewConfiguration look) view;
  final SubtitleViewConfiguration Function(SubtitleViewConfiguration look)? adjust;
  final bool sample;
  final bool anime;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: subtitleLive,
    builder: (c, _) {
      final base = subtitleLook(c.store, anime: anime);
      final look = adjust?.call(base) ?? base;
      // The picture stays first and the same type, so it is never rebuilt from scratch.
      return Stack(
        fit: StackFit.expand,
        children: [
          view(look),
          if (sample && subtitleLive.styling) IgnorePointer(child: SubtitleLine(subtitleSample, look: look)),
        ],
      );
    },
  );
}

/// One line drawn the way the player draws subtitles: scaled to the picture
/// from 1080p, held to the bottom by the look's padding.
class SubtitleLine extends StatelessWidget {
  const SubtitleLine(this.text, {super.key, required this.look});
  final String text;
  final SubtitleViewConfiguration look;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final scale = math.sqrt((box.maxWidth * box.maxHeight / (1920 * 1080)).clamp(0.0, 1.0));
      return Container(
        padding: look.padding,
        alignment: Alignment.bottomCenter,
        child: Text(text, style: look.style, textAlign: look.textAlign, textScaler: look.textScaler ?? TextScaler.linear(scale)),
      );
    },
  );
}
