# ADR 0005: adding an account from a phone

**Status:** accepted, 2026-10-31

**Context:** Typing a server, username and password with a TV remote is slow. The owner wants a QR code that lets a phone send the account to the app, with no domain, server or user accounts.

**Decision:** While the pairing screen is open, the app serves one page on the local network. The QR code carries a one-time token and, after the `#`, a key that never leaves the phone. The page encrypts the form with ChaCha20 and HMAC-SHA256, because plain http pages have no `crypto.subtle`. The app shows what arrived and the user presses Add, then it takes the same path as the form, so the password still goes to the OS keystore. The `qr` package from pub.dev draws the code. It is small, pure Dart and joins the locked stack with the owner's approval.

**Consequences:** Nothing leaves the local network, so no outside service is added. The phone and app must share a network. The page is served over plain http, so this defeats anyone passively listening on the Wi-Fi, but not someone able to tamper with traffic there. The Add step stops a silent add. Windows shows a firewall prompt the first time the app listens.
