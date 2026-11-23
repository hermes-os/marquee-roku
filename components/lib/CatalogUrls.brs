' Where a catalog entry's files are. The one seam between the catalog the
' scanner publishes and everything that draws or plays it: every URL the
' channel uses for a title is made here.

function cuJoin(cat as object, rel as string) as string
    return cat.root + rel
end function

function cuMoviePoster(cat as object, mv as object) as string
    return cuJoin(cat, mv.dir + "/poster.jpg")
end function

function cuMovieFanart(cat as object, mv as object) as string
    if mv.fanart = true then return cuJoin(cat, mv.dir + "/fanart.jpg")
    return ""
end function

function cuMovieVideo(cat as object, mv as object) as string
    return cuJoin(cat, mv.dir + "/" + mv.file)
end function

function cuMovieSubtitle(cat as object, mv as object) as string
    if mv.srt = invalid or mv.srt = "" then return ""
    return cuJoin(cat, mv.dir + "/" + mv.srt)
end function

function cuShowPoster(cat as object, sh as object) as string
    return cuJoin(cat, sh.dir + "/poster.jpg")
end function

function cuShowFanart(cat as object, sh as object) as string
    if sh.fanart = true then return cuJoin(cat, sh.dir + "/fanart.jpg")
    return ""
end function

function cuEpisodeVideo(cat as object, sh as object, ep as object) as string
    return cuJoin(cat, sh.dir + "/" + ep.file)
end function

function cuEpisodeSubtitle(cat as object, sh as object, ep as object) as string
    if ep.srt = invalid or ep.srt = "" then return ""
    return cuJoin(cat, sh.dir + "/" + cuDirOf(ep.file) + ep.srt)
end function

' Wide episode card art: the episode's own .jpg beside the file, then the
' show's fanart, then its poster.
function cuEpisodeThumb(cat as object, sh as object, ep as object) as string
    if ep.th = 1 then
        f = ep.file
        dot = 0
        for i = Len(f) to 1 step -1
            if Mid(f, i, 1) = "." then
                dot = i
                exit for
            end if
        end for
        if dot > 1 then return cuJoin(cat, sh.dir + "/" + Left(f, dot - 1) + ".jpg")
    end if
    if sh.fanart = true then return cuJoin(cat, sh.dir + "/fanart.jpg")
    return cuJoin(cat, sh.dir + "/poster.jpg")
end function

function cuDirOf(path as string) as string
    for i = Len(path) to 1 step -1
        if Mid(path, i, 1) = "/" then return Left(path, i)
    end for
    return ""
end function

' The file date the scanner recorded (seconds), 0 when unknown.
function cuFileDate(entry as object) as integer
    if entry.mt <> invalid then return entry.mt
    return 0
end function
