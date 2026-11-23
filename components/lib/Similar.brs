' More Like This, Because You Watched and the hero's near-duplicate test: the
' desktop's SimilarityIndex over one library's movies. Each movie's profile is
' made once per library; a movie's ranking is scored when first asked for and
' kept, since it depends on the library alone.

function simStopwords() as object
    if m.simStop = invalid then
        m.simStop = {}
        for each w in ["about", "after", "again", "against", "along", "also", "and", "are", "away", "because", "been", "but", "can", "for", "from", "has", "have", "her", "his", "into", "its", "new", "not", "off", "one", "out", "over", "she", "the", "their", "them", "then", "they", "this", "through", "two", "who", "will", "with", "when"]
            m.simStop[w] = true
        end for
    end if
    return m.simStop
end function

function simBuild(movies as object) as object
    idx = { profiles: [], byId: {}, weights: {}, ranked: {} }
    df = {}
    stopWords = simStopwords()
    position = 0
    for each mv in movies
        p = { id: mv.id, position: position, year: mv.year, mt: mv.mt, fam: mv.fam, bk: mv.bk, dir: "", hasDir: false, genres: [], gset: {}, castRank: {}, castNames: {}, tokens: {}, ntok: 0, va: invalid, decade: -1, hol: mv.hol }
        if mv.year > 0 then p.decade = (mv.year \ 10) * 10
        for each g in mv.n.g
            p.gset[g] = true
            p.genres.Push(g)
        end for
        p.genres.Sort()
        for each g in p.genres
            if df[g] = invalid then df[g] = 0
            df[g] = df[g] + 1
        end for
        f = mv.meta
        if f <> invalid then
            if f.dr <> invalid and f.dr <> "" then
                p.dir = mv.n.dr
                p.hasDir = true
            end if
            rank = 0
            for each nn in mv.n.c
                p.castNames[nn] = true
                if nn <> "" and not p.castRank.DoesExist(nn) then p.castRank[nn] = rank
                rank = rank + 1
            end for
            if f.ov <> invalid and f.ov <> "" then
                for each w in txTokens(normText(f.ov))
                    if Len(w) >= 3 and not stopWords.DoesExist(w) and not p.tokens.DoesExist(w) then
                        p.tokens[w] = true
                        p.ntok = p.ntok + 1
                    end if
                end for
            end if
            if f.va <> invalid and f.va >= 0 then p.va = f.va
        end if
        idx.profiles.Push(p)
        idx.byId[mv.id] = p
        position = position + 1
    end for
    total = idx.profiles.Count()
    if total < 1 then total = 1
    for each g in df
        w = 18 + Log((total + 1) / (df[g] + 1)) * 72
        if w > 96 then w = 96
        idx.weights[g] = w
    end for
    return idx
end function

function simPrior(va as dynamic) as double
    if va = invalid then return 0
    return va * 8
end function

function simIndexScore(idx as object, s as object, c as object) as double
    base = 0#
    if s.fam <> "" and s.fam = c.fam then
        base = base + 260
        if s.year > 0 and c.year > 0 then
            bonus = 55 - Abs(c.year - s.year) * 2.5
            if bonus > 0 then base = base + bonus
        end if
    end if
    if s.dir <> "" and s.dir = c.dir then base = base + 150
    cast = 0#
    for each name in s.castRank
        if c.castRank.DoesExist(name) then
            a = s.castRank[name]
            b = c.castRank[name]
            best = a
            worst = b
            if b < a then
                best = b
                worst = a
            end if
            v = 135 - best * 22 - worst * 8
            if v < 18 then v = 18
            cast = cast + v
        end if
    end for
    if cast > 240 then cast = 240
    base = base + cast
    for each g in s.genres
        if c.gset.DoesExist(g) then
            w = idx.weights[g]
            if w = invalid then w = 24
            base = base + w
        end if
    end for
    if s.ntok > 0 and c.ntok > 0 then
        small = s.tokens
        large = c.tokens
        if c.ntok < s.ntok then
            small = c.tokens
            large = s.tokens
        end if
        shared = 0
        for each t in small
            if large.DoesExist(t) then shared = shared + 1
        end for
        if shared > 0 then base = base + (shared / Sqr(s.ntok * c.ntok)) * 90
    end if
    if base <= 0 then return 0
    score = base
    if s.va <> invalid and c.va <> invalid then
        v = 22 - Abs(s.va - c.va) * 3
        if v > 0 then score = score + v
    end if
    return score + simPrior(c.va)
end function

function simYearDistance(year as integer, sourceYear as integer) as integer
    if year <= 0 or sourceYear <= 0 then return 99999
    return Abs(year - sourceYear)
end function

' Keeps `top` the best `limit` entries seen, best first, with `better(a, b)`
' telling whether a ranks before b. Only the few best are ever wanted, so a
' short insertion beats sorting the whole library (which on the TV's CPU is
' most of the cost of a ranking).
sub simTopInsert(top as object, e as object, limit as integer, better as function)
    n = top.Count()
    if n = limit then
        if not better(e, top[n - 1]) then return
        top.Pop()
        n = n - 1
    end if
    top.Push(e)
    i = n
    while i > 0 and better(e, top[i - 1])
        top[i] = top[i - 1]
        i = i - 1
    end while
    top[i] = e
