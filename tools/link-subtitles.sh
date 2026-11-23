#!/bin/sh
# Give every video the subtitle name minidlna serves.
#
# minidlna offers a video's subtitles only from a file named exactly like the
# video with .srt (Movie (2009).srt). Tape Machine keeps language-tagged
# sidecars (Movie (2009).en.srt). For each video with no <name>.srt, this links
# the English sidecar (.en/.eng/.english), or the only sidecar when there is
# just one, to <name>.srt: a hard link where the disk allows it, else a copy.
# Existing <name>.srt files are never touched. Safe to run again after adding
# titles; minidlna picks the new files up on its next scan.
#
#   sh tools/link-subtitles.sh /path/to/Tape-Machine
set -eu
root="${1:?usage: link-subtitles.sh <library folder>}"

find "$root" -type f \( -iname '*.mp4' -o -iname '*.m4v' -o -iname '*.mov' -o -iname '*.mkv' \) ! -name '._*' |
while IFS= read -r video; do
    base="${video%.*}"
    [ -e "$base.srt" ] && continue
    pick=""
    for cand in "$base.en.srt" "$base.eng.srt" "$base.english.srt" "$base.English.srt"; do
        if [ -f "$cand" ]; then pick="$cand"; break; fi
    done
    if [ -z "$pick" ]; then
        n=0
        for cand in "$base".*.srt; do
            if [ -f "$cand" ]; then n=$((n + 1)); last="$cand"; fi
        done
        if [ "$n" -eq 1 ]; then pick="$last"; fi
    fi
    [ -n "$pick" ] || continue
    ln "$pick" "$base.srt" 2>/dev/null || cp "$pick" "$base.srt"
    echo "linked: $base.srt"
done
