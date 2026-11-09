// Spotting an address that only answers on a private network. This is a guess
// made from the text of the address, so it only ever changes the wording of a
// failure: a private address that answers just works, because a tuner lives on
// one. Vesper has no VPN settings and names no VPN.

/// What to tell someone when a private address does not answer.
const privateAddressHelp = 'This address looks like it is on a private network or VPN. Connect to that network first, then try again.';

const _privateEndings = ['.local', '.localdomain', '.internal', '.intranet', '.lan', '.home', '.home.arpa', '.corp', '.private', '.priv', '.vpn', '.ts.net'];

String? _hostOf(String address) {
  final text = address.trim();
  if (text.isEmpty || text.contains(r'\')) return null;
  final scheme = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*)://').firstMatch(text)?[1]?.toLowerCase();
  if (scheme != null && scheme != 'http' && scheme != 'https') return null;
  final host = Uri.tryParse(scheme == null ? 'http://$text' : text)?.host;
  if (host == null || host.isEmpty) return null;
  return host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
}

bool _privateV4(List<int> a) {
  if (a[0] == 10) return true; // 10.0.0.0/8
  if (a[0] == 172 && a[1] >= 16 && a[1] <= 31) return true; // 172.16.0.0/12
  if (a[0] == 192 && a[1] == 168) return true; // 192.168.0.0/16
  if (a[0] == 100 && a[1] >= 64 && a[1] <= 127) return true; // 100.64.0.0/10
  return a[0] == 169 && a[1] == 254; // link-local
}

List<int>? _v4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  final out = parts.map(int.tryParse).toList();
  return out.every((n) => n != null && n >= 0 && n <= 255) ? out.cast<int>() : null;
}

bool _privateV6(String host) {
  final first = int.tryParse(host.split(':').first, radix: 16);
  if (first == null) return false;
  return (first & 0xFE00) == 0xFC00 || (first & 0xFFC0) == 0xFE80; // unique local, link-local
}

/// True when a link, server address or bare host looks reachable only from a
/// private network: RFC 1918 and shared ranges, link-local, and names that do
/// not exist on the public internet. Local files and this device itself are not
/// private networks, and neither is anything that cannot be read as an address.
bool looksPrivateAddress(String? address) {
  if (address == null) return false;
  final host = _hostOf(address);
  if (host == null || host == 'localhost' || host.startsWith('127.') || host == '::1') return false;
  if (host.contains(':')) return _privateV6(host);
  final v4 = _v4(host);
  if (v4 != null) return _privateV4(v4);
  if (!host.contains('.')) return true;
  return _privateEndings.any(host.endsWith);
}
