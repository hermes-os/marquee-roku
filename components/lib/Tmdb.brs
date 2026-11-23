' TMDB: the desktop's matcher (tmdb::normalizeTitle, bestMatch,
' resultsNearYear), its parsing of movie and show details, and its search
' flow (MetadataClient::search), over an injected transport so tests never
' touch the network. The API key goes only into request URLs; nothing here
' prints a URL.
'
' transport: { get: function(url) -> { code, body, retryAfter }, sleep: sub(ms),
'              nowMs: function() }

function TMDB_API() as string
    return "https://api.themoviedb.org/3"
end function
function TMDB_MATCHER_VERSION() as dynamic
    return 3
end function
function TMDB_MIN_INTERVAL_MS() as dynamic
    return 250
end function
function TMDB_THROTTLE_RETRIES() as dynamic
    return 2
end function
function TMDB_RETRY_DEFAULT_MS() as dynamic
    return 2000
end function
function TMDB_RETRY_MAX_MS() as dynamic
    return 30000
end function
function TMDB_FAILED_RETRY_DAYS() as dynamic
    return 1
end function
function TMDB_UNMATCHED_RETRY_DAYS() as dynamic
    return 7
end function

function tmdbIsAlnumByte(b as integer) as boolean
    return (b >= 97 and b <= 122) or (b >= 48 and b <= 57) or b >= 128
end function

function tmdbIsLetterByte(b as integer) as boolean
    return b >= 97 and b <= 122
end function

' Joins runs of two or more single letters separated by dots or spaces:
' "e.t." -> "et.", "l a confidential" -> "la confidential".
function tmdbJoinInitials(s as string) as string
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(s)
    n = ba.Count()
    out = CreateObject("roByteArray")
    i = 0
    while i < n
        b = ba[i]
        runEnd = -1
        letters = []
        if tmdbIsLetterByte(b) and (i = 0 or not tmdbIsAlnumByte(ba[i - 1])) then
            letters.Push(b)
            j = i + 1
            while true
                k = j
                while k < n and (ba[k] = 46 or ba[k] = 32 or ba[k] = 9)
                    k = k + 1
                end while
                if k > j and k < n and tmdbIsLetterByte(ba[k]) and (k + 1 >= n or not tmdbIsAlnumByte(ba[k + 1])) then
                    letters.Push(ba[k])
                    j = k + 1
                else
                    exit while
                end if
            end while
            if letters.Count() >= 2 then runEnd = j
        end if
        if runEnd > 0 then
            for each l in letters
                out.Push(l)
            end for
            i = runEnd
        else
            out.Push(b)
            i = i + 1
        end if
    end while
    return out.ToAsciiString()
end function

function tmdbRx() as object
    if m.tmdbRx = invalid then
        m.tmdbRx = {
            article: CreateObject("roRegex", "^(the|a|an)\s+", ""),
            punct: CreateObject("roRegex", "[^a-z0-9_\s\x80-\xFF]", ""),
            space: CreateObject("roRegex", "\s+", ""),
            cent: CreateObject("roRegex", "¢", "")
        }
    end if
    return m.tmdbRx
end function

' tmdb::normalizeTitle: lowercased, initials joined (unless asked not to), a
' leading article dropped, "&" read as "and", punctuation removed,
' whitespace collapsed. "¢" reads as "c" (TMDB's "Ri¢hie Ri¢h").
function tmdbNormalize(title as dynamic, joinInitials = true as boolean) as string
    if title = invalid then return ""
    rx = tmdbRx()
    s = LCase(title)
    s = rx.cent.ReplaceAll(s, "c")
    if joinInitials then s = tmdbJoinInitials(s)
    s = rx.article.ReplaceAll(s, "")
    s = s.Replace("&", "and")
    s = rx.punct.ReplaceAll(s, "")
    s = rx.space.ReplaceAll(s, " ")
    return s.Trim()
end function

function tmdbWords(normalized as string) as object
    set = {}
    for each w in txTokens(normalized)
        set[w] = true
    end for
    return set
end function

