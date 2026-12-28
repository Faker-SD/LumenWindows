# 0022: Problem reports by themselves, on the owner's account only

Accepted, 2026-12-28, at the owner's request ("literally on mine"): when something goes wrong, his devices send the problem report without him pressing Send report.

## Decision

- Only with the owner's own Lumen account signed in (`ownerAccount`), and only while its switch (Settings, Support, Send reports by itself) is on, as it is until he turns it off. On any other account nothing is sent by itself, nothing is kept for it, and the switch isn't shown. Rule 9 stays as it is for everyone else.
- What counts: an error of Lumen's own in the log, a film, channel or game none of whose sources opened, or one that stopped to load five times or half a minute. No internet, or a server that didn't answer, does not count as an error.
- Looked for every five minutes, never while something plays. The same problem once a day, four reports a day on each device; what is left goes the next day.
- The report is the same as Send report's, cleaned the same way, by the same server, on the same public page. Its title begins "by itself".
- `lib/core/auto_report.dart` is one file, here and in the phone's `mobile/lib`: change them together. The TV's is `AutoReport.java`. `engine.dart` is not touched.

## Consequences

A crash of the whole program, or a freeze, leaves nothing to tell of on the PC and the phone; only the TV has Android's own record of it. An error nobody waited for is now in the PC's log too, as its kind and where it was, never its words.
