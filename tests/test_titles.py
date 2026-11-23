"""Episode numbers and titles from file names (and season folders)."""
from brs_runner import run_brs

CASES = [
    ("Bob's Show - S01E02 - Second.720p.WEB-DL.x264", (1, 2), "Second"),
    ("Foster's Home for Imaginary Friends - 1x00 - House of Bloo's", (1, 0), "House of Bloo's"),
    ("Show - S01E00 - 1x00 - Pilot", (1, 0), "Pilot"),
    ("show.s02e05.the.title.1080p.hevc", (2, 5), "the title"),
    ("Bluey S01 E03 Hotel", (1, 3), "Hotel"),
    ("Show - S01E04", (1, 4), "Episode 4"),
    ("Show 2x07 - Seventh", (2, 7), "Seventh"),
    ("Big Show - S01E200 - Part 200", (1, 200), "Part 200"),
    ("Concert 1920x1080 remux", None, None),
    ("Just A Title", None, None),
]


def test_episode_tokens_and_titles():
    got = run_brs("titles", names=[c[0] for c in CASES])
    for (name, token, title), g in zip(CASES, got):
        assert (None if g["token"] is None else (g["token"]["s"], g["token"]["e"])) == token, name
        if title is not None:
            assert g["title"] == title, name


def test_season_folders():
    names = ["Season 1", "season 02", "Season10", "  Season 3 ", "Specials", "Season One", "Seasons 1-3"]
    got = [g["season"] for g in run_brs("titles", names=names)]
    assert got == [1, 2, 10, 3, -1, -1, -1]
