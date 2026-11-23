# Marquee for Roku

Sideloaded Roku channel that plays the Tape Machine library (movies and TV)
from the iMac's media server over the home network: the same DLNA server Roku
Media Player streams from, read the way Marquee reads its folders. Nobody types
an address; the channel finds the server by itself.

This is the network sibling of the Marquee desktop/Pi builds and of
`marquee-streaming/clients/marquee-roku` (which targets the future streaming
backend). Catalog identity is separate from file paths and from the server,
per Marquee product direction.

## What it does

- Finds the media servers on the network (SSDP), reads each one's library and
  shows the largest. It remembers that server (by its UPnP UDN, so a new DHCP
  address is found again) and keeps it unless a larger library appears. If it
  cannot be reached, a smaller server (the Air's "Movie Night") never stands
  in for it.
- Reads the library from the server's folder view, wherever `MOVIES/` and
  `TV/` sit below its media folder (Tape-Machine itself or a folder above it).
  Every Browse reply is paged; a folder of any size comes back whole, each
  title once.
- The catalog is cached in `cachefs:`. A cold start shows it at once; the scan
  runs on a Task thread and publishes only when the library changed. A scan
  that does not finish publishes nothing.
- The iMac off or unreachable is not an empty library: the cached catalog and
  watch progress stay, the header says "Can't reach the iMac's library", and
  the channel keeps trying (every 20 s; at once when a video fails to load).
- Home: a pinned unlabeled utility row (Search, Play Something, Kids/Exit
  Kids) at row zero in every mode, then Continue Watching (movies + episodes,
  most recent first), Shows, and genre rows from the MOVIES folder structure.
- Art comes from the library's own files: `poster.jpg` on cards,
  `fanart.jpg` on wide cards and series backdrops. Episode cards are wide
  (348x196) and prefer the episode's own `<episode>.jpg` (full size, not
  the server's 160 px album-art copy), then the show's fanart, then its
  poster.
- Play Something: movie-only random pick, preferring unwatched.
- Shows drill down: series -> season rows -> episode detail.
- Detail overlay: Resume from h:mm:ss / Play from beginning / Mark
  watched-unwatched.
- Watch state in the Roku registry (position saved every 10s of playback,
  watched on finish). The section is kept under 11,000 bytes of the channel's
  ~16 KB by dropping the least recently touched entries, so a 1,000+ episode
  library can never fill it.
- Watch progress from the USB build is carried over: it is re-keyed once to
  the path-free ids, using the USB build's catalog cache.
- Subtitles: the `.srt` the server offers with a video is given to the player.
- Continuous play for shows: an episode finishing rolls straight into the
  next one (season boundaries included); the last episode returns to browse.
- Search (keyboard dialog) across movie titles, show names, and episode
  titles, with results in rows. Respects kids mode.
- Kids profile: a registry-persisted mode that limits the lineup to the
  Family genre and a named allowlist of kid-safe series. Toggled by the
  Kids / Exit Kids tiles; survives app restarts; gates search, Continue
  Watching, Play Something, and direct lookups so stale cards can't leak
  adult titles.

## The library on the server

    <media folder>/.../MOVIES/<Genre>/<Title (Year)>/<Title (Year)>.mp4|.mkv
                                                     poster.jpg  fanart.jpg
                                                     <Title (Year)>.srt
    <media folder>/.../TV/<Show>/poster.jpg  fanart.jpg
                       TV/<Show>/Season N/<episode>.mkv  <episode>.jpg  <episode>.srt

- Movie title and year come from the folder name, the genre from its parent.
  When a folder holds several videos the largest is the movie (a trailer
  beside it never wins).
- Season folders are `Season N` (any case); other folders (Specials) are
  skipped. Episode numbers come from the file name: `SxxEyy`, `Sxx Eyy` or
  `NxNN` (e.g. `1x07`), case-insensitive; for a file whose title tag hides its
  name, from the numbers the server reports. Episode titles are cleaned of the
  show name, the episode token and release junk (`720p`, `WEB-DL`, `x264`...).
- Identity: a movie is its folder name, an episode is show folder + season +
  episode, a show is its folder. Moving the library, renaming the video file,
  or the server changing address keeps watch progress.

What the server must do (minidlna, as Ops runs it): index all media types
(`media_dir` without a `V,` filter) so `poster.jpg`/`fanart.jpg` are listed,
and keep the default `root_container=.`. minidlna serves a video's subtitles
only from `<video name>.srt`; the drive's sidecars are `<video name>.en.srt`.
Run `sh tools/link-subtitles.sh <Tape-Machine folder>` on the iMac once (and
after adding titles): it links the English (or only) sidecar to the name
minidlna serves. `tools/generate-episode-thumbs.sh` makes missing episode
thumbnails.

## Gate

    sh tools/gate.sh

1. Every BrightScript file, the channel's and the test driver's, compiles and
   lints clean (`brighterscript` + `bslint`, warnings fail too).
2. `pytest tests/`: the channel's own catalog code (`components/Dlna.brs`,
   `Library.brs`, `WatchState.brs`, `CatalogTask.brs`) runs under `brs-cli`
   (brs-node) against real minidlna servers serving generated fixture
   libraries laid out like the drive: SSDP discovery, device descriptions,
   paged Browse of a 600-movie genre and a 200-episode season (also through a
   proxy that overlaps pages, caps them, stalls, dies or hangs), XML escaping
   both ways, layout to catalog, sidecars, identity, server choice, cold
   start and publish-on-change, USB watch-state migration, the registry
   budget, and `tools/link-subtitles.sh`. Last, the zip `tools/rokudev.py`
   sideloads boots in brs-cli's SceneGraph simulator, finds the servers,
   publishes, and plays an episode picked with remote keys over ECP.

