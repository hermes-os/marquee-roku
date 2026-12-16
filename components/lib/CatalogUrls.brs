' Where a catalog entry's files are. The one seam between the catalog
' CatalogTask publishes (components/Library.brs, catalog v5) and everything
' that draws or plays it: every URL the channel uses for a title is made here.
'
' The catalog's URL fields are paths on the media server's origin (cat.root);
' "" means the library has no such file. A field that is already absolute
' stays as it is, and so does a /api/v1 picture ("mqart:<rid>:<kind>",
' components/ArtTask.brs). A /api/v1 title's video is its stream path
' without credentials: the player asks for a ticket before it opens it.

function cuJoin(cat as object, rel as dynamic) as string
    if rel = invalid or rel = "" then return ""
    if LCase(Left(rel, 7)) = "http://" or LCase(Left(rel, 8)) = "https://" then return rel
    ' a /api/v1 server's picture, fetched with the token by ArtTask
    if Left(rel, 6) = "mqart:" then return rel
    return cat.root + rel
end function

function cuMoviePoster(cat as object, mv as object) as string
    return cuJoin(cat, mv.poster)
end function

function cuMovieFanart(cat as object, mv as object) as string
    return cuJoin(cat, mv.fanart)
end function

function cuMovieVideo(cat as object, mv as object) as string
    return cuJoin(cat, mv.video)
end function

function cuMovieSubtitle(cat as object, mv as object) as string
    return cuJoin(cat, mv.srt)
end function

function cuShowPoster(cat as object, sh as object) as string
    return cuJoin(cat, sh.poster)
end function

function cuShowFanart(cat as object, sh as object) as string
    return cuJoin(cat, sh.fanart)
end function

function cuEpisodeVideo(cat as object, ep as object) as string
    return cuJoin(cat, ep.video)
end function

function cuEpisodeSubtitle(cat as object, ep as object) as string
    return cuJoin(cat, ep.srt)
end function

' The episode's own <name>.jpg at full size, "" when it has none; the card
' then falls back to the show's fanart, then its poster (libBuild).
function cuEpisodeThumb(cat as object, ep as object) as string
    return cuJoin(cat, ep.thumb)
end function

' How the player streams the file: "mkv" or "mp4", or "hls" for a container
' the TV does not open, which a /api/v1 server converts.
function cuFormat(entry as object) as string
    if entry.fmt = "mkv" or entry.fmt = "hls" then return entry.fmt
    return "mp4"
end function

' The file date the server reported (seconds), 0 when unknown.
function cuFileDate(entry as object) as integer
    if entry.mt <> invalid then return entry.mt
    return 0
end function
