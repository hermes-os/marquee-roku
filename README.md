# Marquee for Roku

Standalone Roku channel that plays the Tape Machine library straight off the
TV's USB drive. No server, no Pi, no network dependency: the TV reads
`ext2:/Tape-Machine/MOVIES` and `TV/` directly.

This is the USB-native sibling of the Marquee desktop/Pi builds and of
`marquee-streaming/clients/marquee-roku` (which targets the future streaming
backend). Catalog identity is separate from file paths, per Marquee product
direction.

## What it does

- Scans the drive into a catalog (614 movies / 24 series at first build),
  cached in `cachefs:` — cold boot renders from cache instantly, a background
  rescan publishes only when the library signature changes.
- Home: Continue Watching (movies + episodes, most recent first), Shows row,
  genre rows from the MOVIES folder structure. Poster art loads from the
  drive's `poster.jpg` files; series views use `fanart.jpg` backdrops.
- Play Something: movie-only random pick, preferring unwatched.
- Shows drill down: series -> season rows -> episode detail.
- Detail overlay: Resume from h:mm:ss / Play from beginning / Mark
  watched-unwatched.
- Watch state in the Roku registry (position saved every 10s of playback,
  watched on finish, pruned to the most recent 400 items).
- Sidecar `.srt` subtitles offered to the player when present.
- Continuous play for shows: an episode finishing rolls straight into the
  next one (season boundaries included); the last episode returns to browse.
- Search (keyboard dialog) across movie titles, show names, and episode
  titles, with results in rows. Respects kids mode.
- Kids profile: a registry-persisted mode that limits the lineup to the
  Family genre and a named allowlist of kid-safe series. Toggled by the
  Kids / Exit Kids tiles; survives app restarts; gates search, Continue
  Watching, Play Something, and direct lookups so stale cards can't leak
  adult titles.
- Missing drive shows "drive not found" and keeps the catalog; it never
  treats an unplugged source as an empty library.

## Episode filename forms recognized

`SxxEyy`, `Sxx Eyy`, and `NxNN` (e.g. `1x07`), case-insensitive.

## Branding

Official Marquee theme colors from the desktop build's `Theme.qml`
(#0d0b1a background, #7b5ea7 focus purple, #d4af5c-#c9a84c gold gradient,
#f5f0eb/#9b8fb0 text). The film-reel logo (`Marqueelogo.PNG`) is composited
into the app icon, splash, and header wordmark by `tools/` at asset-build
time; utility tiles (Search, Play Something, Kids) are generated in the same
palette. Regenerate with the PIL block in the repo history if the logo
changes.

## Dev loop

    python3 tools/rokudev.py push        # zip + sideload + launch
    python3 tools/rokudev.py shot o.jpg  # screenshot of running channel
    python3 tools/rokudev.py console 10  # tail the BrightScript console
    python3 tools/rokudev.py key Down Select
    python3 tools/rokudev.py free        # is the TV safe to grab?

TV IP comes from `ROKU_IP` (default the living-room Hisense). The dev
password is read from `~/.hermes/profiles/cal/state/roku-dev.pass`; it is
never in the repo.

## Known limits

- Direct-play only: codecs the TV chip can't decode (old DivX/XviD AVIs,
  some DTS audio) will show a "file would not play" message. Remux those on
  the Tape Machine side.
- Dev-mode sideloads survive reboots but expire if the TV loses dev mode;
  re-push with the tool.
- One sideloaded channel per TV is a platform limit.

## BrightScript pitfalls learned here (do not relearn)

- `pos` is a reserved builtin; never use it as a variable name.
- A for-each variable named `m` shadows the component context and fails
  compile with a misleading "must be dynamic" error.
- RowList requires `itemSize` or it renders nothing at all.
- SGDEX-style `<Font>` children inside `<Label>`/`<LabelList>` markup crash
  scene creation on OS 15 ("Failed to create roSGNode with type Font");
  set fonts from BrightScript (`label.font = "font:MediumSystemFont"`).
- `ReadAsciiFile` on a missing file logs an ERROR line; check
  `roFileSystem.Exists` first to keep the console clean.
