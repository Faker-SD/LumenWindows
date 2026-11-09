# ADR 0001: Vesper is an original work

**Status:** accepted, 2026-10-31

**Context:** The project began as an attempt to recreate Theia, a commercial player whose terms ban reverse engineering. An earlier repo holds a schema, routes and module layout recovered from its binary, and the owner's permission could not be confirmed.

**Decision:** Vesper starts in a new repo with its own database, screens and visual style. Only generic parsers for public formats (M3U, XMLTV, the Xtream API) came across. Owner-provided screenshots are used as a reference for features, not for copying the design.

**Consequences:** Vesper may share common IPTV patterns such as a guide grid and score cards, but not Theia's code, assets, name, logo or exact design. The earlier repo stays private and is never merged here.
