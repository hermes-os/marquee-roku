# Changelog

## Unreleased

- Settings, from a Settings tile in the top row of every browse screen (and
  from `*` while the channel is still waiting for a library). It sets where
  the library comes from, pairs the TV with a server, tests the connection,
  and sets subtitles and audio for titles that open. A Kids profile sees the
  source and the connection test only.
- Streaming away from home. Besides finding the home network's media server by
  itself (still the default), the channel plays from a server Settings names:
  Tape Machine or Marquee's own media server (`/api/v1`) at a Tailscale
  address (through a Tailscale subnet router, since Roku runs no VPN client)
  or behind an HTTPS tunnel, or a DLNA server by its address. Up to four
  servers are kept to switch between.
- Pairing with a 6-digit code: the code Marquee's server shows, or the one
  Tape Machine's owner makes for the TV. A device token can be typed in
  instead. The token never shows on screen or in the console, and goes only
  in the request's header; videos open from short-lived stream tickets.
- Test Connection says whether the server answers and in how long, which
  server it is, whether the TV is paired (and Kids-only), and how many
  movies, shows and episodes it has.
- Titles from a remote server keep the ids they have on the home DLNA server,
  so resume points and watched marks carry between the two; each profile's
  progress also syncs with the server's profile of the same name, the newer
  record winning (Mark unwatched included). Pictures, subtitles and the server's stereo conversion (for
  speakers that cannot take DTS, or a file the TV cannot decode) come from
  the server too.
- An unreachable remote server keeps the library on screen and the progress,
  and the header names it ("Can't reach Tape Machine (100.101.102.103:8420)");
  a server with part of its library offline, or with no titles, never
  replaces a fuller library, and one that wants pairing says so.
- Refresh Catalog Cache in Settings reads the whole library and its pictures
  again; watch progress stays.
- Subtitles when a title opens: as last set, on, or off. Audio: original, or
  stereo through the server.
- A watch record in the registry that cannot be read is skipped and the rest
  kept; damaged settings start over from the defaults without touching watch
  progress. Settings keep to their own 2,000 registry bytes beside the watch
  state's 11,000.
- Opening Black Mirror: Bandersnatch no longer freezes the channel. Its
  story map was read with roFileSystem on the scene's render thread, where
  Roku refuses that component and stops the channel in the debugger.
- Black Mirror: Bandersnatch plays as a choose-your-path film, the way
  Netflix runs it. The library's 5:12:14 all-segments master (known by its
  title, year and length; the 93-minute cut and every other film play as
  before) shows each choice point's choices over the film with a countdown:
  Left and Right move, OK picks, and the default stands when time runs out.
  The film jumps to the segments the choice leads to, the story remembers
  earlier choices, endings offer "go back" and the credits, and the phone's
  code can be entered. Leaving, pausing or switching profiles keeps each
  profile's story; Play comes back at the same segment, and the details page
  has "Continue the story" and "Start over". Progress counts against the
  film's 90 minutes, and an ending's credits mark it watched.
- In the player, Up on the open controls opens the audio and subtitle menu.
  On a Roku TV the system takes the * key during playback for its own picture
  menu, so the menu could not be reached there.
- The audio and subtitle menu shows track names as "AC3 5.1" or "Commentary",
  not Roku's raw "#uniq:AC3 5.1(1)".
- Down from the last button on a details page (Resume, Play, Mark watched)
  reaches More Like This, and Down from a show page's buttons reaches its
  rows. Before, the button list wrapped back to its first button, so More
  Like This could not be reached.
- Moving down the rows keeps the focused row on screen: the rows now scroll
  with the focus. Before, the focus went off the bottom of the screen for
  about a row and a half before the rows moved.
- A show page's More Like This row gets its own size and spacing on the TV.
  Before, the TV ignored the new row's size (arrays read back from a node
  field cannot grow there), and the console logged four errors per show.
- The library streams from the iMac's media server (DLNA/minidlna) over the
  home network instead of the TV's USB drive. The channel finds the server by
  itself (SSDP), keeps to the largest library and remembers it across address
  changes, pages through folders of any size, and builds the catalog from the
  library's own folders, posters, fanart, episode thumbnails and subtitles.
- An unreachable server keeps the cached catalog and watch progress on
  screen, says "Can't reach the iMac's library", and retries by itself.
- Watch progress from the USB build carries over to the new path-free ids
  and becomes the first adult profile's (Main). All profiles' watch state
  together is held to 11,000 bytes of the TV's registry; when it is full,
  resume points idle for a year go first, then whatever was played longest
  ago.
- Recently Added and the hero's Recently Added spotlight use the file dates
  the media server reports.
- A video the TV cannot fetch from the server says "Can't reach the iMac's
  library right now" and starts a new search for it; a file the TV cannot
  decode still says so.
- `tools/link-subtitles.sh` names `.en.srt` sidecars the way minidlna serves
  them. `tools/gate.sh` compiles and lints every BrightScript file and runs
  the rule tests, the catalog tests against real minidlna servers, and the
  packaged channel end to end.