function tmdbIsSubset(a as object, b as object) as boolean
    for each w in a
        if not b.DoesExist(w) then return false
    end for
    return true
end function

function tmdbSimilarity(a as string, b as string) as double
    wa = tmdbWords(a)
    wb = tmdbWords(b)
    if wa.Count() = 0 and wb.Count() = 0 then return 0
    shared = 0
    all = wb.Count()
    for each w in wa
        if wb.DoesExist(w) then
            shared = shared + 1
        else
            all = all + 1
        end if
    end for
    return shared / all
end function

function tmdbYearOf(result as object, dateKey as string) as integer
    d = result[dateKey]
    if d = invalid then return 0
    if type(d) <> "roString" and type(d) <> "String" then return 0
    if Len(d) < 4 then return 0
    y = Left(d, 4)
    rx = CreateObject("roRegex", "^\d{4}$", "")
    if not rx.IsMatch(y) then return 0
    return Val(y)
end function

function tmdbIdOf(result as object) as dynamic
    v = result.id
    if v = invalid then return invalid
    t = type(v)
    if t = "roInt" or t = "Integer" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger" then return v
    if t = "Float" or t = "Double" or t = "roFloat" or t = "roDouble" then
        if v = Int(v) then return Int(v)
    end if
    return invalid
end function

function tmdbTitleOf(result as object, titleKey as string) as dynamic
    v = result[titleKey]
    if v = invalid then return invalid
    t = type(v)
    if t = "roString" or t = "String" then return v
    return invalid
end function

' tmdb::bestMatch over TMDB's own order. Returns the id or invalid.
function tmdbBestMatch(results as object, query as string, titleKey as string, dateKey as string, year as integer, prefixPass as boolean) as dynamic
    qn = tmdbNormalize(query)
    qw = tmdbWords(qn)
    qu = tmdbNormalize(query, false)
    quw = tmdbWords(qu)
    if year > 0 and dateKey <> "" then
        for each r in results
            id = tmdbIdOf(r)
            t = tmdbTitleOf(r, titleKey)
            if id <> invalid and t <> invalid and tmdbYearOf(r, dateKey) = year then
                if tmdbNormalize(t) = qn or tmdbNormalize(t, false) = qu then return id
            end if
        end for
    end if
    for each r in results
        id = tmdbIdOf(r)
        t = tmdbTitleOf(r, titleKey)
        if id <> invalid and t <> invalid then
            if tmdbNormalize(t) = qn or tmdbNormalize(t, false) = qu then return id
        end if
    end for
    for each r in results
        id = tmdbIdOf(r)
        t = tmdbTitleOf(r, titleKey)
        if id <> invalid and t <> invalid then
            if qw.Count() > 0 and tmdbIsSubset(qw, tmdbWords(tmdbNormalize(t))) then return id
            if quw.Count() > 0 and tmdbIsSubset(quw, tmdbWords(tmdbNormalize(t, false))) then return id
        end if
    end for
    if results.Count() > 0 then
        r = results[0]
        id = tmdbIdOf(r)
        t = tmdbTitleOf(r, titleKey)
        if id <> invalid and t <> invalid then
            if tmdbSimilarity(tmdbNormalize(t), qn) > 0.5 or tmdbSimilarity(tmdbNormalize(t, false), qu) > 0.5 then return id
        end if
    end if
    if prefixPass and year > 0 and dateKey <> "" then
        for each r in results
            id = tmdbIdOf(r)
            t = tmdbTitleOf(r, titleKey)
            if id <> invalid and t <> invalid and tmdbYearOf(r, dateKey) = year then
                rn = tmdbNormalize(t)
                if rn <> "" and Left(qn, Len(rn) + 1) = rn + " " then return id
            end if
        end for
    end if
    return invalid
end function

function tmdbNearYear(results as object, dateKey as string, year as integer, tolerance as integer) as object
    out = []
    for each r in results
        y = tmdbYearOf(r, dateKey)
        if y > 0 and Abs(y - year) <= tolerance then out.Push(r)
    end for
    return out
end function

