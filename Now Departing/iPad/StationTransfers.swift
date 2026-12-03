//
//  StationTransfers.swift
//  Now Departing
//
//  The other lines you can change to at a station, from the MTA's station
//  complexes: platforms joined underground share a complex ID.
//

import Foundation

extension StationDataManager {
    /// Lines other than `lineId` that stop in `station`'s complex at `date`, in
    /// the app's line order: the 4 at Astor Place only counts late at night.
    /// Shuttles aren't in the station data, so they never appear.
    func transfers(at station: Station, from lineId: String, at date: Date = Date()) -> [String] {
        guard let complexId = station.complexId else { return [] }
        return SubwayLineFactory.allLines.map(\.id).filter { id in
            guard id != lineId, let stations = stationsByLine[id] else { return false }
            return stations.contains { $0.complexId == complexId && $0.isScheduled(at: date) }
        }
    }
}
