/// Settings read below the Store, by code that has no Store to ask: the source
/// clients, the recorder and the engine. `syncKnobs` in look_data.dart keeps
/// them in step with the saved preferences.
library;

/// The user agent chosen in Settings, or null for each caller's own default.
String? netAgent;

/// What to send as the user agent where [fallback] is the usual name.
String agentOr(String fallback) => netAgent ?? fallback;

/// Headers for a plain request to a provider. Empty keeps the default.
Map<String, String> agentHeaders() => netAgent == null ? const {} : {'User-Agent': netAgent!};

/// How the engine decodes and draws. See `DecodeMode` in player_prefs.dart.
String? videoHwdec;
String? videoOutput;
bool videoSimple = false;

/// Which column a channel's name comes from: cleaned up, or as the provider sent it.
String channelNameColumn = 'i.title';

/// Full players on screen. A scheduled refresh waits for them, so a big download
/// never competes with what someone is watching.
int playersOpen = 0;

/// True while the full player covers everything else. Screens under it have
/// nothing to show, and a rebuild down there would hold up the video's frames.
bool playerOnTop = false;

/// True to show each channel once, on its best copy.
bool groupVariants = false;

/// Frames timed to the screen's own rate and blended between, so motion runs
/// even rather than in small jumps. Settings, Playback, Smooth motion.
bool videoSmooth = false;
