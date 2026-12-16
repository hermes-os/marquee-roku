# Marquee for Roku: roadmap

Hermes's design calls for this channel. Cards paste the parts they build.

## Library source

Decided (Hermes, 2026-11-22):

- The channel streams the library from the iMac over the home network, "the
  same way ops has the roku media app streaming stuff now" (Ops's DLNA
  server, the one Roku Media Player plays from). The Backup Plus drive, with
  the whole movie and TV catalog, moves to the iMac for this.
- Marquee should handle the movie pictures and the folder layout better than
  Roku Media Player does.

## Features

Decided (Hermes, 2026-11-22):

- The Roku channel gets the features of the Marquee desktop app (the Linux
  v3 app, `hermes/marquee`).

- Interactive films (Hermes, 2026-11-23): Black Mirror: Bandersnatch plays as
  a choose-your-path film, the way Netflix runs it, on the TV and in the
  desktop app. The library holds the 5:12:14 all-segments cut; the fan-made
  Netflix segment and choice map (MIT, mohetios/BandersnatchInteractive)
  drives the choices.

Suggested (Foreman; open until Hermes decides):

- Profiles as on the desktop (each person keeps their own watch history, a
  Kids profile sees only what Kids may see) in place of the Kids on/off tile.
  The tile in the pinned top row becomes the profile switch.

## Google / Android TV

Decided (Hermes, 2026-12-14):

- Adapt a Google TV / Android TV version of Marquee (`hermes/marquee-android-tv`)
  with the same ten-foot rules, profiles, playback, and local + Tailscale/remote
  server settings.

Suggested (Foreman):

- The Google TV / Android TV version (`hermes/marquee-android-tv`) runs
  natively alongside the official Tailscale Android TV app on the same TV.
