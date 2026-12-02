//
//  TrainTrips.swift
//  Now Departing
//
//  Whole trips from the live feed: every stop a train has left to make, with its
//  predicted times. iPad's line map places trains with these, and a train's
//  screen shows the stops on its way.
//

import Foundation

/// A train on a line, with the stops it still has to make.
struct TrainTrip: Identifiable, Equatable {
    struct Stop: Equatable {
        /// GTFS parent stop ID, without the direction letter: "127", not "127N".
        let stopId: String
        let time: Date
    }

    /// The feed's trip ID
    let id: String
    /// The feed's route, e.g. "6X" for a diamond-express 6
    let routeId: String
    /// "N" or "S"
    let direction: String
    /// In the order the train makes them
    let stops: [Stop]

    var isExpress: Bool { ExpressRoute.isExpress(routeId) }

    /// The next stop the train makes after `date`.
    func nextStop(after date: Date) -> Stop? {
        stops.first { $0.time > date }
    }

    /// When the train reaches `stopId`, if it still stops there.
    func time(at stopId: String) -> Date? {
        stops.first { $0.stopId == stopId }?.time
    }

    init?(update: GTFSTripUpdate) {
        let stops: [Stop] = update.stopTimeUpdates.compactMap { stopUpdate in
            guard let time = stopUpdate.arrivalTime ?? stopUpdate.departureTime,
                  stopUpdate.stopId.count > 1 else { return nil }
            return Stop(stopId: String(stopUpdate.stopId.dropLast()), time: time)
        }
        guard let lastLetter = update.stopTimeUpdates.first?.stopId.last,
              lastLetter == "N" || lastLetter == "S",
              !stops.isEmpty else { return nil }
        self.id = update.tripId
        self.routeId = update.routeId
        self.direction = String(lastLetter)
        self.stops = stops
    }
}

extension MTAFeedService {
    /// The trips on `lineId` still running, express trips included, optionally in one
    /// direction ("N" or "S"). Uses the same cached feed as arrivals, so asking for
    /// trips and times together costs one request. Calls back on the main thread.
    func fetchTrips(
        lineId: String,
        direction: String? = nil,
        completion: @escaping (Result<[TrainTrip], MTAFeedError>) -> Void
    ) {
        fetchFeed(for: ExpressRoute.baseLine(for: lineId)) { result in
            let now = Date()
            let trips = result.map { updates in
                updates
                    .filter { ExpressRoute.route($0.routeId, servesLine: lineId) }
                    .compactMap(TrainTrip.init(update:))
                    .filter { trip in
                        (direction == nil || trip.direction == direction)
                            && trip.stops.contains { $0.time > now }
                    }
            }
            DispatchQueue.main.async { completion(trips) }
        }
    }
}
