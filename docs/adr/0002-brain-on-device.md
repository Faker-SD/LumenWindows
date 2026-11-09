# ADR 0002: The brain runs on the device

**Status:** accepted, 2026-10-31

**Context:** Finding where a game is on means combining channel names, guide data and broadcast schedules. An AI service could do this, but it would send viewing data off the device, add cost and add delay to every search.

**Decision:** The brain is deterministic local code: a team dictionary, network aliases, evidence scoring and local corrections. It explains every result.

**Consequences:** It is fast, private, free and testable, and it works offline apart from schedules. It only knows what its data covers, so teams and networks need upkeep. Unusual channel names can be missed, which is why corrections exist.
