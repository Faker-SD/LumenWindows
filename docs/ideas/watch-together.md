# Idea: watch together with a creator

Notes from a chat on 2026-11-06. Not planned work. This is a separate product idea, not part of Vesper.

## The idea

A creator goes live with their camera and voice, reacting to a movie, a show or a game. Viewers watch the same title on their own paid streaming accounts, and the app keeps every viewer's player in time with the creator. Only the creator's face, voice and the timeline are sent. The movie itself never passes through the app.

## Does it exist

- Scener came closest: creator "theaters" with a camera beside each viewer's own Netflix. Not sure it still runs that way.
- Teleparty, Kast and Rave sync friends on their own accounts.
- Twitch has had Watch Parties for Prime Video. Many streamers do a "press play on the countdown" reaction by hand.
- Streaming a movie itself on Twitch breaks the rules and copyright, and gets channels banned.

## Is it legal

- Syncing only a time code, with everyone on their own legal subscription, is generally fine. That is the Teleparty model.
- The creator's face and voice are their own. Showing movie frames is not allowed.
- Syncing to IPTV or debrid copies is the risky case: a service that coordinates it could be accused of helping infringement.
- Breaking a service's copy protection is illegal (DMCA). Never do that.
- Putting a service's website inside another app, or automating it, usually breaks the service's terms. Not a crime, but they can block the app.
- Get a lawyer to read each service's terms before building. This is general understanding, not legal advice.

## How it could be built

- One desktop app, no browser extension needed, if the app contains a properly licensed browser view. Services only play their protected video in licensed software.
- Vesper's current stack cannot do this. The usual route is Electron with castLabs' licensed version (castLabs licenses this copy protection to apps). Check its current price and terms.
- The person signs in to each service's own website inside the app. The app presses play, pause and jump to the creator's time.
- The creator sits in a movable or picture-in-picture window beside it.
- Live games: line people up with a small "match the creator" offset slider, or a shared moment like kickoff.
- Needs accounts, a sync server, and a live video service for the creator's camera (for example LiveKit, Mux or Cloudflare), which costs more as audiences grow.

## Limits and risks

- Some services cap browser quality at 720p or 1080p.
- Phones and TV apps mostly can't be steered from outside. A computer first.
- Each service needs its own connector, which breaks when the site changes.
- The biggest risk is services blocking the app, not the law. The safest long-term path is a partnership with one service.
