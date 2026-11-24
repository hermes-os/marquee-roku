#!/usr/bin/env python3
"""Builds data/bandersnatch.json, the story map the channel plays
Black Mirror: Bandersnatch by, from the fan-made Netflix map.

    python3 tools/gen_story_map.py /path/to/BandersnatchInteractive

The source is github.com/mohetios/BandersnatchInteractive (MIT; its LICENSE
ships beside the map as data/LICENSE.BandersnatchInteractive):
  SegmentMap.js    segment start and end times on the 5:12:14 all-segments
                   master, default next segments, credits and story ends
  bandersnatch.js  Netflix's interactiveVideoMoments: the moments of each
                   segment (choice points, state impressions, actions), the
                   preconditions and the segment groups
  en.js            the English choice labels

The map keeps only what the channel plays by, in short keys (see
components/lib/Story.brs for how each is read):

  match     how the channel knows the film: normalized titles, year, and the
            master's length in seconds with a tolerance
  runtime   the film's nominal length in seconds (Netflix lists 90 minutes),
            what progress and the details page count against
  vars      the persistent state with its starting values, in a fixed order
  segs      id -> { s, e (ms), n default next, cr credits, fin story end }
  moments   segment id -> moments by start time:
              { k: "i", s, e, when, set }           state impression
              { k: "c", id, s, e, show, hide, d, now, set, ch, code, ok, fail }
                                                    choice point
              { k: "a", s, e, a }                   action (exitToPostPlay)
            a choice: { l label, seg | g segment group, set }
  groups    segment group -> entries: "seg", { seg, when }, { g, when }
  pre       precondition id -> condition (Netflix's own form)

Keys are short and never BrightScript keywords (`if`, `end`, `next`), so the
channel reads them with dot syntax.
"""
import json
import os
import re
import sys

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "bandersnatch.json")
MASTER_SECONDS = 18734.24
VIDEO_ID = "80988062"


def load_js(path: str, name: str):
    with open(path, encoding="utf-8-sig") as f:
        text = f.read()
    text = re.sub(r"^\s*" + name + r"\s*=", "", text).strip().rstrip(";")
    return json.loads(text)


def state_of(impression):
    if not impression or impression.get("type") != "userState":
        return None
    persistent = (impression.get("data") or {}).get("persistent") or {}
    return persistent or None


def build(src: str) -> dict:
    seg_map = load_js(os.path.join(src, "SegmentMap.js"), "SegmentMap")
    bv = load_js(os.path.join(src, "bandersnatch.js"), "bandersnatch")["videos"][VIDEO_ID]["interactiveVideoMoments"]["value"]
    labels = load_js(os.path.join(src, "en.js"), "en")

    master_ms = int(round(MASTER_SECONDS * 1000))
    segs = {}
    for sid, seg in seg_map["segments"].items():
        out = {"s": seg["startTimeMs"], "e": seg.get("endTimeMs") or master_ms, "n": seg.get("defaultNext") or ""}
        if seg.get("credits"):
            out["cr"] = 1
        if seg.get("storyEnd"):
            out["fin"] = 1
        segs[sid] = out

    moments = {}
    for sid, items in bv["momentsBySegment"].items():
        out = []
        for m in items:
            kind = m["type"]
            if kind == "notification:playbackImpression":
                o = {"k": "i", "s": m["startMs"], "e": m["endMs"]}
                if m.get("precondition") is not None:
                    o["when"] = m["precondition"]
                o["set"] = state_of(m.get("impressionData")) or {}
            elif kind == "notification:action":
                o = {"k": "a", "s": m["startMs"], "e": m["endMs"], "a": m["action"]["type"]}
            elif kind.startswith("scene:"):
                cfg = m.get("config") or {}
                o = {
                    "k": "c", "id": m["id"], "s": m["startMs"], "e": m["endMs"],
                    "show": m["uiDisplayMS"], "hide": m["uiHideMS"], "d": m["defaultChoiceIndex"],
                    "now": not cfg.get("disableImmediateSceneTransition", False),
                }
                assert m.get("precondition") is None, f"a choice point with a precondition: {sid}"
                s = state_of(m.get("impressionData"))
                if s:
                    o["set"] = s
                choices = []
                for c in m["choices"]:
                    ch = {"l": labels.get(m["id"], {}).get(c["id"]) or c.get("text") or ""}
                    if c.get("segmentId"):
                        ch["seg"] = c["segmentId"]
                    elif c.get("sg"):
                        ch["g"] = c["sg"]
                    s = state_of(c.get("impressionData"))
                    if s:
                        ch["set"] = s
                    choices.append(ch)
                o["ch"] = choices
                if kind == "scene:cs_bs_phone":
                    cfg_in = m["inputConfig"]
                    o["code"] = cfg_in["sequence"]
                    ids = [c["id"] for c in m["choices"]]
                    o["ok"] = ids.index(cfg_in["successSegmentId"])
                    o["fail"] = ids.index(cfg_in["failSegmentId"])
                else:
                    assert all(ch["l"] for ch in choices), f"a choice without a label: {sid}"
            else:
                raise SystemExit(f"unknown moment type {kind} in {sid}")
            out.append(o)
        out.sort(key=lambda o: o["s"])  # stable: equal starts keep Netflix's order
        moments[sid] = out

    groups = {}
    for name, entries in bv["segmentGroups"].items():
        out = []
        for v in entries:
            if isinstance(v, str):
                out.append(v)
                continue
            o = {}
            if "segment" in v:
                o["seg"] = v["segment"]
            if "segmentGroup" in v:
                o["g"] = v["segmentGroup"]
            if "precondition" in v:
                o["when"] = v["precondition"]
            out.append(o)
        groups[name] = out

    variables = [[k, v] for k, v in bv["stateHistory"].items()]
    # The saved story keeps each variable in one character (Story.brs,
    # storyEncode): booleans as 0/1, the string values as their one letter.
    for m in [o for items in moments.values() for o in items]:
        for s in [m.get("set") or {}] + [c.get("set") or {} for c in m.get("ch", [])]:
            for k, v in s.items():
                assert k in bv["stateHistory"], f"unknown variable {k}"
                assert isinstance(v, bool) or (isinstance(v, str) and len(v) == 1 and v not in "01"), f"{k}={v!r}"

    return {
        "about": "Black Mirror: Bandersnatch segment and choice map from github.com/mohetios/BandersnatchInteractive "
                 "(MIT, Copyright (c) 2019 Ali Zemani; see LICENSE.BandersnatchInteractive). "
                 "Built by tools/gen_story_map.py.",
        "v": 1,
        "title": "Black Mirror: Bandersnatch",
        "match": {"titles": ["black mirror bandersnatch", "bandersnatch"], "year": 2018,
                  "duration": MASTER_SECONDS, "tolerance": 10},
        "runtime": 5400,
        "initial": seg_map["initialSegment"],
        "vars": variables,
        "segs": segs,
        "moments": moments,
        "groups": groups,
        "pre": bv["preconditions"],
    }


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    story = build(sys.argv[1])
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(story, f, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
        f.write("\n")
    print(f"{OUT}: {os.path.getsize(OUT)} bytes, {len(story['segs'])} segments")
    return 0


if __name__ == "__main__":
    sys.exit(main())