The tests multicast SSDP and run media servers, so the gate runs pytest in a
private user+network namespace (`unshare -rn`); nothing reaches the real
network, and `tests/conftest.py` refuses to run outside one. Needs node/npm
(`npm ci` runs on first use), python3 with pytest, `minidlna`, `ffmpeg`,
`iproute2` and `util-linux` (on Arch: `pacman -S minidlna ffmpeg`). About
five minutes.

## Branding

Official Marquee theme colors from the desktop build's `Theme.qml`
(#0d0b1a background, #7b5ea7 focus purple, #d4af5c-#c9a84c gold gradient,
#f5f0eb/#9b8fb0 text). The film-reel logo (`Marqueelogo.PNG`) is composited
into the app icon, splash, and header wordmark by `tools/gen_assets.py`;
utility tiles (Search, Play Something, Kids) are generated in the same
palette. The header shows the gold MARQUEE wordmark only.

## Dev loop

    python3 tools/rokudev.py push        # zip + sideload + launch
    python3 tools/rokudev.py shot o.jpg  # screenshot of running channel
    python3 tools/rokudev.py console 10  # tail the BrightScript console
    python3 tools/rokudev.py key Down Select
    python3 tools/rokudev.py free        # is the TV safe to grab?

TV IP comes from `ROKU_IP` (default the living-room Hisense). The dev
password is read from `~/.hermes/profiles/cal/state/roku-dev.pass`; it is
never in the repo. The console shows `CATALOG:` lines for each server found
and scanned.

## Known limits

- Direct-play only: codecs the TV chip can't decode (old DivX/XviD AVIs,
  some DTS audio) will show a "file would not play" message. Remux those on
  the Tape Machine side.
- A server still indexing (minidlna's first scan) shows part of the library;
  the channel looks again two minutes after any change until it settles.
- Dev-mode sideloads survive reboots but expire if the TV loses dev mode;
  re-push with the tool.
- One sideloaded channel per TV is a platform limit.

## BrightScript pitfalls learned here (do not relearn)

- `pos` is a reserved builtin; never use it as a variable name.
- `run` is reserved too (bsc refuses it as a function name).
- A for-each variable named `m` shadows the component context and fails
  compile with a misleading "must be dynamic" error.
- RowList requires `itemSize` or it renders nothing at all.
- SGDEX-style `<Font>` children inside `<Label>`/`<LabelList>` markup crash
  scene creation on OS 15 ("Failed to create roSGNode with type Font");
  set fonts from BrightScript (`label.font = "font:MediumSystemFont"`).
- `ReadAsciiFile` on a missing file logs an ERROR line; check
  `roFileSystem.Exists` first to keep the console clean.
- `aa.someKey = x` stores the key lower-cased (`somekey`); use an AA literal
  or `aa["someKey"]` when the case matters (JSON for the tests).
- brs-node keeps registry sections in one flat map: a section whose name
  starts with another's (`marquee` / `marqueeserver`) leaks keys into it under
  the simulator. Keep section names prefix-free.
