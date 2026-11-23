# Marquee for Roku

Standalone Roku channel that plays the Tape Machine library straight off the
TV's USB drive. No server, no Pi, no network dependency: the TV reads
`ext2:/Tape-Machine/MOVIES` and `TV/` directly.

This is the USB-native sibling of the Marquee desktop/Pi builds and of
`marquee-streaming/clients/marquee-roku` (which targets the future streaming
backend). Catalog identity is separate from file paths, per Marquee product
direction.

## What it does

The channel follows the Marquee desktop app (Linux v3, `marquee` repo, `main`
branch): its rules are ported one for one and its CHANGELOG explains each.

- Scans the drive into a catalog (614 movies / 24 series at first build),
  cached in `cachefs:` — cold boot renders from cache instantly, a background
  rescan publishes only when the library signature changes.
- Profiles: "Who's watching?" at launch, each profile with its own watch
  history and rows. A Kids profile sees only titles rated for kids and family
  (the TMDB US certification decides, else the genres) on every path: rows,
  hero, search, Play Something, Continue Watching, next episode, direct
  lookups.
- Home: the hero carousel, Continue Watching, Recently Watched, Play
  Something, Because You Watched, Hidden Gems, Short Tonight, the seasonal
  rows, Recently Added, Holiday Movies, decades and All Movies. Movies and TV
  Shows have genre rows. Search covers movies, shows and episodes.
- The pinned utility row (Search, Play Something, Home, Movies, TV Shows, the
  profile switch) is row zero on every browse screen.
- TMDB facts (overview, cast, director, rating, certification, runtime,
  collection, keywords) fetched in the background and cached on the TV;
  browsing never waits for the network. Local `poster.jpg` and `fanart.jpg`
  win over TMDB art.
- Details page for movies and episodes, a show page with a row per season,
  More Like This on both.
- Player with the desktop's keys: Left 10 s back, Right 30 s on, hold to
  scrub, rewind and fast-forward latch a scrub, `*` for audio and subtitles,
  next-episode card and "Still watching?".
- Watch state per profile in the registry: watched at 90% or in the last
  5 minutes, a resume point from 120 s on titles of 5 minutes or more.
- Sidecar `.srt` subtitles offered to the player when present.
- Missing drive shows "drive not found" and keeps the catalog; it never
  treats an unplugged source as an empty library.

## Code layout

- `components/lib/` holds the rules as plain BrightScript with no
  SceneGraph in them: text and browse order, content policy, library,
  watch state, rows, taste, similarity, hero, search, player rules, the TMDB
  matcher, profiles. Clock, registry and network come in as arguments, so the
  rules run under the `brs` interpreter in tests.
- `components/LibraryTask` builds the library and every row off the render
  thread and keeps what depends only on the library and the watched set, so a
  progress save rebuilds nothing. `components/MetadataTask` fetches TMDB
  facts one title at a time and caches them. `components/CatalogTask` scans
  the drive.
- `components/scene/` holds the screens: `Scene.brs` (shell, view stack,
  remote), `Browse.brs`, `Details.brs`, `PlayerUi.brs`, `ProfilesUi.brs`.

## Checks

    npm install      # brighterscript and the brs interpreter
    npm run check    # bsc lint of every file, then the rule tests

`tools/test.sh` runs `tests/brs` under `brs` with a heap cap; the row tests
build a generated library of 650 movies and 12 shows. Thresholds are pinned
through an injected clock.

## TMDB key

The key is never in the repository. `rokudev.py push` reads it on the host
from `MARQUEE_TMDB_API_KEY` or `--tmdb-key-file PATH` and writes it only
into the sideload zip (`config/tmdb.key`). Without it the channel browses on
local facts alone. Nothing logs the key or a request URL.

## Episode filename forms recognized

`SxxEyy`, `Sxx Eyy`, and `NxNN` (e.g. `1x07`), case-insensitive.

## Branding

Official Marquee theme colors from the desktop build's `Theme.qml`
(#0d0b1a background, #7b5ea7 focus purple, #d4af5c-#c9a84c gold gradient,
#f5f0eb/#9b8fb0 text). The film-reel logo (`Marqueelogo.PNG`) is composited
into the app icon, splash, and header wordmark by `tools/` at asset-build
time; utility and profile tiles are generated in the same palette by
`tools/gen_assets.py` (`--tiles` redraws only the tiles, with no logo
needed).

## Dev loop

    python3 tools/rokudev.py push        # zip + sideload + launch
    MARQUEE_TMDB_API_KEY=... python3 tools/rokudev.py push   # with TMDB facts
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
