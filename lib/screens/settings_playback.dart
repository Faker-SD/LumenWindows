import 'package:flutter/material.dart';

import '../core/data/play_data.dart' show pictureZooms;
import '../core/data/play_extras_data.dart' show PlayExtras;
import '../core/data/player_prefs.dart';
import '../core/data/subtitle_data.dart';
import '../core/data/watch_data.dart';
import '../core/engine.dart' show BufferSize;
import '../core/store.dart';
import '../ui/controls.dart';
import '../ui/look.dart';
import '../ui/tv.dart';
import 'player.dart' show popOutPref;
import 'player_panels.dart' show pictures;
import 'settings_look.dart' show SettingHead;
import 'source_page.dart' show SettingLine, askFirst, tell;

String _seconds(int s) => s == 0 ? 'Off' : '$s s';
String _hide(double s) => s == 0 ? 'Never' : '${s == s.roundToDouble() ? s.round() : s} seconds';

Map<String, String> languageChoices({required bool stream}) => {languageAuto: 'Automatic', if (stream) languageStream: 'Stream default', for (final l in contentLanguages) l.code: l.name};

class PlaybackSection extends StatelessWidget {
  const PlaybackSection({super.key});

  Widget _flip(Store s, String title, String note, String pref, {bool on = true}) => SettingLine(
    title,
    note: note,
    trailing: Switch(value: on ? s.pref(pref) != '0' : s.pref(pref) == '1', onChanged: (v) => s.setPref(pref, v ? '1' : '0')),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final p = s.playerPrefs;
    final rewind = BufferSize.named(s.pref('player.buffer'));
    // The same reading the players draw from, old settings included.
    final look = s.subtitleStyle;
    final size = look.size;
    final position = look.position;
    final color = look.color;
    final shape = pictures.containsKey(p.picture) ? p.picture : pictures.keys.first;
    final hide = p.hideAfterS ?? (isTv ? hideDefaultTvS : hideDefaultS);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingHead('Episodes'),
        Group0(
          children: [
            _flip(s, 'Auto-play next episode', 'When an episode ends, the next one starts. Turn it off to choose each time.', autoNextPref),
            // Someone asleep: it stops and asks (the owner, 2026-12-07).
            SettingLine(
              'Are you still watching?',
              note: 'After episodes start on their own with nothing pressed, Lumen stops and asks before the next one.',
              trailing: ListStepper<int>(values: const [0, 1, 2, 3], value: s.stillWatchingAfter.clamp(0, 3), label: (n) => n == 0 ? 'Off' : 'After $n', onPick: (v) => s.stillWatchingAfter = v),
            ),
            _flip(s, 'Next episode button', 'Shows the next episode over the last seconds of this one, so you can skip the credits.', nextButtonPref),
          ],
        ),
        const SettingHead('Starting and switching'),
        Group0(
          children: [
            SettingLine(
              'Open to last channel',
              note: 'Lumen starts in the player on the channel you watched last. If that channel can\'t open, you land on Home.',
              trailing: Switch(value: s.openLast, onChanged: (v) => s.setPref(openLastPref, v ? '1' : '0')),
            ),
            // A floating window needs a mouse, and a second picture is too much for a TV box.
            if (!isTv) _flip(s, 'Keep playing when I leave the player', 'What you are watching carries on in a small window while you browse. Drag it anywhere.', popOutPref),
            SettingLine(
              'Buffer',
              note: 'Seconds to hold before playing. More rides out interruptions, but sits further behind live. Applies to the next stream.',
              trailing: ListStepper<int>(values: bufferSteps, value: bufferSteps.contains(p.bufferSeconds) ? p.bufferSeconds : 0, label: _seconds, onPick: (v) => s.setPref(bufferSecondsPref, '$v')),
            ),
            SettingLine(
              'Live rewind buffer',
              note: '${rewind.hint}. A larger buffer uses more memory. Applies to the next stream.',
              below: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final b in BufferSize.values) Tag(b.label, on: b == rewind, onTap: () => s.setPref('player.buffer', b.name))],
              ),
            ),
            SettingLine(
              'Channel switching delay',
              note: 'A pause before the next live channel opens. Change it only if channels fail to start when you switch quickly.',
              trailing: Stepper0(
                label: '${p.zapDelayMs} ms',
                onDown: p.zapDelayMs <= 0 ? null : () => s.setPref(zapDelayPref, '${p.zapDelayMs - zapStepMs}'),
                onUp: p.zapDelayMs >= zapMostMs ? null : () => s.setPref(zapDelayPref, '${p.zapDelayMs + zapStepMs}'),
              ),
            ),
            _flip(s, 'Offer to switch freezing streams', 'When a stream keeps freezing, Lumen offers another feed of the same channel.', offerSwitchPref),
            _flip(s, 'Check feeds before offering', 'Briefly asks up to three other feeds which ones answer. Only when your account has a spare stream.', checkFeedsPref),
            _flip(s, 'Smooth motion', 'Times each frame to your screen and blends between them, so a film made at 24 frames runs more evenly on a 60 Hz screen. On some computers the sound drifts behind the picture with it: then leave it off. Applies to the next stream.', smoothPref, on: false),
            _flip(s, 'Lower quality to stop buffering', 'When no other feed helps, drops to a lower quality of the same stream until you change channel.', lowerQualityPref),
            if (!isTizen)
              _flip(
                s,
                'Keep the last few minutes for clips',
                'Live channels play through Lumen on this ${isTv ? 'device' : 'PC'}, which keeps about five minutes on disk so Clip can save what you just watched. Still one connection to your provider. Turn off if a channel plays worse with it.',
                clipBufferPref,
              ),
            SettingLine(
              'Hide the controls after',
              note: 'How long they stay up after you stop using them. Never keeps them up.',
              trailing: ListStepper<double>(values: hideSteps, value: hideSteps.contains(hide) ? hide : hideDefaultS, label: _hide, width: 100, onPick: (v) => s.setPref(hideAfterPref, '$v')),
            ),
            _flip(s, 'Show stream details', 'A small line of picture and sound formats and seconds buffered, while the controls are up.', detailsPref, on: false),
            const SettingLine('Resume', note: 'Movies and episodes reopen where you stopped. Title pages show the time left and offer to start over.'),
          ],
        ),
        const SettingHead('Picture'),
        Group0(
          children: [
            _flip(s, 'Deinterlace', 'Removes the combing on interlaced channels. Costs some processing power.', deinterlacePref, on: false),
            SettingLine(
              'Picture shape',
              note: 'How a stream fills the screen until you pick something else in the player.',
              trailing: Choose0<String>(items: {for (final k in pictures.keys) k: k}, value: shape, onPick: (v) => s.setPref(picturePref, v)),
            ),
            SettingLine(
              'Zoom',
              note: 'How far in a stream starts.',
              trailing: Picker0<double>(items: {for (final z in pictureZooms) z: '${z}x'}, value: pictureZooms.contains(p.zoom) ? p.zoom : 1.0, onPick: (v) => s.setPref(zoomPref, '$v')),
            ),
          ],
        ),
        const SettingHead('Sound'),
        Group0(
          children: [
            SettingLine(
              'Preferred audio language',
              note: 'Picks this language when a stream has it. Automatic uses your device language. A track you choose on a channel is remembered for that channel.',
              trailing: Choose0<String>(items: languageChoices(stream: true), value: s.pref(audioLanguagePref) ?? languageAuto, onPick: (v) => s.setPref(audioLanguagePref, v)),
            ),
            _flip(s, 'Previews start with sound', 'Previews on Live, Guide and Home open with sound instead of muted.', previewSoundPref, on: false),
            _flip(s, 'Remember volume', 'Starts at the volume you left it. Off always starts at full.', rememberVolumePref),
            SettingLine(
              'Audio delay',
              note: 'Moves the sound later, or earlier below zero, when lips and voices do not line up.',
              trailing: Stepper0(
                label: '${p.audioDelayMs} ms',
                onDown: p.audioDelayMs <= -audioDelayMostMs ? null : () => s.setPref(audioDelayPref, '${p.audioDelayMs - audioDelayStepMs}'),
                onUp: p.audioDelayMs >= audioDelayMostMs ? null : () => s.setPref(audioDelayPref, '${p.audioDelayMs + audioDelayStepMs}'),
              ),
            ),
            SettingLine(
              'Volume boost',
              note: 'Makes quiet streams louder than full volume. Loud streams may distort.',
              trailing: ListStepper<int>(values: boostSteps, value: boostSteps.contains(p.boostDb) ? p.boostDb : 0, label: (d) => d == 0 ? 'Off' : '+$d dB', onPick: (v) => s.setPref(boostPref, '$v')),
            ),
            _flip(s, 'Dolby and DTS passthrough for movies and series', 'Sends surround sound untouched to a receiver or soundbar. Without one you may hear nothing.', spdifFilmsPref, on: false),
            _flip(s, 'Dolby and DTS passthrough for live channels', 'The same for live, where the format can change mid-stream and cut the sound for a moment.', spdifLivePref, on: false),
          ],
        ),
        const SettingHead('Subtitles'),
        Group0(
          children: [
            SettingLine(
              'Preferred subtitle language',
              note: 'The language picked when subtitles come on. Automatic uses your device language.',
              trailing: Choose0<String>(items: languageChoices(stream: false), value: s.pref(subtitleLanguagePref) ?? languageAuto, onPick: (v) => s.setPref(subtitleLanguagePref, v)),
            ),
            _flip(
              s,
              'Turn subtitles on automatically',
              'Shows subtitles when a stream has them, in your preferred language, or else its first track. Off, they stay off until you pick a track.',
              subtitleAutoPref,
              on: false,
            ),
            SettingLine(
              'Subtitle font',
              note: 'Easy to read keeps letters that look alike, such as I, l and 1, apart.',
              below: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final f in SubtitleFont.values) Tag(f.label, on: f == look.font, onTap: () => s.setPref(subtitleFontPref, f.name))],
              ),
            ),
            _flip(s, 'Anime uses its own font', 'Anime shows in the Anime font, bold like anime subtitles usually are, whatever font you pick above.', subtitleAnimeFontPref),
            SettingLine(
              'Subtitle size',
              trailing: ListStepper<int>(values: subtitleSizes, value: subtitleSizes.contains(size) ? size : defaultSubtitleSize, label: (v) => '$v', onPick: (v) => s.setPref(subtitleSizePref, '$v')),
            ),
            SettingLine(
              'Subtitle color',
              below: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final n in subtitleColors.keys) Tag(n, on: n == color, onTap: () => s.setPref(subtitleColorPref, n))],
              ),
            ),
            SettingLine(
              'Subtitle outline color',
              below: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final n in subtitleOutlines.keys) Tag(n, on: n == look.outline, onTap: () => s.setPref(subtitleOutlinePref, n))],
              ),
            ),
            SettingLine(
              'Subtitle outline thickness',
              note: 'A line around the letters, so they read on any picture.',
              trailing: Picker0<SubtitleEdge>(items: {for (final e in SubtitleEdge.values) e: e.label}, value: look.edge, onPick: (v) => s.setPref(subtitleEdgePref, v.name)),
            ),
            SettingLine(
              'Subtitle background box',
              note: 'A dark box behind the text, for busy pictures.',
              trailing: Picker0<int>(
                items: {for (final b in subtitleBoxLevels) b: b == 0 ? 'Off' : '$b%'},
                value: subtitleBoxLevels.contains(look.box) ? look.box : subtitleBoxLevels.last,
                onPick: (v) => s.setPref(subtitleBoxPref, '$v'),
              ),
            ),
            SettingLine(
              'Subtitle position',
              note: 'How far up the picture they sit. 100% is the bottom edge.',
              trailing: Stepper0(
                label: position == 100 ? 'Bottom' : '$position%',
                onDown: position <= subtitlePositionLeast ? null : () => s.setPref(subtitlePositionPref, '${(position - 5).clamp(subtitlePositionLeast, 100)}'),
                onUp: position >= 100 ? null : () => s.setPref(subtitlePositionPref, '${(position + 5).clamp(subtitlePositionLeast, 100)}'),
              ),
            ),
          ],
        ),
        const SettingHead('If video has problems'),
        Group0(
          children: [
            SettingLine(
              'Video decoding',
              note:
                  'Auto uses the graphics chip when it can. If the picture is green, black or broken, try Safe mode, then Software.${isTv ? ' On a slow box, Direct to screen uses the least power, but some channels may not open with it.' : ''} Applies to the next stream.',
              below: Picker0<DecodeMode>(
                items: {
                  for (final d in DecodeMode.values)
                    if (isTv || d != DecodeMode.direct) d: d.label,
                },
                value: s.decodeMode,
                onPick: (v) => s.setPref(decodePref, v.name),
              ),
            ),
            _flip(s, 'Simple rendering', 'Draws the picture the simplest way. Can stop flicker on older graphics chips, and uses more processor. Applies to the next stream.', simplePref, on: false),
            SettingLine(
              'Decoding threads',
              note: 'For software decoding. Try 1 if the picture glitches.',
              trailing: Picker0<int>(items: const {0: 'Auto', 1: '1', 2: '2', 4: '4'}, value: const {0, 1, 2, 4}.contains(p.threads) ? p.threads : 0, onPick: (v) => s.setPref(threadsPref, '$v')),
            ),
            SettingLine(
              'Reset playback settings',
              note: 'Puts everything on this page back the way it started.',
              trailing: Action0(
                'Reset',
                onTap: () async {
                  if (!await askFirst(context, 'Reset playback settings?', 'Everything on this page goes back to how it started. Tracks remembered for a channel stay.', 'Reset')) return;
                  s.resetPlayback();
                  if (context.mounted) tell(context, 'Playback settings are back to how they started.');
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
