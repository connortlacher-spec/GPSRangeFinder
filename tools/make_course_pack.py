#!/usr/bin/env python3
"""Builds the app's bundled course packs from OpenStreetMap + a curated scorecard config.

    python3 tools/make_course_pack.py            # fetch from the OSM API and write packs
    python3 tools/make_course_pack.py --cache D  # reuse/keep raw downloads in directory D

Data: © OpenStreetMap contributors (ODbL). Uses the main OSM API `map` call (one request per
course, small bbox) — fine for occasional regeneration, not for use from the app.
"""
import json, math, os, sys, urllib.request, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "GPSRangeFinder", "Resources")
WEB_OUT = os.path.join(ROOT, "web", "courses")
HAZARD = {"bunker": "bunker", "water_hazard": "water", "lateral_water_hazard": "water"}


def fetch(bbox, cache_dir, key):
    if cache_dir:
        path = os.path.join(cache_dir, key + ".json")
        if os.path.exists(path):
            return json.load(open(path))
    url = "https://api.openstreetmap.org/api/0.6/map.json?bbox=" + ",".join(str(v) for v in bbox)
    req = urllib.request.Request(url, headers={"User-Agent": "GPSRangeFinder-coursepack/1.0"})
    data = json.loads(urllib.request.urlopen(req, timeout=120).read())
    if cache_dir:
        os.makedirs(cache_dir, exist_ok=True)
        json.dump(data, open(os.path.join(cache_dir, key + ".json"), "w"))
    time.sleep(1)
    return data


def pt(ll):
    return {"latitude": round(ll[0], 7), "longitude": round(ll[1], 7)}


def inside(poly, p):
    y, x = p
    ins, j = False, len(poly) - 1
    for i in range(len(poly)):
        yi, xi = poly[i]; yj, xj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            ins = not ins
        j = i
    return ins


def centroid(r):
    return (sum(p[0] for p in r) / len(r), sum(p[1] for p in r) / len(r))


def build(cfg, data):
    els = data["elements"]
    nodes = {e["id"]: (e["lat"], e["lon"]) for e in els if e["type"] == "node"}
    ways = {e["id"]: e for e in els if e["type"] == "way"}
    ring = lambda w: [nodes[n] for n in w["nodes"] if n in nodes]
    course_id = int(cfg["osm_course"].split("/")[1])
    outline = ring(ways[course_id])
    near_course = lambda r: any(inside(outline, p) for p in r) or inside(outline, centroid(r))

    greens, hazards, fairways, tees = [], [], [], []
    for e in els:
        # Multipolygon fairways: draw each outer member way's ring (web map only).
        if e["type"] == "relation" and e.get("tags", {}).get("golf") == "fairway":
            for m in e.get("members", []):
                if m["type"] == "way" and m.get("role") != "inner" and m["ref"] in ways:
                    r = ring(ways[m["ref"]])
                    if len(r) >= 3 and near_course(r):
                        fairways.append([pt(p) for p in r])
            continue
        if e["type"] != "way":
            continue
        t = e.get("tags", {})
        r = ring(e)
        if len(r) < 3 or not near_course(r):
            continue
        g = t.get("golf")
        if g == "green":
            greens.append({"id": f"way/{e['id']}", "outline": [pt(p) for p in r]})
        elif g == "fairway":
            fairways.append([pt(p) for p in r])
        elif g == "tee":
            tees.append([pt(p) for p in r])
        elif g in HAZARD or t.get("natural") == "water":
            hazards.append({"id": f"way/{e['id']}#0", "kind": HAZARD.get(g, "water"), "outline": [pt(p) for p in r]})

    scenery = build_scenery(els, ways, ring)

    holes = []
    for number, par, hcp, yards in cfg["scorecard"]:
        h = {"number": number, "par": par, "handicap": hcp, "yards": yards}
        mapped = cfg["holes"].get(str(number))
        if mapped:
            assert any(g["id"] == mapped["green"] for g in greens), f"green {mapped['green']} missing"
            h["green"] = mapped["green"]
            h["teeBoxes"] = [pt(centroid(ring(ways[w]))) for w in mapped["tees"]]
        holes.append(h)

    c = centroid(outline)
    return {
        "id": cfg["osm_course"],
        "name": cfg["name"],
        "center": pt(c),
        "note": cfg["note"],
        "teeNames": cfg["tee_names"],
        "attribution": "Course map © OpenStreetMap contributors (ODbL). Scorecard: " + cfg["scorecard_source"] + ".",
        "holes": holes,
        "greens": greens,
        "hazards": hazards,
        # Drawing-only layers for the web app; the iOS decoder ignores them.
        "fairways": fairways,
        "teeAreas": tees,
        "scenery": scenery,
    }