' The most restrictive of several US ratings; an unknown rating counts as NR.
function tmdbMostRestrictive(ratings as object) as string
    order = { "TV-Y": 0, "TV-Y7": 1, "TV-G": 2, "G": 3, "TV-PG": 4, "PG": 5, "TV-14": 6, "PG-13": 7, "TV-MA": 8, "R": 9, "NC-17": 10, "NR": 11 }
    if ratings.Count() = 0 then return ""
    best = ratings[0]
    for each r in ratings
        a = order[best]
        b = order[r]
        if a = invalid then a = 11
        if b = invalid then b = 11
        if a < b then best = r
    end for
    return best
end function

function tmdbStr(v as dynamic) as string
    if v = invalid then return ""
    t = type(v)
    if t = "roString" or t = "String" then return v
    return ""
end function

function tmdbNames(list as dynamic, field as string) as object
    out = []
    if list = invalid then return out
    for each e in list
        if e <> invalid and type(e) = "roAssociativeArray" then
            n = tmdbStr(e[field])
            if n <> "" then out.Push(n)
        end if
    end for
    return out
end function

function tmdbCast(json as object) as object
    out = []
    credits = json.credits
    if credits = invalid or credits.cast = invalid then return out
    n = 0
    for each e in credits.cast
        if n = 10 then exit for
        n = n + 1
        if tmdbStr(e.name) <> "" and e.character <> invalid and tmdbIdOf(e) <> invalid then out.Push(e.name)
    end for
    return out
end function

sub tmdbNumbers(f as object, json as object)
    if json.vote_average <> invalid then f.va = json.vote_average
    if json.vote_count <> invalid then f.vc = json.vote_count
    if json.popularity <> invalid then f.po = json.popularity
end sub

' Facts kept per title: { id, ov, g, c, dr, va, vc, ce, rt, po, co, kw, pp, bp, rd }.
function tmdbParseMovie(json as object, tmdbId as integer) as object
    f = { id: tmdbId, ov: tmdbStr(json.overview), g: tmdbNames(json.genres, "name"), c: tmdbCast(json), dr: "", ce: "", rt: 0, co: "", kw: [] }
    if json.credits <> invalid and json.credits.crew <> invalid then
        for each crew in json.credits.crew
            if tmdbStr(crew.job) = "Director" and tmdbStr(crew.name) <> "" then
                f.dr = crew.name
                exit for
            end if
        end for
    end if
    if json.release_dates <> invalid and json.release_dates.results <> invalid then
        for each country in json.release_dates.results
            if tmdbStr(country.iso_3166_1) = "US" and country.release_dates <> invalid then
                for each rel in country.release_dates
                    c = tmdbStr(rel.certification)
                    if c <> "" then
                        f.ce = c
                        exit for
                    end if
                end for
                if f.ce <> "" then exit for
            end if
        end for
    end if
    tmdbNumbers(f, json)
    if json.belongs_to_collection <> invalid and type(json.belongs_to_collection) = "roAssociativeArray" then f.co = tmdbStr(json.belongs_to_collection.name)
    if json.keywords <> invalid then f.kw = tmdbNames(json.keywords.keywords, "name")
    f.pp = tmdbStr(json.poster_path)
    f.bp = tmdbStr(json.backdrop_path)
    f.rd = tmdbStr(json.release_date)
    if json.runtime <> invalid then f.rt = Int(json.runtime)
    return f
end function

function tmdbParseShow(json as object, tmdbId as integer) as object
    f = { id: tmdbId, ov: tmdbStr(json.overview), g: tmdbNames(json.genres, "name"), c: tmdbCast(json), dr: "", ce: "", rt: 0, co: "", kw: [] }
    if json.created_by <> invalid and json.created_by.Count() > 0 then f.dr = tmdbStr(json.created_by[0].name)
    us = []
    if json.content_ratings <> invalid and json.content_ratings.results <> invalid then
        for each e in json.content_ratings.results
            if tmdbStr(e.iso_3166_1) = "US" and tmdbStr(e.rating) <> "" then us.Push(e.rating)
        end for
    end if
    f.ce = tmdbMostRestrictive(us)
    tmdbNumbers(f, json)
    if json.keywords <> invalid then f.kw = tmdbNames(json.keywords.results, "name")
    f.pp = tmdbStr(json.poster_path)
    f.bp = tmdbStr(json.backdrop_path)
    f.rd = tmdbStr(json.first_air_date)
    if json.episode_run_time <> invalid and json.episode_run_time.Count() > 0 then f.rt = Int(json.episode_run_time[0])
    return f
