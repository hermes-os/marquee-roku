"""Identity, watch-state migration and the registry budget."""
from brs_runner import run_brs
from expect import episode_id, movie_id, sha8


def test_ids_are_path_free():
    got = run_brs("ids", folder="Amélie 🎬 (2001)", show="Bob's Show", s=1, e=2,
                  v4={"movies": [{"id": "0000aaaa", "dir": "MOVIES/Drama/Amélie 🎬 (2001)"}],
                      "shows": [{"dir": "TV/Bob's Show", "seasons": [{"eps": [{"id": "0000bbbb", "s": 1, "e": 2}]}]}]})
    assert got["movie"] == movie_id("Amélie 🎬 (2001)") == movie_id("AMÉLIE 🎬 (2001)".lower())
    assert got["show"] == sha8("TV/Bob's Show")
    assert got["episode"] == episode_id("Bob's Show", 1, 2)
    assert got["legacy"] == {"0000aaaa": got["movie"], "0000bbbb": got["episode"]}


def test_migration_moves_old_keys_and_keeps_the_newer_entry():
    seed = {"old1": "500|6000|0|100", "old2": "0|1|1|200", "new2": "700|6000|0|300", "other": "1|2|0|5"}
    got = run_brs("watch_migrate", seed=seed, aliases={"old1": "new1", "old2": "new2", "gone": "new3"})
    assert got["moved"] == 2
    assert got["state"] == {"new1": "500|6000|0|100", "new2": "700|6000|0|300", "other": "1|2|0|5"}


def test_watch_state_stays_inside_the_registry_budget():
    # four profiles, each with 1,500 titles of history, through the registry
    got = run_brs("watch_fill", count=1500)
    assert got["bytes"] <= got["budget"] <= 12000
    assert got["entries"] >= 100  # the most recent titles survive
    assert got["newestKept"]
