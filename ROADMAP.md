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

## Configuration settings, remote streaming, and Google / Android TV

Decided (Hermes, 2026-12-14):

- Add configuration settings to the Roku channel.
- Add settings for streaming from Tailscale or other non-local media servers
  (alongside local LAN auto-discovery, extending the 2026-11-22 LAN-only
  default so zero-config SSDP stays default at home while remote servers can be
  configured).
- Adapt a Google TV / Android TV version of Marquee (`hermes/marquee-android-tv`)
  with the same ten-foot rules, profiles, playback, and local + Tailscale/remote
  server settings.

Suggested (Foreman):

- Roku Settings screen (reachable from a Settings tile in the pinned row-zero
  utility row): server source mode (`Automatic LAN DLNA` default, `Custom
  Media Server` for Tailscale subnet-routed IPs or HTTPS tunnel URLs pointing
  at `tape-machined` / Marquee Media API `/api/v1/...` or remote DLNA, plus
  saved server switching), 6-digit pairing code login so nobody types long
  tokens on a TV remote, live connection test and diagnostics, playback options
  (default subtitle mode, audio track / passthrough preference), and catalog
  cache refresh without clearing watch progress.
- Roku OS cannot run an on-device Tailscale VPN client, so Settings supports
  both a Tailscale subnet-router LAN/100.x address and an authenticated HTTPS
  tunnel URL; the Google TV / Android TV sibling (`hermes/marquee-android-tv`)
  also runs natively alongside the official Tailscale Android TV app on the
  same TV.
- Risk: entering URLs on a remote is slow and remote tunnels drop. Answer:
  support 6-digit pairing codes, keep SSDP automatic by default, and preserve
  the `cachefs:` catalog and registry watch progress whenever a remote server
  is unreachable.