ROADS = {"motorway": "major", "trunk": "major", "primary": "major", "secondary": "major", "tertiary": "major",
         "unclassified": "street", "residential": "street", "service": "service",
         "footway": "path", "path": "path", "cycleway": "path", "track": "path"}


def build_scenery(els, ways, ring):
    """What surrounds the golf features, so the web map can draw the hole the way it looks:
    course boundary, rough, woods, wetland, neighbourhoods, buildings, roads and cart paths.
    Drawing only (web app); 6 decimals (~0.1 m) to keep the file small."""
    sp = lambda r: [[round(p[0], 6), round(p[1], 6)] for p in r]
    out = {k: [] for k in ("boundary", "rough", "woods", "wetland", "residential", "buildings")}
    out["roads"] = []

    def area_kind(t):
        if t.get("leisure") == "golf_course": return "boundary"
        if t.get("golf") == "rough": return "rough"
        if t.get("natural") == "wood" or t.get("landuse") == "forest": return "woods"
        if t.get("natural") in ("wetland", "scrub"): return "wetland"
        if t.get("landuse") == "residential": return "residential"
        if "building" in t: return "buildings"
        return None

    for e in els:
        t = e.get("tags", {})
        k = area_kind(t)
        if e["type"] == "relation" and k:
            for m in e.get("members", []):
                if m["type"] == "way" and m.get("role") != "inner" and m["ref"] in ways:
                    r = ring(ways[m["ref"]])
                    if len(r) >= 3: out[k].append(sp(r))
        elif e["type"] == "way":
            r = ring(e)
            hw = t.get("highway")
            if t.get("golf") == "cartpath" or (hw in ROADS and t.get("area") != "yes"):
                if len(r) >= 2:
                    out["roads"].append({"kind": "path" if t.get("golf") == "cartpath" else ROADS[hw], "line": sp(r)})
            elif k and len(r) >= 3:
                out[k].append(sp(r))
    return out


def main():
    cache = sys.argv[sys.argv.index("--cache") + 1] if "--cache" in sys.argv else None
    config = json.load(open(os.path.join(ROOT, "tools", "trial_courses.json")))
    os.makedirs(OUT, exist_ok=True)
    for cfg in config["courses"]:
        data = fetch(cfg["bbox"], cache, cfg["file"].replace(".json", ""))
        pack = build(cfg, data)
        for out_dir in (OUT, WEB_OUT):
            os.makedirs(out_dir, exist_ok=True)
            # The iOS app draws with Apple's map underneath; scenery is for the web map only.
            body = pack if out_dir == WEB_OUT else {k: v for k, v in pack.items() if k != "scenery"}
            json.dump(body, open(os.path.join(out_dir, cfg["file"]), "w"), separators=(",", ":"))
        mapped = sum(1 for h in pack["holes"] if "green" in h)
        sc = ", ".join(f"{len(v)} {k}" for k, v in pack["scenery"].items())
        print(f"{cfg['file']}: {mapped}/18 holes mapped, {len(pack['greens'])} greens, {len(pack['hazards'])} hazards; scenery: {sc}")


if __name__ == "__main__":
    main()
