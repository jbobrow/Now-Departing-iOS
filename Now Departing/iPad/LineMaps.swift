//
//  LineMaps.swift
//  Now Departing
//
//  Each line's shape, branches included, and each stop's borough, from
//  lineMaps.json, which scripts/generate_line_maps.py builds from the MTA's
//  schedule and station list.
//

import Foundation

enum LineMaps {
    private struct File: Decodable {
        /// By line: runs of GTFS parent stop IDs, north end first. Runs meet at a shared stop.
        let runs: [String: [[String]]]
        /// By stop: "M", "Bx", "Bk", "Q" or "SI"
        let boroughs: [String: String]
    }

    private static let file: File? = {
        guard let url = Bundle.main.url(forResource: "lineMaps", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(File.self, from: data)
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
        guard let runs = file?.runs[lineId] else { return [stations] }
        let mapped = runs.map { run in run.compactMap { byStop[$0] } }.filter { $0.count > 1 }
        return mapped.isEmpty ? [stations] : mapped
    }

    /// The borough a station is in, spelled out, if known.
    static func borough(of station: Station) -> String? {
        guard let stopId = station.gtfsStopId, let code = file?.boroughs[stopId] else { return nil }
        switch code {
        case "M": return "Manhattan"
        case "Bx": return "The Bronx"
        case "Bk": return "Brooklyn"
        case "Q": return "Queens"
        case "SI": return "Staten Island"
        default: return nil
        }
    }
}
