/// A failure Vesper words itself. Nothing in these messages quotes a provider's
/// reply or an address, so they can be stored and shown as they are.
class SourceFailure implements Exception {
  const SourceFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

const portalNotFound = 'That address did not answer like a portal. Check it with your provider.';
const portalRefused = 'The portal refused this MAC address. Check it with your provider.';
const portalBlocked = 'The portal says this device is blocked. Check with your provider.';
const portalLogin = 'This portal also asks for a login, which Lumen cannot enter yet.';
const portalLost = 'The portal stopped answering properly. Try again in a moment.';
const tunerNotFound = 'Something answered at that address, but it is not an antenna tuner.';
/// Add-ons off: a title of Lumen's catalog the TV source has no copy of.
const notInIptv = 'Your IPTV doesn\'t have this one.';
/// Add-ons off: a series the TV source has, but not this episode.
const episodeNotInIptv = 'Your IPTV has this series, but not this episode.';
const tunerEmpty = 'This tuner has no channels yet. Run a channel scan on it first.';

const wrongLogin = 'The server says this username or password is wrong. Check both exactly as your provider sent them.';
const notAccount = 'That address answered, but not with an account. Check the server address and port with your provider.';
const webPage = 'That address opened a web page, not an IPTV login. Check the address and port. A network block page looks like this too.';
const notIptv = 'That address answered, but not like an IPTV service. Check the address and port with your provider.';

// What a block looks like in a reply. Vesper never shows the reply itself, which
// can hold anything, only one of these.
const vpnBlocked = 'This server does not accept connections from a VPN or proxy. Turn yours off, or change location, and try again.';
const regionBlocked = 'This server does not accept connections from your country or region. If your provider told you to use a VPN, connect it and try again.';
const ispBlocked = 'This server is blocking your internet provider. Ask your IPTV provider about it, or connect a VPN if they told you to use one.';
const addressBlocked = 'This server has blocked your internet address, often after too many failed tries. Wait a while, or ask your provider to unblock it.';
const agentBlocked = 'This server turned away the player name Lumen sends. Try a different user agent in Settings, under Advanced.';
const accountExpired = 'The provider says this account has expired. Renew it with them, then try again.';
const accountOff = 'The provider has turned this account off. Contact them to find out why.';
const accountBanned = 'The provider has banned this account. Contact them to find out why.';
const tooManyOpen = 'This account has too many connections open. Stop watching on another device, wait a minute, and try again.';

/// A Multi tile that gave up while another tile from the same account plays on,
/// so the internet and the provider are fine and the stream limit is the likely cause.
const tileLimitText = 'Your provider stopped this tile, most likely because your account is at its stream limit. Your other tiles keep playing.';

/// The reply's own words, when they name a reason. Null when they don't.
String? blockReason(String reply) {
  final t = reply.toLowerCase();
  if (t.isEmpty) return null;
  bool has(String pattern) => RegExp(pattern).hasMatch(t);
  if (has(r'\b(vpn|proxy|proxies|anonymi[sz]er)\b')) return vpnBlocked;
  if (has(r'\b(country|countries|region|geo|geoblock\w*|location)\b')) return regionBlocked;
  if (has(r'\bisp\b')) return ispBlocked;
  if (has(r'user.?agent')) return agentBlocked;
  if (has(r'\bip\b|ip.?address|\bbanned ip\b')) return addressBlocked;
  if (has(r'expired')) return accountExpired;
  if (has(r'\bbanned\b')) return accountBanned;
  if (has(r'\b(disabled|suspended|deactivated|inactive)\b')) return accountOff;
  if (has(r'max.*connection|too many connection|connection limit')) return tooManyOpen;
  if (has(r'invalid.*(login|credential|password|username|user)|wrong.*(password|username)|incorrect')) return wrongLogin;
  return null;
}

/// An account state from a login reply, in full words.
String accountStateText(String status) => switch (status.toLowerCase()) {
  'expired' => accountExpired,
  'banned' => accountBanned,
  'disabled' || 'suspended' || 'inactive' => accountOff,
  final s when RegExp(r'^[a-z ]{1,24}$').hasMatch(s) => 'The provider says this account is $s. Ask them what that means for your plan.',
  _ => 'The provider says this account is not active. Ask them why.',
};

const _blocked = 'The server blocked this connection (error N). This is usually about your network or location rather than your login. If this account needs a VPN, connect it and try again. If you are already on one, turn it off or change location.';
const _firewall = 'The provider\'s firewall blocked this connection (error N). This is usually about your network or location rather than your login. If this account needs a VPN, connect it and try again. If you are already on one, turn it off or change location.';
const _payment = 'The provider says this account needs payment or renewal (error N).';
const _noLogin = 'Nothing answers as an IPTV login at this address (error N). Check the server address and port with your provider.';
const _linkGone = 'Nothing was found at that link (error N). It may have moved or expired.';
const _linkRefused = 'The provider refused this link (error N). It may have expired.';
const _badRequest = 'The server did not accept the request (error N). Check the address with your provider.';
const _proxy = 'A proxy on your network is asking for a login (error N). Check your proxy or VPN settings.';
const _slow = 'The server took too long to reply (error N). Try again in a moment.';
const _tooMany = 'The server is limiting requests after too many tries (error N). Wait a few minutes, then try again.';
const _legal = 'This service is not available in your country (error N). If your provider told you to use a VPN, connect it and try again.';
const _limit = 'The server turned this away because too many connections are open (error N). Stop watching on another device, wait a minute, and try again.';
const _broken = 'The provider\'s server hit an internal error (error N). This is on their side. Try again later.';
const _down = 'The provider\'s server is down or overloaded (error N). This is on their side. Try again later.';
const _secure = 'The secure connection to the provider\'s server failed (error N). This is on their side. Try again later, or ask them about it.';
const _unknown = 'The server answered with error N. Try again later, and give your provider that number if it keeps happening.';

const _templates = {_blocked, _firewall, _payment, _noLogin, _linkGone, _linkRefused, _badRequest, _proxy, _slow, _tooMany, _legal, _limit, _broken, _down, _secure, _unknown};

/// Why a server answered with [status], as far as the reply shows. [login] is an
/// account sign-in, as opposed to a link to a playlist or guide.
String replyProblem(int status, {String body = '', Map<String, String> headers = const {}, bool login = true}) {
  final said = blockReason(body.length > 4096 ? body.substring(0, 4096) : body);
  if (said != null && status != 404) return said;
  final firewall = headers.containsKey('cf-ray') || (headers['server'] ?? '').toLowerCase().contains('cloudflare');
  final text = switch (status) {
    401 => login ? wrongLogin : _linkRefused,
    402 => _payment,
    403 => firewall ? _firewall : _blocked,
    404 || 410 => login ? _noLogin : _linkGone,
    400 || 405 || 406 => _badRequest,
    407 => _proxy,
    408 || 504 || 522 || 524 => _slow,
    429 => _tooMany,
    451 => _legal,
    456 || 458 => _limit,
    500 => _broken,
    502 || 503 || 509 || 520 || 521 || 523 || 530 => _down,
    525 || 526 => _secure,
    _ => _unknown,
  };
  return text.replaceAll('error N', 'error $status');
}

const notFoundText = 'Lumen could not find that server name. Check the address for typos. If this server needs a VPN, connect it first.';
const tooLongText = 'The server took too long to answer. If it needs a VPN, connect it first. Otherwise try again in a moment.';
const notReachedText = 'Lumen could not reach that server. Check the address and your internet connection.';
const noRouteText = 'This device has no route to that server. Check your internet connection and any VPN you use.';
const portClosedText = 'The server is there, but it turned the connection away on this port. Check the port number in the address.';
const cutOffText = 'The server cut the connection as soon as Lumen connected. It may be blocking your network, or the address may need http rather than https.';
const secureText = 'The secure connection to that server failed. If your provider gave you an http address, use http rather than https.';
const missingFileText = 'That file could not be opened. It may have moved.';
/// mpv's words when it can't open a video output, while sound carries on.
bool isNoVideoOutput(String line) => line.contains('initializing the VO') || line.contains('initializing the selected video_out');

const noVideoOutputText = 'This device could not start its video output, so there is sound but no picture. Try Video decoding in Settings, Playback.';

const noSpeechText = 'This device has no speech service, so voice search is off. Type instead, or check for updates to the Google app.';
const noOverlayScreenText = 'This box hides the setting that lets Lumen open by itself, so it cannot start with the TV here.';
const noHomeScreenText = 'This box has no screen for choosing a home app.';
const appWontOpenText = 'That app would not open. It may have been removed from this box.';
const micRefusedText ='Lumen needs the microphone for voice search. Allow it in your device settings, under Apps.';
const noMicText = 'No microphone answered. Check that your remote is paired, and hold its mic button if it has one.';
const notHeardText = "Nothing came through. Try again, a little closer to the remote.";
const unexpectedText = 'Lumen hit a problem it did not expect while talking to your provider. Try again. If it keeps happening, save a report from Settings, under Support.';

/// What a network error means. Its own text can quote a link holding a password,
/// so it is only ever read, and never comes back out.
String networkProblem(String raw) {
  // The link is cut first: a portal's own address holds the word handshake.
  final t = raw.toLowerCase().replaceAll(RegExp(r'[a-z][a-z0-9+.-]*://\S*'), '');
  bool has(List<String> words) => words.any(t.contains);
  if (has(['failed host lookup', 'no such host', 'nodename', 'errno = 11001', 'errno = 11004'])) return notFoundText;
  if (has(['handshake', 'certificate'])) return secureText;
  if (has(['timeoutexception', 'timed out', 'errno = 10060', 'errno = 110,', 'semaphore timeout'])) return tooLongText;
  if (has(['refused', 'errno = 10061', 'errno = 111'])) return portClosedText;
  if (has(['unreachable', 'errno = 10051', 'errno = 10065', 'errno = 101,', 'errno = 113'])) return noRouteText;
  if (has(['connection reset', 'forcibly closed', 'connection closed', 'connection abort', 'errno = 10054', 'errno = 10053', 'errno = 104'])) return cutOffText;
  if (has(['socketexception', 'clientexception', 'connection'])) return notReachedText;
  if (has(['formatexception'])) return notIptv;
  if (has(['pathnotfound', 'cannot open file', 'no such file'])) return missingFileText;
  return unexpectedText;
}

/// Failures where nothing answered at all, as opposed to answering badly.
const noAnswerTexts = {notFoundText, tooLongText, notReachedText, noRouteText, portClosedText};

const _parts = ['Channels', 'Movies', 'Series'];
String _partHead(String what) => '$what did not finish loading. Press Refresh now to try again. ';

/// One part of a source that failed while the rest came through.
String partFailed(String what, String why) => '${_partHead(what)}$why';

/// Every message Vesper words itself, so `plainErrorText` can let them through.
bool isWordedFailure(String text) {
  for (final part in _parts) {
    if (text.startsWith(_partHead(part))) return isWordedFailure(text.substring(_partHead(part).length));
  }
  return _oneFailure(text);
}

bool _oneFailure(String text) => _worded.contains(text) || text.startsWith('The provider says this account is ') || _templates.contains(text.replaceAll(RegExp(r'error \d{3}'), 'error N'));

const _worded = {
  portalNotFound, portalRefused, portalBlocked, portalLogin, portalLost, tunerNotFound, tunerEmpty,
  wrongLogin, notAccount, webPage, notIptv,
  vpnBlocked, regionBlocked, ispBlocked, addressBlocked, agentBlocked, accountExpired, accountOff, accountBanned, tooManyOpen, tileLimitText,
  notFoundText, tooLongText, notReachedText, noRouteText, portClosedText, cutOffText, secureText, missingFileText, unexpectedText,
  // Older wording still saved on a source until its next refresh.
  'The provider refused this login.', 'The provider did not recognize this account.', 'The username or password is wrong.',
};

/// Why an addon gave nothing. See lib/core/addons/addon_client.dart.
enum AddonProblem { unreachable, timeout, notAddon, refused, badReply, needsSetup, noCatalogKey }

/// Addon links hold the user's debrid key, so none of these ever quotes one.
String addonFailure(AddonProblem p) => switch (p) {
  AddonProblem.unreachable => "This addon couldn't be reached. Check the internet connection, or try again later.",
  AddonProblem.timeout => 'This addon took too long to answer. Try again in a moment.',
  AddonProblem.notAddon => "That link didn't open an addon. Copy the addon's install link again and paste it here.",
  AddonProblem.refused => 'This addon turned Lumen away. Open its settings page and check your setup there.',
  AddonProblem.badReply => 'This addon sent something Lumen could not read. Try again later.',
  AddonProblem.needsSetup => "This addon needs setting up first. Open its settings page, finish there, then paste the link it gives you.",
  AddonProblem.noCatalogKey => 'Lumen Catalog needs a TMDB key, and this copy of Lumen has none. Add your own under Settings, Movie details, then try again.',
};

/// One quiet line under a grid of titles when its next page didn't come, with
/// Try again beside it. The titles above stay.
String addonMoreFailure(AddonProblem p) => switch (p) {
  AddonProblem.unreachable => "More titles couldn't load. Check the internet connection.",
  AddonProblem.timeout => 'More titles took too long to come.',
  AddonProblem.refused => 'This addon turned Lumen away before more titles came.',
  _ => "More titles couldn't load from this addon.",
};

/// A Movies & Shows stream that would not open. The engine never says why in
/// words safe to show, and its text can hold the link with the debrid key.
const watchStreamFailedTitle = "This stream didn't open";
const watchStreamFailedText = "Its server didn't send the video. The file may have been removed from your debrid service, or the server is busy. Another stream usually works.";

/// Said over the picture while the next stream in the list takes over.
const watchTryingNext = "That stream didn't open, so Vesper is trying the next one";

/// While Previous episode finds that episode's stream.
const watchOpeningPrevious = 'Opening the previous episode';

// Why a Movies & Shows download stopped. ADR 0019.
const downloadNoStream = 'No ready stream was found for this. Open its streams, right-click one marked ready, and download that.';
const downloadNotReady = 'This stream is not ready on your debrid service yet, so it can\'t download. Pick one marked ready.';
const downloadNoSpace = 'There is not enough free space on that drive. Free some up, or choose another folder in Movies & Shows settings.';
const downloadDropped = 'The connection kept dropping. Press Retry to carry on from where it stopped.';
const downloadRefused = 'Your debrid service stopped giving this file. Press Retry to find it again.';
const downloadCantWrite = 'Lumen could not write to the download folder. Check it still exists, or choose another in Movies & Shows settings.';
