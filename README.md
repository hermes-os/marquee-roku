# Marquee for Roku

Sideloaded Roku channel that plays the Tape Machine library (movies and TV)
from the iMac's media server over the home network: the same DLNA server Roku
Media Player streams from, read the way Marquee reads its folders. At home
nobody types an address; the channel finds the server by itself. Away from
home, Settings names a server instead: Tape Machine or Marquee's own media
server (`/api/v1`) at a Tailscale address or behind an HTTPS tunnel, or a DLNA
server by its address, paired with a 6-digit code.

This is the network sibling of the Marquee desktop/Pi builds and of
`marquee-streaming/clients/marquee-roku` (which targets the future streaming
backend). Catalog identity is separate from file paths and from the server,
per Marquee product direction.

## What it does

The channel follows the Marquee desktop app (Linux v3, `marquee` repo, `main`
branch): its rules are ported one for one and its CHANGELOG explains each.

The library:

- Automatic (the default): finds the media servers on the network (SSDP),
  reads each one's library and shows the largest. It remembers that server
  (by its UPnP UDN, so a new DHCP address is found again) and keeps it unless
  a larger library appears. If it cannot be reached, a smaller server (the
  Air's "Movie Night") never stands in for it.
- Or the server Settings names (below): a `/api/v1` server, whose catalog
  comes whole the first time and then as "what changed since" (its cursor),
  or a DLNA server by its address.
- Reads the library from the server's folder view, wherever `MOVIES/` and
  `TV/` sit below its media folder (Tape-Machine itself or a folder above it).
  Every Browse reply is paged; a folder of any size comes back whole, each
  title once.
- The catalog is cached in `cachefs:`. A cold start shows it at once; the scan
  runs on a Task thread and publishes only when the library changed. A scan
  that does not finish publishes nothing.
- The iMac off or unreachable is not an empty library: the cached catalog and
  watch progress stay, the header says which server it cannot reach ("Can't
  reach the iMac's library", "Can't reach Tape Machine (100.101.102.103:8420)"),
  and the channel keeps trying (every 20 s; at once when a video fails to
  load or the settings change). A server that answers with part of its
  library offline, or with nothing, never replaces a fuller cached catalog;
  one that wants pairing says so in the header.

The screens:

- Profiles: "Who's watching?" once the library is here, each profile with its
  own watch history and rows. A Kids profile sees only titles rated for kids
  and family (the TMDB US certification decides, else the genres) on every
  path: rows, hero, search, Play Something, Continue Watching, next episode,
  direct lookups.
- Home: the hero carousel, Continue Watching, Recently Watched, Play
  Something, Because You Watched, Hidden Gems, Short Tonight, the seasonal
  rows, Recently Added, Holiday Movies, decades and All Movies. Movies and TV
  Shows have genre rows. Search covers movies, shows and episodes.
- The pinned utility row (Search, Play Something, Home, Movies, TV Shows,
  Settings, the profile switch) is row zero on every browse screen.
- Art comes from the library's own files first: `poster.jpg` on cards,
  `fanart.jpg` on wide cards and backdrops; TMDB art fills only what a folder
  lacks. Episode cards are wide and prefer the episode's own `<episode>.jpg`
  (full size, not the server's 160 px album-art copy), then the show's
  fanart, then its poster.
- TMDB facts (overview, cast, director, rating, certification, runtime,
  collection, keywords) fetched in the background and cached on the TV;
  browsing never waits for the network.
- Details page for movies and episodes, a show page with a row per season,
  More Like This on both.
- Player with the desktop's keys: Left 10 s back, Right 30 s on, hold to
  scrub, rewind and fast-forward latch a scrub, Up on the open controls (or
  `*`) for audio and subtitles, next-episode card and "Still watching?".
  Subtitles: the `.srt` the server offers with a video.
- Watch state per profile in the registry: watched at 90% or in the last
  5 minutes, a resume point from 120 s on titles of 5 minutes or more. All
  profiles together stay within 11,000 bytes of the channel's ~16 KB
  (watched episodes fold into per-season bitmaps; past that, year-old resume
  points go first, then whatever was played longest ago). A record that
  cannot be read is skipped; the rest stay. With a `/api/v1` server each
  profile also syncs with the server's profile of the same name: the newer
  record wins. Mark unwatched keeps a cleared record with its time, so the
  server's older watched mark cannot bring it back and the server learns of
  it. A profile sends only titles it may see.
- Watch progress from the USB build carries over: CatalogTask re-keys it to
  the path-free ids (from the USB build's catalog cache, then from every
  scan) before it publishes a catalog, and the scene then moves it into the
  first adult profile. A TV left in Kids mode starts on the Kids profile.
- Black Mirror: Bandersnatch plays as a choose-your-path film, the way
  Netflix runs it (below).

## Settings

The Settings tile in the top row opens Settings on every browse screen; while
the channel has no library yet (a TV away from home, a server not set up), `*`
opens it from the waiting screen. A Kids profile sees the source and the
connection test only.

- Library: Automatic (the home network's DLNA server, as above), or a saved
  server (up to four; the newest first). Add one by its address:
  - Tailscale: `http://100.x.y.z:8420`. Roku OS cannot run a Tailscale
    client, so the TV reaches the tailnet through a Tailscale subnet router on
    its own network (the address may then be the server's LAN address too).
  - An HTTPS tunnel or reverse proxy: `https://marquee.example.com` (a path
    prefix such as `/marquee` is kept; a pasted `.../api/v1/...` is trimmed).
  - A DLNA server by its address: `http://192.168.1.20:8200` (minidlna's
    `/rootDesc.xml` is assumed) or its description's own address.
  The channel tells a `/api/v1` server from a DLNA one by asking.
- Pair with a code: Marquee's server shows a 6-digit code on its console (or
  on an already-paired phone) when the TV asks; on Tape Machine the owner
  makes a code for the TV in its app. The TV trades the code for its device
  token. A new server that wants pairing goes straight to the code.
- Enter a device token: the fallback, typed once into a masked field.
- Test connection: reachable or not and in how long, which server (Tape
  Machine or Marquee and its version, or a DLNA server's name), paired or not
  (and whether the token is Kids-only), and how many movies, shows and
  episodes it has.
- Subtitles when a title opens: As last set (the TV's own caption setting, as
  the track menu leaves it), On (when the title has subtitles) or Off.
- Audio: Original, or Stereo (the server converts) for TV speakers that cannot
  take DTS or surround. With Original, a file the TV cannot decode plays
  through the server's conversion by itself.
- Refresh catalog cache: reads the whole library again and the pictures anew.
  Watch progress is never touched.
- Forget this server: its address and token go; the library on screen and the
  progress stay.

Settings live in their own registry section (`mq-settings`), held to 2,000
bytes beside the watch state's 11,000 (older saved servers go first, never the
one in use). A value that cannot be read starts over from the defaults and
leaves the watch state alone.

### A `/api/v1` server

The contract is Marquee's `docs/MEDIA_API_V1.md`, spoken by Marquee's
`marquee-server` and Tape Machine's `tape-machined`; the channel reads both
(their health, scope, catalog and watch-state shapes differ a little;
`components/lib/Remote.brs` says where).

- Ids: every title keeps the channel's own path-free id (folder name for a
  movie, show folder + season + episode for an episode), so watch progress
  carries between the home DLNA server and the same library over Tailscale.
  Tape Machine reports the folders; for Marquee's server they are rebuilt
  from its title and year (see `issues.md`). The server's id stays beside it
  for its URLs and its watch state.
- The token goes only in the `Authorization` header and lives only in the
  registry. Nothing prints it, a ticket, or a URL with a query; the console
  shows `API: GET /catalog -> 200 ms= 230`.
- Pictures: a Poster node cannot carry a header to one host only, so
  `ArtTask` fetches each picture with the token into `tmp:` as cards ask for
  it (the newest first, three at a time, the last 250 kept; a card scrolled
  back to an older one gets it fetched again).
- Playing: `ServerTask` asks for a stream ticket (and the subtitles, saved to
  `tmp:`), and the player opens the ticket's URL, direct play for MP4 and MKV
  or the server's HLS for other containers and for Stereo. The console shows
  the URL with `ticket=[redacted]`.
- Kids: a Kids-scoped token gets only Kids titles from the server; on top, a
  title is as strict as the stricter of the channel's own rule and the
  server's maturity, so neither can let a title through to a Kids profile.

## Interactive films: Bandersnatch

The library holds Netflix's all-segments master of Black Mirror:
Bandersnatch (5:12:14, every segment of every path in one file). The channel
plays it from a map of the segments and choices, `data/bandersnatch.json`.

- Which film: a movie titled "Black Mirror Bandersnatch" (or "Black Mirror:
  Bandersnatch", or "Bandersnatch") from 2018 whose file is 18,734 s long,
  give or take 10 s. The length is the Video node's, so it is known a moment
  after the file opens; until then the film plays from where its story was
  left. The 93-minute single-path cut, and every other film, plays as a
  normal film.
- The choices show over the film from each choice point's display time to
  its hide time (6.7 to 44 s), with a bar that runs down. Left and Right move
  between them, OK picks; when the bar runs out the default stands. Most
  picks wait for the end of their segment; a pick on an ending's screen ("go
  back", "exit to credits") goes at once. The phone's code takes five digits
  from a row of 0 to 9.
- The story keeps Netflix's state (the `p_*` variables): the choices and the
  segments a segment group picks follow from it, as on Netflix. The engine
  (`components/lib/Story.brs`) follows the reference web player of the map's
  project; `tools/story_reference.js` runs that player under node, and the
  paths the rule tests pin are the ones it plays.
- At the end of a segment the master plays on when the next segment follows
  on it; otherwise the channel seeks there with `seekMode` "accurate", half a
  frame past the segment's start (all segments start on a 25 fps frame), a
  few frames before the segment's end, the picture black and the sound off
  until the new segment plays. Position reports come ten times a second and
  a timer makes the move between them.
- Left and Right seek inside the segment only, never past a choice point or
  a change of state; the controls show the segment's own time.
- Leaving, pausing, every segment and every 30 s save the story per profile
  (registry section `mq-story`, under 100 bytes each); Play comes back at
  that segment (at the start of the choice point, if it was left during
  one). The details page offers "Continue the story" and "Start over".
  Progress counts the time watched against 90 minutes; an ending's credits
  mark the film watched and forget the story, as Netflix does, and the
  credits' exit closes the player.

The map comes from github.com/mohetios/BandersnatchInteractive (MIT,
Copyright (c) 2019 Ali Zemani; `data/LICENSE.BandersnatchInteractive`).
`python3 tools/gen_story_map.py <checkout>` rebuilds it from that project's
`SegmentMap.js`, `bandersnatch.js` and `en.js`. minidlna serves media files
only, so the map ships inside the channel.

## Code layout

- `components/lib/` holds the rules as plain BrightScript with no
  SceneGraph in them: text and browse order, content policy, the title
  library (`Titles.brs`), watch state, rows, taste, similarity, hero, search,
  player rules, the TMDB matcher, profiles, the USB-era state
  (`Legacy.brs`), the interactive film's story engine (`Story.brs`),
  catalog identity (`Identity.brs`), the settings (`Settings.brs`) and the
  `/api/v1` catalog and watch state (`Remote.brs`).
  `CatalogUrls.brs` is the one place catalog paths become
  URLs. Clock, registry and network come in as arguments, so the rules run
  under brs-cli in tests.
- `components/CatalogTask` with `Dlna.brs`, `Library.brs` and `Api.brs`
  finds the server (or asks the one Settings names) and reads the library
  into the catalog. `components/ServerTask` does the rest of the network work
  the screens ask for (connection test, pairing, stream tickets, watch
  state), and `components/ArtTask` a `/api/v1` server's pictures; the render
  thread never waits on the network. `components/LibraryTask`
  builds the title library and every row off the render thread and keeps
  what depends only on the library and the watched set (the hero too), so a
  progress save rebuilds nothing. `components/MetadataTask` fetches TMDB
  facts one title at a time and caches them.
- `components/scene/` holds the screens: `Scene.brs` (shell, view stack,
  remote), `Browse.brs`, `Details.brs`, `PlayerUi.brs`, `ProfilesUi.brs`,
  `StoryUi.brs` (an interactive film in the player), `SettingsUi.brs`.
- `data/` holds the story map the channel ships.

## TMDB key

The key is never in the repository. `rokudev.py push` reads it on the host
from `MARQUEE_TMDB_API_KEY` or `--tmdb-key-file PATH` and writes it only
into the sideload zip (`config/tmdb.key`). Without it the channel browses on
local facts alone. Nothing logs the key or a request URL.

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

1. Every BrightScript file, the channel's, the test driver's and the rule
   tests', compiles and lints clean (`brighterscript` + `bslint`, warnings
   fail too).
2. `pytest tests/`. `test_rules.py` runs the rule tests (`tests/brs/rules`)
   over `components/lib` under `brs-cli`: every threshold of the player,
   watch, policy, row, hero, search, TMDB and profile rules is pinned through
   an injected clock, and the row rules run over a generated library of 650
   movies and 1,200 episodes. The story engine plays the shipped map: the
   all-defaults path from 1A and six hand-picked paths give the segments and
   endings the reference player gives, choices gated by the story's state,
   seeking, saving and resuming. The channel's own catalog code
   (`components/Dlna.brs`, `Library.brs`, `CatalogTask.brs`, with
   `components/lib`) runs under `brs-cli`
   (brs-node) against real minidlna servers serving generated fixture
   libraries laid out like the drive: SSDP discovery, device descriptions,
   paged Browse of a 600-movie genre and a 200-episode season (also through a
   proxy that overlaps pages, caps them, stalls, dies or hangs), XML escaping
   both ways, layout to catalog, sidecars, identity, server choice, cold
   start and publish-on-change, USB watch-state migration into the first
   profile, the registry budget, and `tools/link-subtitles.sh`.
   `test_remote.py` runs the same code against a stand-in `/api/v1` server
   (`tests/mock_api.py`, in Tape Machine's and Marquee's dialects, serving
   the iMac's fixture library at the Tailscale address 100.101.102.103):
   every title under the id the DLNA scan gives it, the cursor, an
   unreachable server keeping the cache, part of a library offline never
   shrinking it, a server still loading, pairing with a code (and a wrong
   one), an unpaired TV, a Kids token, the connection test, stream tickets
   with subtitles and ranges, watch state both ways (and through the TV's
   own path: catalog, library, Mark watched and unwatched, push and pull,
   with the stand-in refusing what the real servers refuse), a Kids profile
   sending only what it may see, a DLNA server by its address, Refresh,
   ArtTask's picture folder (`tests/brs/art_driver.brs`: an evicted picture
   fetched again, a cancelled download leaving nothing), and the settings
   and watch state each within their registry budget; no token in a URL or
   the console. Last, the zip
   `tools/rokudev.py` sideloads boots in brs-cli's SceneGraph simulator,
   finds the servers, publishes, and plays an episode picked with remote keys
   over ECP (profile picker, Home, TV Shows, the show page, Start Watching);
   then again with Settings naming the stand-in Tape Machine: Settings opens
   from the top row of Home and Movies, tests the connection and goes back,
   and the episode plays from a stream ticket.
   `test_story_player.py` runs the channel's scene code (a scene built from
   `MarqueeScene.xml` plus `tests/brs/story/StoryHarness.brs`) with a fake
   film clock on the Video node: Bandersnatch from 1A to the credits on
   every default with no frame of a wrong segment, picks with the remote,
   leaving, a pause, another profile and resuming, the phone's code, an
   ending's immediate jump, seeking, and the cut and other films playing as
   normal films.

The tests multicast SSDP and run media servers, so the gate runs pytest in a
private user+network namespace (`unshare -rn`); nothing reaches the real
network, and `tests/conftest.py` refuses to run outside one. Needs node/npm
(`npm ci` runs on first use), python3 with pytest, `minidlna`, `ffmpeg`,
`iproute2` and `util-linux` (on Arch: `pacman -S minidlna ffmpeg`). About
22 minutes on two cores; the story player and the two end-to-end runs take
most of it. The remote tests add the address 100.101.102.103 to the private
namespace's test interface, so nothing outside it is reached.

## Branding

Official Marquee theme colors from the desktop build's `Theme.qml`
(#0d0b1a background, #7b5ea7 focus purple, #d4af5c-#c9a84c gold gradient,
#f5f0eb/#9b8fb0 text). The film-reel logo (`Marqueelogo.PNG`) is composited
into the app icon, splash, and header wordmark by `tools/gen_assets.py`;
utility and profile tiles are generated in the same palette (`--tiles`
redraws only the tiles, with no logo needed). The header shows the gold
MARQUEE wordmark only.

## Dev loop

    python3 tools/rokudev.py push        # zip + sideload + launch
    MARQUEE_TMDB_API_KEY=... python3 tools/rokudev.py push   # with TMDB facts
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
- Nested `for each` loops over the same array or AA share its iterator: the
  inner loop ends the outer one (brs-cli does this too). Use an index loop
  when a callee may walk what the caller is walking.
- `/` on integers gives a single-precision float: `Int(t / 60)` of an epoch
  time is off by a minute or two. Use `t \ 60`.
- brs-node keeps registry sections in one flat map: a section whose name
  starts with another's (`marquee` / `marqueeserver`) leaks keys into it under
  the simulator. Keep section names prefix-free.
- Focus: the browse `RowList` has rows of mixed heights and uses
  `vertFocusAnimationStyle="fixedFocus"`; a `LabelList` of buttons (details,
  show page, Settings) uses `floatingFocus`, so Down from its last button
  leaves the list instead of wrapping to the first.
- Arrays read back from a node field are fixed-size on the TV (`Push` is
  ignored): copy into a new array before growing one.
- Poster nodes may share the scene's HTTP agent, so a header set through one
  can go to every host the scene loads from (TMDB's images too), and the
  render thread may not create an `roHttpAgent` of its own. Pictures that
  need a token are fetched by a Task (`ArtTask`), never by a Poster.
- brs-node answers a refused connection with HTTP 503 and an empty body, and
  its `AsyncGetToFile` cannot write to `cachefs:` (it crashes the
  simulator); `Api.brs` reads a gateway error without the API's JSON as
  "could not reach", and downloads go to `tmp:`.
