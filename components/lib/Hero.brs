' Home's hero carousel: the desktop's hero_spotlight::build. Up to five
' spotlights in this order: Continue Watching, Featured, Holiday Pick, Recently
' Added, From the Vault, then Smart Picks. A title appears once; a movie too
' much like one already shown (the same franchise, a shared lead actor, the
' same director and a genre, or among each other's four nearest movies) waits
' behind the others.

function HERO_TARGET() as dynamic
    return 5
end function

function heroProfile(c as object) as object
    n = c.item.n
    p = { fam: c.fam, dir: n.dr, cast: {}, genres: n.gset }
    count = n.c.Count()
    if count > 2 then count = 2
    for i = 0 to count - 1
        if n.c[i] <> "" then p.cast[n.c[i]] = true
    end for
    return p
end function

function heroNearDuplicate(a as object, b as object) as boolean
    if a.fam <> "" and a.fam = b.fam then return true
    for each n in a.cast
        if b.cast.DoesExist(n) then return true
    end for
    if a.dir <> "" and a.dir = b.dir then
        for each g in a.genres
            if b.genres.DoesExist(g) then return true
        end for
    end if
    return false
end function

function heroNearest(vis as object, id as string) as object
    if vis.nearest = invalid then vis.nearest = {}
    cached = vis.nearest[id]
    if cached <> invalid then return cached
    ranked = simRanked(rowsSim(vis), id)
    out = {}
    n = 0
    for each r in ranked
        if n = 4 then exit for
        out[r] = true
        n = n + 1
    end for
    vis.nearest[id] = out
    return out
end function

function heroTooSimilar(vis as object, cand as object, used as object) as boolean
    for each chosen in used
        if chosen.isShow <> cand.isShow then
            if cand.profile = invalid then cand.profile = heroProfile(cand)
            if chosen.profile = invalid then chosen.profile = heroProfile(chosen)
            if heroNearDuplicate(chosen.profile, cand.profile) then return true
        else if cand.isShow then
            if cand.fam <> "" and chosen.fam = cand.fam then return true
        else
            if heroNearest(vis, chosen.item.id).DoesExist(cand.item.id) then return true
            if heroNearest(vis, cand.item.id).DoesExist(chosen.item.id) then return true
        end if
    end for
    return false
end function

' The first title not shown yet and not too much like one that is. Ranking a
' title's neighbours costs a pass over the library, so on the TV's CPU only
' the first 40 unshown titles are judged; past them the first unshown wins.
function heroFirstAvailable(vis as object, list as object, usedKeys as object, used as object) as dynamic
    judged = 0
    for each c in list
        if not usedKeys.DoesExist(c.key) then
            if not heroTooSimilar(vis, c, used) then return c
            judged = judged + 1
            if judged >= 40 then exit for
        end if
    end for
    for each c in list
        if not usedKeys.DoesExist(c.key) then return c
    end for
    return invalid
end function

' Home's hero, kept with the derived rows (rowsHome runs first and leaves
' them in `state`): built again only when they were, or when the first
' Continue Watching card changes, so a return to Home costs nothing.
function heroHome(state as object, vis as object, lib as object, ws as object, clock as object) as object
    cw = rowsContinueWatching(vis, lib, ws, clock.now)
    first = ""
    if cw.Count() > 0 then first = cw[0].k + ":" + cw[0].id
    sig = state.derivedSig + "|" + first
    if state.hero <> invalid and state.heroSig = sig then return state.hero
    taste = invalid
    if state.derived <> invalid then taste = state.derived.taste
    state.hero = heroBuild(vis, lib, ws, clock, taste, cw)
    state.heroSig = sig
    state.heroBuilds = state.heroBuilds + 1
    return state.hero
end function

' Spotlights: [{ cat, key, k ("m" movie / "s" show), id (the title), play
' (the id Return plays), title, year, poster, backdrop }]. `cw` is Continue
' Watching when the caller has it already.
function heroBuild(vis as object, lib as object, ws as object, clock as object, taste as dynamic, cw = invalid as dynamic) as object
    out = []
    pool = []
    for each mv in vis.movies
        pool.Push({ key: mv.id, isShow: false, item: mv, play: mv.id, date: mv.mt, fam: mv.fam, bk: mv.bk, hol: mv.hol, year: mv.year, dur: libDuration(mv, ws) })
    end for
    for each sh in vis.shows
        up = showUpNextIndex(lib, sh, ws)
        if up < 0 then up = 0
        first = lib.byId[sh.eps[0]]
        pool.Push({ key: "show:" + sh.id, isShow: true, item: sh, play: sh.eps[up], date: sh.mt, fam: sh.fam, bk: sh.bk, hol: sh.hol, year: sh.year, dur: libDuration(first, ws) })
    end for
    if pool.Count() = 0 then return out
    newest = 0
    for each c in pool
        if c.date > newest then newest = c.date
    end for
    for each c in pool
        c.score = heroScore(c.item, c.dur, c.date, newest)
        boost = 0
        ' A show is judged by its first episode, the item that stands for it.
        artId = c.item.id
        if c.isShow then artId = c.item.eps[0]
        if taste <> invalid and not wsWatched(ws, artId) then boost = tasteClamped(taste, c.item)
        c.rank = c.score + boost
        c.k = txDesc(c.rank) + c.bk
    end for
    quality = txSorted(pool, "k")
    usedKeys = {}
    used = []

    if cw = invalid then cw = rowsContinueWatching(vis, lib, ws, clock.now)
    if cw.Count() > 0 then
        card = cw[0]
        key = card.id
        if card.k = "e" then key = "show:" + lib.byId[card.id].showId
        for each c in pool
            if c.key = key then
                heroAppend(out, c, "Continue Watching", card.id, usedKeys, used)
                exit for
            end if
        end for
    end if

    c = heroFirstAvailable(vis, quality, usedKeys, used)
    if c <> invalid then heroAppend(out, c, "Featured", c.play, usedKeys, used)

    holiday = []
    for each c in quality
        if c.hol > 0 and not usedKeys.DoesExist(c.key) then holiday.Push(c)
    end for
    c = heroFirstAvailable(vis, holiday, usedKeys, used)
    if c <> invalid then heroAppend(out, c, "Holiday Pick", c.play, usedKeys, used)

    recent = []
    for each c in pool
        if not usedKeys.DoesExist(c.key) then
            c.rk = txPad(2147483647 - c.date, 10) + txDesc(c.score) + c.bk
            recent.Push(c)
        end if
    end for
    c = heroFirstAvailable(vis, txSorted(recent, "rk"), usedKeys, used)
    if c <> invalid then heroAppend(out, c, "Recently Added", c.play, usedKeys, used)

    vault = []
    for each c in quality
        if c.year > 0 and c.year < 2000 and not usedKeys.DoesExist(c.key) then vault.Push(c)
    end for
    c = heroFirstAvailable(vis, vault, usedKeys, used)
    if c <> invalid then heroAppend(out, c, "From the Vault", c.play, usedKeys, used)

    while out.Count() < HERO_TARGET()
        c = heroFirstAvailable(vis, quality, usedKeys, used)
        if c = invalid then exit while
        heroAppend(out, c, "Smart Pick", c.play, usedKeys, used)
    end while
    return out
end function

sub heroAppend(out as object, c as object, category as string, play as string, usedKeys as object, used as object)
    k = "m"
    if c.isShow then k = "s"
    out.Push({ cat: category, key: c.key, k: k, id: c.item.id, play: play, title: c.item.title, year: c.item.year, poster: c.item.poster, backdrop: c.item.backdrop })
    usedKeys[c.key] = true
    used.Push(c)
end sub
