# ADR 0009: no VPN features

## Status

Accepted, 2026-11-01. The owner's decision.

## Context

Some sources only answer from a private network. Other players offer VPN settings. The owner's position: "we don't recommend or give out vpn".

## Decision

Vesper has no VPN settings, routing, names or recommendations. When nothing answers at an address that looks private, Vesper says to connect to that network first (`sources/private_address.dart`). When a provider's reply says it blocks VPNs, the error says so, because rule 8 asks for the specific reason. That is the whole of it. A private address that answers just works.

## Consequences

Vesper stays out of a market it has no reason to be in. Buffering caused by a user's own VPN can only be measured, not fixed, which is why the log records arrival speed against what the video needs.

Changing this is Tier 3.