end sub

' SimilarityIndex's order: score, then the rating prior, then the newer file,
' then the nearer year, then the id.
function simIndexBetter(a as object, b as object) as boolean
    if a.sc <> b.sc then return a.sc > b.sc
    if a.pr <> b.pr then return a.pr > b.pr
    if a.mt <> b.mt then return a.mt > b.mt
    if a.yd <> b.yd then return a.yd < b.yd
    return a.id < b.id
end function

' The older rule's order: score, then browse order.
function simOlderBetter(a as object, b as object) as boolean
    if a.sc <> b.sc then return a.sc > b.sc
    return a.bk < b.bk
end function

' The movies most like `sourceId`, best first, at most twelve (the index's
' own list). Kept per source.
function simRanked(idx as object, sourceId as string) as object
    cached = idx.ranked[sourceId]
    if cached <> invalid then return cached
    out = []
    s = idx.byId[sourceId]
    if s = invalid or idx.profiles.Count() < 2 then return out
    top = []
    for each c in idx.profiles
        if c.id <> s.id then
            sc = simIndexScore(idx, s, c)
            ' A score below the twelfth kept cannot enter; skip the entry.
            if sc > 0 and (top.Count() < 12 or sc >= top[11].sc) then
                simTopInsert(top, { id: c.id, sc: sc, pr: simPrior(c.va), mt: c.mt, yd: simYearDistance(c.year, s.year) }, 12, simIndexBetter)
            end if
        end if
    end for
    for each e in top
        out.Push(e.id)
    end for
    idx.ranked[sourceId] = out
    return out
end function

function simOlderGenreWeight(g as string) as integer
    if g = "science fiction" or g = "sci fi" or g = "fantasy" or g = "animation" or g = "family" or g = "horror" or g = "mystery" then return 70
    if g = "adventure" or g = "comedy" or g = "thriller" or g = "crime" or g = "music" or g = "musical" then return 46
    if g = "action" or g = "drama" then return 28
    return 36
end function

function simOlderScore(s as object, c as object, sourceIsHoliday as boolean) as integer
    score = 0
    if s.fam <> "" and s.fam = c.fam then
        score = score + 1000
        if s.year > 0 and c.year > 0 then
            b = 80 - Abs(c.year - s.year) * 4
            if b > 0 then score = score + b
        end if
    end if
    for each g in s.genres
        if c.gset.DoesExist(g) then score = score + simOlderGenreWeight(g)
    end for
    if s.hasDir and c.hasDir and s.dir = c.dir then score = score + 160
    shared = 0
    for each n in s.castNames
        if c.castNames.DoesExist(n) then shared = shared + 1
    end for
    v = shared * 32
    if v > 160 then v = 160
    score = score + v
    if s.decade >= 0 and s.decade = c.decade then score = score + 20
    if sourceIsHoliday and c.hol > 0 then score = score + 120
    return score
end function

' The index's twelve first, then the older rule's ranking of the rest; at
' most `limit`; never the source.
function simSimilarIds(idx as object, sourceId as string, limit as integer) as object
    out = []
    s = idx.byId[sourceId]
    if s = invalid or limit <= 0 then return out
    seen = {}
    seen[sourceId] = true
    for each id in simRanked(idx, sourceId)
        if not seen.DoesExist(id) then
            out.Push(id)
            seen[id] = true
            if out.Count() = limit then return out
        end if
    end for
    want = limit - out.Count()
    if want > 40 then
        ' Many wanted: sorting them all is cheaper than inserting one by one.
        scored = []
        for each c in idx.profiles
            if c.id <> s.id and not seen.DoesExist(c.id) then
                sc = simOlderScore(s, c, s.hol > 0)
                if sc > 0 then scored.Push({ id: c.id, k: txDesc(sc) + c.bk })
            end if
        end for
        for each e in txSorted(scored, "k")
            out.Push(e.id)
            if out.Count() = limit then exit for
        end for
        return out
    end if
    top = []
    for each c in idx.profiles
        if c.id <> s.id and not seen.DoesExist(c.id) then
            sc = simOlderScore(s, c, s.hol > 0)
            if sc > 0 and (top.Count() < want or sc >= top[want - 1].sc) then
                simTopInsert(top, { id: c.id, sc: sc, bk: c.bk }, want, simOlderBetter)
            end if
        end if
    end for
    for each e in top
        out.Push(e.id)
    end for
    return out
end function

' More Like This for a show: shared franchise first, then the genres they
' share, weighed as the older rule weighs them; browse order on a tie.
function simSimilarShows(shows as object, source as object, limit as integer) as object
    sg = source.n.gset
    out = []
    if limit <= 0 then return out
    top = []
    for each sh in shows
        if sh.id <> source.id then
            sc = 0
            if source.fam <> "" and source.fam = sh.fam then sc = sc + 1000
            for each g in sh.n.g
                if sg.DoesExist(g) then sc = sc + simOlderGenreWeight(g)
            end for
            if sc > 0 then simTopInsert(top, { id: sh.id, sc: sc, bk: sh.bk }, limit, simOlderBetter)
        end if
    end for
    for each e in top
        out.Push(e.id)
    end for
    return out
end function
