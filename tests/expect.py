"""What the catalog must contain, derived from a fixture spec."""
import hashlib
import os
import re


def sha8(s: str) -> str:
    return hashlib.sha1(s.encode("utf-8")).hexdigest()[:8]


def movie_id(folder: str) -> str:
    return sha8("movie:" + folder.lower())


def episode_id(show_folder: str, s: int, e: int) -> str:
    return sha8(f"ep:{show_folder.lower()}:{s}:{e}")


def title_year(name: str):
    m = re.match(r"^(.*) \((\d{4})\)$", name)
    return (m.group(1), int(m.group(2))) if m else (name, 0)


def expected_movies(spec: list) -> dict:
    """movie id -> facts, the first genre (alphabetically) winning duplicates."""
    folders = {}
    for rel, kind in spec:
        parts = rel.split("/")
        if "MOVIES" not in parts:
            continue
        i = parts.index("MOVIES")
        if len(parts) != i + 4:
            continue
        genre, folder, name = parts[i + 1], parts[i + 2], parts[i + 3]
        folders.setdefault((genre, folder), []).append((name, kind))
    out = {}
    for (genre, folder) in sorted(folders, key=lambda k: (k[0].lower(), k[1].lower())):
        files = folders[(genre, folder)]
        videos = [(n, k) for n, k in files if k in ("mp4", "mkv", "big", "tagged")]
        if not videos:
            continue
        mid = movie_id(folder)
        if mid in out:
            continue
        rank = {"big": 2}
        video = max(videos, key=lambda v: rank.get(v[1], 1))
        base = os.path.splitext(video[0])[0]
        names = {n for n, _ in files}
        title, year = title_year(folder)
        out[mid] = dict(title=title, year=year, genre=genre, video_kind=video[1],
                        fmt="mkv" if video[0].endswith(".mkv") else "mp4",
                        poster="poster.jpg" in names, fanart="fanart.jpg" in names,
                        srt=f"{base}.srt" in names, legacy=sha8(f"MOVIES/{genre}/{folder}/{video[0]}"))
    return out
