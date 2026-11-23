' Search: the desktop's SearchSession scoring over movie titles (and file
' names), show names and episode titles. A one-character query matches title
' prefixes only; the fuzzy pass (one edit) runs only when the exact pass found
' nothing. Ties: score, then match type (title before file name), then browse
' order.

function srEditDistanceOne(a as string, b as string) as boolean
    if a = b then return false
    la = Len(a)
    lb = Len(b)
    if la < 4 or lb < 4 then return false
    if Abs(la - lb) > 1 then return false
    if la = lb then
        miss = 0
        for i = 1 to la
            if Mid(a, i, 1) <> Mid(b, i, 1) then miss = miss + 1
        end for
        return miss = 1
    end if
    shorter = a
    longer = b
    if la > lb then
        shorter = b
        longer = a
    end if
    si = 1
    li = 1
    edits = 0
    while si <= Len(shorter) and li <= Len(longer)
        if Mid(shorter, si, 1) = Mid(longer, li, 1) then
            si = si + 1
            li = li + 1
        else
            edits = edits + 1
            if edits > 1 then return false
            li = li + 1
        end if
    end while
    return true
end function

function srTokenMatches(q as string, token as string, prefix as boolean, fuzzy as boolean) as boolean
    if prefix then
        if Left(token, Len(q)) = q then return true
    else
        if token.Instr(q) >= 0 then return true
    end if
    return fuzzy and srEditDistanceOne(q, token)
end function

function srInOrder(qTokens as object, tokens as object, prefix as boolean, fuzzy as boolean) as boolean
    if qTokens.Count() = 0 then return false
    ti = 0
    for each q in qTokens
        found = false
        while ti < tokens.Count()
            cand = tokens[ti]
            ti = ti + 1
            if srTokenMatches(q, cand, prefix, fuzzy) then
                found = true
                exit while
            end if
        end while
        if not found then return false
    end for
    return true
end function

' BrowseSemanticPolicy.searchScore; 0 where the desktop returns nil.
function srScore(q as string, qTokens as object, text as string, tokens as object, fam as string, base as integer, substring as boolean, fuzzy as boolean) as integer
    if q = "" then return 0
    compactQ = qTokens.Join("")
    if text = q then return base + 120
    if tokens.Join("") = compactQ then return base + 120
    if fam <> "" then
        cf = txTokens(normText(fam)).Join("")
        if cf = compactQ then return base + 105
        if cf.Instr(compactQ) >= 0 then return base + 92
    end if
    if qTokens.Count() > 1 and srInOrder(qTokens, tokens, true, false) then return base + 88
    for each t in tokens
        if Left(t, Len(q)) = q then return base + 72
    end for
    if fuzzy and qTokens.Count() > 1 and srInOrder(qTokens, tokens, true, true) then return base + 44
    if fuzzy and qTokens.Count() = 1 and Len(q) >= 4 then
        for each t in tokens
            if srEditDistanceOne(q, t) then return base + 36
        end for
    end if
    if substring then
        if Left(text, Len(q)) = q or text.Instr(" " + q) >= 0 then return base + 58
        if Len(q) >= 2 and text.Instr(q) >= 0 then return base + 24
        if qTokens.Count() > 1 and srInOrder(qTokens, tokens, false, false) then return base + 18
    end if
    return 0
end function

function srFileName(url as string) as string
    for i = Len(url) to 1 step -1
        if Mid(url, i, 1) = "/" then return Mid(url, i + 1)
    end for
    return url
end function

' Scores one title (and, when given, its file name).
function srMatch(q as string, qTokens as object, title as string, fam as string, fileName as string, titleOnly as boolean, fuzzy as boolean) as object
    nt = normText(title)
    tokens = txTokens(nt)
    useFam = fam
    if titleOnly then useFam = ""
    s = srScore(q, qTokens, nt, tokens, useFam, 900, not titleOnly, not titleOnly and fuzzy)
    if s > 0 then return { score: s, type: 0 }
    if titleOnly or fileName = "" then return invalid
    nf = normText(fileName)
    s = srScore(q, qTokens, nf, txTokens(nf), fam, 320, true, fuzzy)
    if s > 0 then return { score: s, type: 1 }
    return invalid
end function

function srPass(vis as object, lib as object, q as string, qTokens as object, titleOnly as boolean, fuzzy as boolean) as object
    movies = []
    for each mv in vis.movies
        hit = srMatch(q, qTokens, mv.title, mv.fam, srFileName(mv.video), titleOnly, fuzzy)
        if hit <> invalid then movies.Push({ id: mv.id, k: txDesc(hit.score) + hit.type.toStr() + mv.bk })
    end for
    shows = []
    episodes = []
    for each sh in vis.shows
        hit = srMatch(q, qTokens, sh.title, sh.fam, "", titleOnly, fuzzy)
        if hit <> invalid then shows.Push({ id: sh.id, k: txDesc(hit.score) + hit.type.toStr() + sh.bk })
        n = 0
        for each epId in sh.eps
            ep = lib.byId[epId]
            if Left(ep.title, 8) <> "Episode " then
                hit = srMatch(q, qTokens, ep.title, "", "", titleOnly, fuzzy)
                if hit <> invalid then episodes.Push({ id: ep.id, k: txDesc(hit.score) + hit.type.toStr() + sh.bk + Chr(1) + ep.sk })
            end if
        end for
    end for
    return { movies: srIds(movies), shows: srIds(shows), episodes: srIds(episodes) }
end function

function srIds(keyed as object) as object
    out = []
    for each e in txSorted(keyed, "k")
        out.Push(e.id)
    end for
    return out
end function

' { movies, shows, episodes } ids in result order.
function searchLibrary(vis as object, lib as object, query as string) as object
    q = normText(query.Trim())
    empty = { movies: [], shows: [], episodes: [] }
    if q = "" then return empty
    qTokens = txTokens(q)
    titleOnly = Len(q) = 1
    res = srPass(vis, lib, q, qTokens, titleOnly, false)
    if res.movies.Count() + res.shows.Count() + res.episodes.Count() = 0 then res = srPass(vis, lib, q, qTokens, titleOnly, true)
    return res
end function
