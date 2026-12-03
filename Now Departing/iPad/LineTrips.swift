//
//  LineTrips.swift
//  Now Departing
//
//  Live trips on one line, kept fresh while a map of it is on screen, and the
//  departures they add up to at any stop.
//

import Foundation

final class LineTripsModel: ObservableObject {
    @Published private(set) var trips: [TrainTrip] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isOffline = false
    private var lineId: String?

    /// Starts on `lineId`, clearing another line's trips.
    func load(lineId: String) {
        if lineId != self.lineId {
            self.lineId = lineId
            trips = []
            lastUpdated = nil
            isOffline = false
        }
        refresh()
    }

    func refresh() {
        guard let lineId else { return }
        MTAFeedService.shared.fetchTrips(lineId: lineId) { [weak self] result in
            guard let self, self.lineId == lineId else { return }
            switch result {
            case .success(let trips):
                self.trips = trips
                self.lastUpdated = Date()
                self.isOffline = false
            case .failure:
                // Keep the trips we have; their times still count down
                self.isOffline = true
            }
        }
    }
}

/// A train due at a stop.
struct StopArrival: Identifiable {
    let id: String
    let time: Date
    let isExpress: Bool
}

extension Array where Element == TrainTrip {
    /// Trains due at `stopId` going `direction` ("N" or "S") after `now`, soonest first.
    func arrivals(at stopId: String, direction: String, after now: Date) -> [StopArrival] {
        compactMap { trip -> StopArrival? in
            guard trip.direction == direction, let time = trip.time(at: stopId), time > now else { return nil }
            return StopArrival(id: trip.id, time: time, isExpress: trip.isExpress)
        }
        .sorted { $0.time < $1.time }
    }
}