- Profiles. Marquee opens on "Who's watching?" with a tile for each profile
  (Main and Kids to start); OK chooses, the options key (*) on a tile deletes
  that profile and its history, and the last tile adds one (a name, then
  whether it is a Kids profile; five at most). Each profile keeps its own
  resume points, watched marks and rows. The Kids / Exit Kids tile is gone:
  the profile tile in the top row, which shows who is watching, opens the
  picker. The history kept before this version becomes Main's, and on a TV
  left in Kids mode the picker starts on the Kids profile. The picker shows
  once the library is here.
- A Kids profile sees only what Kids may see, everywhere: Home's rows and
  hero, Movies, TV Shows, search, Play Something, Continue Watching, the next
  episode, and any title opened another way. A title's TMDB US rating decides
  (G, TV-Y, TV-Y7, TV-G, and PG or TV-PG with a kids or family-and-animation
  genre); NR and Unrated titles stay out unless their genres say family; a
  title with no rating or a foreign one is judged by its genres (the Family
  folder lets it in). Titles in the Educational folder never show for Kids.
- Back from a title opened from search results returns to the results.
- Home is the desktop's Home: under the top row, a hero carousel of up to five
  spotlights (Continue Watching, Featured, Holiday Pick, Recently Added, From
  the Vault, Smart Picks) that moves on every 15 seconds while the remote is
  elsewhere, with Left and Right turning it and OK playing the one in front;
  then Continue Watching (a show you are in has one card, for the episode to
  watch next), Recently Watched, Play Something, up to three Because You
  Watched rows, Hidden Gems, Short Tonight, October Horror in October, Summer
  Blockbusters from June to August, Recently Added (watched titles stay),
  Holiday Movies, a row for each decade, and All Movies. A row appears only
  at the desktop's minimum (two titles for Hidden Gems, Short Tonight,
  Holiday Movies and the decades, four for Because You Watched), each shows
  up to eight cards, and a title not played for a year leaves the rows while
  keeping its resume point and watched mark.
- The top row is the same on every screen: Search, Play Something, Home,
  Movies, TV Shows and the profile tile.
- Movies lists Holiday Movies, a row for each genre in alphabetical order, and
  All Movies; TV Shows lists a row for each genre and All Shows. Every row
  sorts a franchise together, oldest first, then by title.
- Search finds movies, shows and episodes with the desktop's scoring (exact
  titles first, then franchises, words, and one-letter-off spellings when
  nothing else matches); results come in Movies, Shows and Episodes rows.
- Play Something plays at once: an unwatched movie drawn with the desktop's
  weights (titles like the ones you finished, better rated and more popular
  titles, and titles with artwork come up more often), from its resume point.
  It never picks an episode.
- Online movie facts from TMDB, when the package carries a TMDB key: overview,
  genres, cast, director, rating and votes, US certification, runtime,
  popularity, collection and keywords, fetched one title at a time in the
  background and kept on the TV, so browsing never waits for the network and
  works without it. Titles are matched with the desktop's rules ("Hustle"
  2022, "E.T.", "L.A. Confidential", "Us" 2019, "Star Trek The Original
  Series" and "The Office US" find the right title). Your own poster.jpg and
  fanart.jpg always win; TMDB art fills only what a folder lacks.
- A Details page for every movie: backdrop, poster, year, runtime, rating,
  certification and votes, genres, overview, director, cast and collection,
  Resume / Play from the beginning, Mark watched or unwatched, and More Like
  This (Down from the buttons). A show page lists its facts and overview over
  Continue Watching (or Start Watching) and a row of episode cards per
  season, then More Like This; an episode card on Home opens its show at that
  episode.
- The player has its own controls. Left steps back 10 seconds and Right
  forward 30; holding either for half a second scrubs, faster the longer it
  is held, and letting go plays from there. Rewind and fast-forward scrub too
  (press again for faster) until OK or Play lands it or Back cancels it;
  Replay steps back 10 seconds. OK or Play pauses and resumes. The options key (*) opens Audio and
  Subtitles. Back closes that menu, then the next-episode card, then the
  controls, and only then leaves the film. Every file you start plays, even
  after pausing the last one.
- Watching follows the desktop's rules: a title is watched at nine tenths or
  inside its last five minutes; a resume point is kept only from two minutes
  in and never for a title under five minutes, so a quick peek no longer
  replaces where you were.
- Episodes: while an episode with a next one plays, Down on the controls
  reaches Next Episode. From ten minutes long, a card shows 30 seconds before
  the end (35 from 40 minutes, 40 from 50 minutes): "Next episode in N",
  Play Now (focused) and Hide; Hide still plays the next one at the end, and
  seeking back before the card's time takes it away. The next episode opens
  at its own resume point, in aired order across seasons, skipping a second
  copy of the same episode. After three episodes in a row that played on
  their own and 90 minutes with no key press, the next end asks "Still
  watching?" (Continue or Stop). The end of a show's last episode returns to
  the show page.
