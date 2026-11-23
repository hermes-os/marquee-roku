# Changelog

## Unreleased

- Profiles. Marquee opens on "Who's watching?" with a tile for each profile
  (Main and Kids to start); OK chooses, the options key (*) on a tile deletes
  that profile and its history, and the last tile adds one (a name, then
  whether it is a Kids profile; five at most). Each profile keeps its own
  resume points, watched marks and rows. The Kids / Exit Kids tile is gone:
  the profile tile in the top row, which shows who is watching, opens the
  picker. The history kept before this version becomes Main's, and on a TV
  left in Kids mode the picker starts on the Kids profile.
- A Kids profile sees only what Kids may see, everywhere: Home's rows and
  hero, Movies, TV Shows, search, Play Something, Continue Watching, the next
  episode, and any title opened another way. A title's TMDB US rating decides
  (G, TV-Y, TV-Y7, TV-G, and PG or TV-PG with a kids or family-and-animation
  genre); NR and Unrated titles stay out unless their genres say family; a
  title with no rating or a foreign one is judged by its genres (the Family
  folder lets it in). Titles in the Educational folder never show for Kids.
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
