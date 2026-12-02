//
//  LineMaps.swift
//  Now Departing
//
//  Each line's shape, branches included, from lineMaps.json, which
//  scripts/generate_line_maps.py builds from the MTA's schedule.
//

import Foundation

enum LineMaps {
    /// By line: runs of GTFS parent stop IDs, north end first. Runs meet at a shared stop.
    private static let runsByLine: [String: [[String]]] = {
        guard let url = Bundle.main.url(forResource: "lineMaps", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let runs = try? JSONDecoder().decode([String: [[String]]].self, from: data) else {
            return [:]
        }
        return runs
    }()

    /// `stations` (one line's, from stations.json) arranged as the line runs, a list
    /// per branch. A line missing from the file comes back as one run.
    static func runs(for lineId: String, stations: [Station]) -> [[Station]] {
        var byStop: [String: Station] = [:]
        for station in stations {
            if let stopId = station.gtfsStopId, byStop[stopId] == nil {
                byStop[stopId] = station
            }
        }
        guard let runs = runsByLine[lineId] else { return [stations] }
        let mapped = runs.map { run in run.compactMap { byStop[$0] } }.filter { $0.count > 1 }
        return mapped.isEmpty ? [stations] : mapped
    }
}
