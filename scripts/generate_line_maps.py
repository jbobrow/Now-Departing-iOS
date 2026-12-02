#!/usr/bin/env python3
"""
generate_line_maps.py
---------------------
Works out each line's shape, branches included, from the MTA's static
schedule, for the iPad's route maps. Writes Now Departing/lineMaps.json, which
ships inside the app; Shared/stations.json is left alone, because every
installed app downloads that file and expects its current shape.

Usage (from the repo root):
    python3 scripts/generate_line_maps.py [--gtfs scripts/gtfs.zip]

Output: "runs", by line, the line drawn as runs of stops, each a list of GTFS
parent stop IDs from stations.json, north end first. A line without branches is
one run; the 5, for example, is a trunk plus a run for each branch. Consecutive
runs meet at a shared stop. And "boroughs", each stop's borough from the MTA's
Stations.csv (M, Bx, Bk, Q, SI), for grouping a line's stations.

How: every scheduled trip on the line is reduced to the stops that line has in
stations.json. Stop patterns run by fewer than MIN_TRIPS trips a week are
dropped. The remaining patterns' consecutive stops become edges; an edge that
jumps over stops the line also reaches another way is dropped (an express run
over local track the line also draws); and the graph is cut into runs at every
junction.
"""

import argparse
import csv
import io
import json
import zipfile
from collections import Counter, defaultdict

MIN_TRIPS = 3
# Route IDs in the schedule that belong to another line in the app
ROUTE_LINE = {"5X": "5", "6X": "6", "7X": "7", "FX": "F"}


def read_csv(z, name):
    with z.open(name) as f:
        yield from csv.DictReader(io.TextIOWrapper(f, encoding="utf-8-sig"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--gtfs", default="scripts/gtfs.zip")
    ap.add_argument("--stations", default="Shared/stations.json")
    ap.add_argument("--station-list", default="scripts/Stations.csv")
    ap.add_argument("--output", default="Now Departing/lineMaps.json")
    args = ap.parse_args()

    stations = json.load(open(args.stations))
    order = {line: {s["gtfsStopId"]: i for i, s in enumerate(stops) if s.get("gtfsStopId")}
             for line, stops in stations.items()}

    z = zipfile.ZipFile(args.gtfs)
    trip_line = {}
    for t in read_csv(z, "trips.txt"):
        line = ROUTE_LINE.get(t["route_id"], t["route_id"])
        if line in order:
            trip_line[t["trip_id"]] = line

    stops_by_trip = defaultdict(list)
    for st in read_csv(z, "stop_times.txt"):
        if st["trip_id"] in trip_line:
            stops_by_trip[st["trip_id"]].append((int(st["stop_sequence"]), st["stop_id"][:-1]))

    patterns = defaultdict(Counter)
    for trip, stops in stops_by_trip.items():
        line = trip_line[trip]
        known = order[line]
        seq = [stop for _, stop in sorted(stops) if stop in known]
        seq = [s for i, s in enumerate(seq) if i == 0 or s != seq[i - 1]]
        if len(seq) < 2:
            continue
        # One direction: north end first, by stations.json's order
        if known[seq[0]] > known[seq[-1]]:
            seq.reverse()
        patterns[line][tuple(seq)] += 1

    result = {}
    for line in stations:
        counts = patterns.get(line)
        if not counts:
            continue
        edges = set()
        for seq, n in counts.items():
            if n < MIN_TRIPS:
                continue
            for a, b in zip(seq, seq[1:]):
                edges.add(tuple(sorted((a, b))))
        edges = drop_shortcuts(edges, order[line])
        result[line] = runs(edges, order[line])

    boroughs = {}
    with open(args.station_list, encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            boroughs[row["GTFS Stop ID"]] = row["Borough"]
    drawn = {s for rs in result.values() for r in rs for s in r}
    boroughs = {stop: boroughs[stop] for stop in sorted(drawn) if stop in boroughs}

    with open(args.output, "w") as f:
        json.dump({"runs": result, "boroughs": boroughs}, f, indent=1)
        f.write("\n")
    for line, rs in result.items():
        missing = set(order[line]) - {s for r in rs for s in r}
        print(f"{line}: {len(rs)} run(s), {sum(len(r) for r in rs)} stops"
              + (f", not drawn: {sorted(missing)}" if missing else ""))


def neighbors(edges):
    adj = defaultdict(set)
    for a, b in edges:
        adj[a].add(b)
        adj[b].add(a)
    return adj


def drop_shortcuts(edges, order):
    """Drops an edge that jumps over stops when the line also reaches its far
    end through those stops: an express run over local track drawn anyway. Only
    stops listed between the edge's two ends count, so a branch's own track is
    never taken for a shortcut."""
    kept = set(edges)
    for edge in sorted(edges, key=lambda e: -abs(order[e[0]] - order[e[1]])):
        a, b = sorted(edge, key=lambda s: order[s])
        lo, hi = order[a], order[b]
        if hi - lo < 2:
            continue
        rest = kept - {edge}
        adj = neighbors(rest)
        between = lambda s: lo <= order[s] <= hi
        frontier, seen = {a}, {a}
        while frontier:
            frontier = {n for f in frontier for n in adj[f] if between(n)} - seen
            if b in frontier:
                kept = rest
                break
            seen |= frontier
    return kept


def runs(edges, order):
    """Cuts the graph into runs between junctions and ends, each north end first."""
    adj = neighbors(edges)
    stops_at = lambda s: len(adj[s])
    used, result = set(), []
    starts = sorted((s for s in adj if stops_at(s) != 2), key=lambda s: order[s])
    for start in starts:
        for nxt in sorted(adj[start], key=lambda s: order[s]):
            if tuple(sorted((start, nxt))) in used:
                continue
            run, prev, cur = [start], start, nxt
            used.add(tuple(sorted((start, nxt))))
            while True:
                run.append(cur)
                if stops_at(cur) != 2:
                    break
                after = next(n for n in adj[cur] if n != prev)
                used.add(tuple(sorted((cur, after))))
                prev, cur = cur, after
            if order[run[0]] > order[run[-1]]:
                run.reverse()
            result.append(run)
    # A loop with no junctions or ends would be left out; the subway has none
    result.sort(key=lambda r: order[r[0]])
    return result


if __name__ == "__main__":
    main()