end function

' ---------- the client ----------

function tmdbClient(transport as object, apiKey as string) as object
    return { transport: transport, key: apiKey, lastAt: -1 }
end function

function tmdbEscape(s as string) as string
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(s)
    out = ""
    hex = "0123456789ABCDEF"
    for i = 0 to ba.Count() - 1
        b = ba[i]
        if (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b = 45 or b = 46 or b = 95 or b = 126 then
            out = out + Chr(b)
        else
            out = out + "%" + Mid(hex, (b >> 4) + 1, 1) + Mid(hex, (b and 15) + 1, 1)
        end if
    end for
    return out
end function

function tmdbStatus(reply as object) as string
    code = reply.code
    if code >= 200 and code < 300 then return "ok"
    if code = 401 then return "rejected"
    if code = 404 then return "notfound"
    if code = 429 then return "throttled"
    return "unavailable"
end function

' A run ends on a refused key, a rate limit that outlived its retries, or no
' network: what was fetched is kept and the rest waits for the next run.
function tmdbEndsRun(status as string) as boolean
    return status = "rejected" or status = "throttled" or status = "unavailable"
end function

' One GET with pacing and the 429 retries. Returns { status, json }.
function tmdbGetJson(client as object, path as string, query as string) as object
    url = TMDB_API() + path + "?api_key=" + tmdbEscape(client.key)
    if query <> "" then url = url + "&" + query
    attempt = 0
    while true
        tr = client.transport
        if client.lastAt >= 0 then
            wait = TMDB_MIN_INTERVAL_MS() - (tr.nowMs() - client.lastAt)
            if wait > 0 then tr.sleep(wait)
        end if
        client.lastAt = tr.nowMs()
        reply = tr.get(url)
        status = tmdbStatus(reply)
        if status = "throttled" and attempt < TMDB_THROTTLE_RETRIES() then
            waitMs = TMDB_RETRY_DEFAULT_MS()
            if reply.retryAfter <> invalid and reply.retryAfter >= 0 then
                waitMs = reply.retryAfter * 1000
                if waitMs > TMDB_RETRY_MAX_MS() then waitMs = TMDB_RETRY_MAX_MS()
            end if
            tr.sleep(waitMs)
            attempt = attempt + 1
        else
            if status <> "ok" then return { status: status, json: invalid }
            json = invalid
            if reply.body <> invalid and reply.body <> "" then json = ParseJson(reply.body)
            if json = invalid or type(json) <> "roAssociativeArray" then return { status: "malformed", json: invalid }
            return { status: status, json: json }
        end if
    end while
    return { status: "unavailable", json: invalid }
end function

function tmdbKindSpec(kind as string) as object
    if kind = "s" then return { path: "/search/tv", yearParam: "first_air_date_year", titleKey: "name", dateKey: "first_air_date" }
    return { path: "/search/movie", yearParam: "year", titleKey: "title", dateKey: "release_date" }
end function

' MetadataClient::search. Returns { status, id }.
function tmdbSearch(client as object, kind as string, title as string, year as integer, yearInQuery as boolean, prefixMatch as dynamic) as object
    spec = tmdbKindSpec(kind)
    q = "query=" + tmdbEscape(title)
    if yearInQuery and year > 0 then q = q + "&" + spec.yearParam + "=" + year.toStr()
    res = tmdbGetJson(client, spec.path, q)
    if res.status <> "ok" then
        if not yearInQuery and prefixMatch <> invalid and res.status <> "rejected" then return { status: "ok", id: prefixMatch }
        return { status: res.status, id: invalid }
    end if
    results = res.json.results
    if results = invalid or type(results) <> "roArray" then results = []
    candidates = results
    if not yearInQuery then candidates = tmdbNearYear(results, spec.dateKey, year, 1)
    canSearchAgain = yearInQuery and year > 0
    match = tmdbBestMatch(candidates, title, spec.titleKey, spec.dateKey, year, not canSearchAgain)
    if match <> invalid then return { status: "ok", id: match }
    prefix = prefixMatch
    if prefix = invalid and canSearchAgain then prefix = tmdbBestMatch(candidates, title, spec.titleKey, spec.dateKey, year, true)
    if canSearchAgain then return tmdbSearch(client, kind, title, year, false, prefix)
    if prefix <> invalid then return { status: "ok", id: prefix }
    return { status: "notfound", id: invalid }
end function

' Search, then details. Returns { status, facts }.
function tmdbFetch(client as object, kind as string, title as string, year as integer) as object
    found = tmdbSearch(client, kind, title, year, true, invalid)
    if found.status <> "ok" then return { status: found.status, facts: invalid }
    if kind = "s" then
        res = tmdbGetJson(client, "/tv/" + found.id.toStr(), "append_to_response=credits,content_ratings,keywords")
        if res.status <> "ok" then return { status: res.status, facts: invalid }
        return { status: "ok", facts: tmdbParseShow(res.json, found.id) }
    end if
    res = tmdbGetJson(client, "/movie/" + found.id.toStr(), "append_to_response=credits,release_dates,keywords")
    if res.status <> "ok" then return { status: res.status, facts: invalid }
    return { status: "ok", facts: tmdbParseMovie(res.json, found.id) }
end function

' ---------- the cache ----------
'
' { e: { metaKey: { s: "ok"|"none"|"fail", at: epoch s, v: matcher, f: facts } } }

function tmdbDue(entry as dynamic, now as integer) as boolean
    if entry = invalid then return true
    if entry.v = invalid or entry.v < TMDB_MATCHER_VERSION() then
        ' A rematch TMDB failed to answer waits like a failed title.
        if entry.ra <> invalid and entry.ra + TMDB_FAILED_RETRY_DAYS() * 86400 > now then return false
        return true
    end if
    if entry.s = "fail" then return entry.at + TMDB_FAILED_RETRY_DAYS() * 86400 <= now
    if entry.s = "none" then return entry.at + TMDB_UNMATCHED_RETRY_DAYS() * 86400 <= now
    return false
end function

' Applies one fetch result to the cache. A match an older matcher made stays
' when the new one finds nothing better.
sub tmdbStore(cache as object, key as string, result as object, now as integer)
    old = cache.e[key]
    if result.status = "ok" then
        cache.e[key] = { s: "ok", at: now, v: TMDB_MATCHER_VERSION(), f: result.facts }
    else if old <> invalid and old.s = "ok" then
        if result.status = "notfound" then
            old.v = TMDB_MATCHER_VERSION()
        else
            old.ra = now
        end if
    else if result.status = "notfound" then
        cache.e[key] = { s: "none", at: now, v: TMDB_MATCHER_VERSION() }
    else
        cache.e[key] = { s: "fail", at: now, v: TMDB_MATCHER_VERSION() }
    end if
end sub

' The facts the library reads: metaKey -> facts for every match.
function tmdbFacts(cache as object) as object
    out = {}
    for each key in cache.e
        e = cache.e[key]
        if e.s = "ok" and e.f <> invalid then out[key] = e.f
    end for
    return out
end function

' The titles a run asks about, in catalog order: [{ key, kind, title, year }].
function tmdbTargets(cat as object, cache as object, now as integer) as object
    out = []
    for each mv in cat.movies
        key = metaKey("m", mv.title, mv.year)
        if tmdbDue(cache.e[key], now) then out.Push({ key: key, kind: "m", title: mv.title, year: mv.year })
    end for
    for each sh in cat.shows
        key = metaKey("s", sh.title, sh.year)
        if tmdbDue(cache.e[key], now) then out.Push({ key: key, kind: "s", title: sh.title, year: sh.year })
    end for
    return out
end function
