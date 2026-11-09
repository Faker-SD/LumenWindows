# ADR 0010: a separate shell for TV

## Status

Accepted, 2026-11-01. Laid out by Claude from the owner's brief. The brief is in [the TV design](../superpowers/specs/2026-11-01-tv-design.md).

## Context

The owner wants TV to feel its own: no side panel, sections you click into, clean like Apple, and much better than MTIVI. The Live list and Guide stay. Apps must run on cheap Android TV boxes.

## Decision

The same screens run on both, under a different shell. `TvShell` puts a bar of places across the top, and Home gains a row of big sections. The bar changes page on OK rather than as focus passes, so crossing it loads nothing on a slow box. Everything for the remote stays in `lib/ui/tv.dart`.

Voice uses no new dependency: a small piece of Android code asks the system's speech screen first, which needs no microphone permission, and falls back to the speech service.

Video stays on mpv's normal output by default, because that is what other mpv players use on real devices. `mediacodec_embed` is offered as Direct to screen in Settings. It uses less power, but has no fallback and could not be proven on an emulator.

## Consequences

A screen fix reaches both. A TV page has to fit a desktop layout scaled to a fixed canvas, so a few places need a TV branch, such as the Guide's toolbar. Anything built from a bare gesture can't be reached by remote until it is wrapped in `Press0`.

Choosing the default video output again should wait for a real box.
