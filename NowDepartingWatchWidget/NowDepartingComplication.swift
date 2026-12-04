//
//  NowDepartingComplication.swift
//  NowDepartingWatchWidget
//
//  The watch face complications: one train's line and its next departures, in
//  every accessory family. Each shows the favorite picked for it, or follows the
//  train last opened on the watch (the first favorite until one has been).
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Favorite Entity

struct ComplicationFavoriteEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Favorite Station")
    static var defaultQuery = ComplicationFavoriteQuery()

    var id: String
    var lineId: String
    var stationName: String
    var stationDisplay: String
    var direction: String
    var stationGtfsStopId: String?

    init(_ favorite: FavoriteItem, id: String? = nil) {
        self.id = id ?? favorite.id
        lineId = favorite.lineId
        stationName = favorite.stationName
        stationDisplay = favorite.stationDisplay
        direction = favorite.direction
        stationGtfsStopId = favorite.stationGtfsStopId
    }

    /// The choice that follows the train last opened on the watch instead of naming
    /// a favorite. It's always offered, so there's something to pick before any
    /// favorite is saved.
    static let lastViewed = ComplicationFavoriteEntity(
        FavoriteItem(lineId: "", stationName: "", stationDisplay: "", direction: ""), id: "last-viewed")

    var isLastViewed: Bool { id == Self.lastViewed.id }

    var favoriteItem: FavoriteItem {
        FavoriteItem(lineId: lineId, stationName: stationName, stationDisplay: stationDisplay,
                     direction: direction, stationGtfsStopId: stationGtfsStopId)
    }

    var displayRepresentation: DisplayRepresentation {
        if isLastViewed {
            return DisplayRepresentation(title: "Last Viewed", subtitle: "The train you last opened")
        }
        return DisplayRepresentation(
            title: "\(lineId) \(stationDisplay)",
            subtitle: "\(TerminalStationsHelper.getToTerminalStation(for: lineId, direction: direction))"
        )
    }
}

struct ComplicationFavoriteQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ComplicationFavoriteEntity] {
        let favorites = ComplicationData.favorites()
        return identifiers.compactMap { id in
            id == ComplicationFavoriteEntity.lastViewed.id
                ? .lastViewed
                : favorites.first { $0.id == id }.map { ComplicationFavoriteEntity($0) }
        }
    }

    func suggestedEntities() async throws -> [ComplicationFavoriteEntity] {
        [.lastViewed] + ComplicationData.favorites().map { ComplicationFavoriteEntity($0) }
    }

    func defaultResult() async -> ComplicationFavoriteEntity? {
        .lastViewed
    }
}

struct ComplicationFavoriteIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select Favorite"
    static var description = IntentDescription("Choose which favorite station this complication shows")

    @Parameter(title: "Station")
    var favorite: ComplicationFavoriteEntity?

    init() {}

    init(favorite: ComplicationFavoriteEntity) {
        self.favorite = favorite
    }
}

// MARK: - Entry

struct ComplicationEntry: TimelineEntry {
    enum Status {
        case ok
        /// The feed answered with no trains for this stop
        case noTrains
        /// The feed couldn't be reached and nothing saved is still to come
        case offline
    }

    let date: Date
    /// Nil when there's no favorite and no train has been opened yet
    let train: FavoriteItem?
    /// Departures still to come at `date`, soonest first
    let departures: [Date]
    var expressDepartures: Set<Date> = []
    var status: Status = .ok

    static func sample(at now: Date = Date(), train: FavoriteItem? = nil) -> ComplicationEntry {
        ComplicationEntry(
            date: now,
            train: train ?? FavoriteItem(lineId: "1", stationName: "Times Sq-42 St", stationDisplay: "Times Sq-42 St",
                                         direction: "N", stationGtfsStopId: "127"),
            departures: [5.5, 12.5, 19.5].map { now.addingTimeInterval($0 * 60) }
        )
    }
}

// MARK: - Data

enum ComplicationData {
    static func favorites() -> [FavoriteItem] {
        guard let data = UserDefaults(suiteName: "group.com.move38.Now-Departing")?.data(forKey: "savedFavorites"),
              let favorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) else { return [] }
        return favorites
    }

    /// The train a complication shows: the favorite picked for it (as it is now,
    /// if it's still saved), else the train last opened, else the first favorite.
    static func train(for configuration: ComplicationFavoriteIntent) -> FavoriteItem? {
        let all = favorites()
        if let picked = configuration.favorite, !picked.isLastViewed {
            return all.first { $0.id == picked.id } ?? picked.favoriteItem
        }
        return LastViewedTrain.load() ?? all.first
    }

    /// This train's arrivals: what the app fetched in the last minute, else the
    /// feed, else the last times saved here while they're still to come.
    static func arrivals(for train: FavoriteItem) async -> (arrivals: [MTAArrival], status: ComplicationEntry.Status) {
        let saved = ArrivalSnapshotStore.load(routeId: train.lineId, stopId: train.stationGtfsStopId, direction: train.direction)
        if let saved, Date().timeIntervalSince(saved.fetchedAt) < 60 {
            return (saved.arrivals, .ok)
        }
        let station = Station(display: train.stationDisplay, name: train.stationName, gtfsStopId: train.stationGtfsStopId)
        return await withCheckedContinuation { continuation in
            MTAFeedService.shared.fetchTrainArrivals(routeId: train.lineId, station: station, direction: train.direction) { result in
                switch result {
                case .success(let arrivals):
                    continuation.resume(returning: (arrivals, arrivals.isEmpty ? .noTrains : .ok))
                case .failure:
                    // Saved times are absolute, so they still count down correctly
                    if let saved {
                        continuation.resume(returning: (saved.arrivals, .ok))
                    } else {
                        continuation.resume(returning: ([], .offline))
                    }
                }
            }
        }
    }
}

// MARK: - Timeline Provider

struct ComplicationProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        .sample()
    }

    func snapshot(for configuration: ComplicationFavoriteIntent, in context: Context) async -> ComplicationEntry {
        let train = ComplicationData.train(for: configuration)
        // The face gallery shows the person's own train with sample times
        if context.isPreview { return .sample(train: train) }
        guard let train else { return ComplicationEntry(date: Date(), train: nil, departures: []) }
        let (arrivals, status) = await ComplicationData.arrivals(for: train)
        return ComplicationEntry(date: Date(), train: train, departures: arrivals.map(\.time),
                                 expressDepartures: Set(arrivals.filter(\.isExpress).map(\.time)), status: status)
    }

    func timeline(for configuration: ComplicationFavoriteIntent, in context: Context) async -> Timeline<ComplicationEntry> {
        let now = Date()
        guard let train = ComplicationData.train(for: configuration) else {
            // Nothing to show until the app saves a favorite or opens a train,
            // and either reloads the complications when it does
            return Timeline(entries: [ComplicationEntry(date: now, train: nil, departures: [])], policy: .after(now.addingTimeInterval(60 * 60)))
        }

        let (arrivals, status) = await ComplicationData.arrivals(for: train)
        let times = arrivals.map(\.time).filter { $0 > now }.sorted()
        let express = Set(arrivals.filter(\.isExpress).map(\.time))

        func entry(at date: Date) -> ComplicationEntry {
            ComplicationEntry(date: date, train: train, departures: times.filter { $0 > date },
                              expressDepartures: express, status: status)
        }

        // "X min" is baked into each entry, so there's an entry at every moment the
        // text a family shows would change: as each train it shows crosses a minute,
        // and as each leaves.
        let shown = context.family == .accessoryRectangular ? 3 : context.family == .accessoryCorner ? 2 : 1
        let horizon = now.addingTimeInterval(60 * 60)
        var dates: Set<Date> = [now]
        for time in times {
            var date = time
            while date > now {
                if date < horizon { dates.insert(date) }
                date -= 60
            }
        }
        var entries: [ComplicationEntry] = []
        var lastMinutes: [Int]?
        for date in dates.sorted() {
            let next = entry(at: date)
            let minutes = next.departures.prefix(shown).map { Int($0.timeIntervalSince(date)) / 60 }
            if minutes != lastMinutes {
                entries.append(next)
                lastMinutes = minutes
            }
        }
        // Predictions an hour old aren't worth showing; if no reload has come by
        // then, say so rather than keep counting down.
        if let last = times.last, last >= horizon {
            entries.append(ComplicationEntry(date: horizon, train: train, departures: [], status: .ok))
        }

        // Fresh times every 15 minutes; sooner when there was nothing to show, or
        // when the trains run out first
        var refresh = now.addingTimeInterval(status == .ok ? 15 * 60 : 5 * 60)
        if let last = times.last { refresh = min(refresh, max(last, now.addingTimeInterval(5 * 60))) }
        return Timeline(entries: entries, policy: .after(refresh))
    }

    /// The choices older watches offer when adding the complication (newer ones ask
    /// for a favorite instead): the train last viewed, then one per favorite.
    func recommendations() -> [AppIntentRecommendation<ComplicationFavoriteIntent>] {
        let top = AppIntentRecommendation(intent: ComplicationFavoriteIntent(favorite: .lastViewed), description: "Last Viewed")
        return [top] + ComplicationData.favorites().map { favorite in
            let terminal = TerminalStationsHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction)
            return AppIntentRecommendation(
                intent: ComplicationFavoriteIntent(favorite: ComplicationFavoriteEntity(favorite)),
                description: "\(favorite.lineId) · \(favorite.stationDisplay) \(terminal)"
            )
        }
    }
}

// MARK: - Widget

struct NowDepartingComplication: Widget {
    /// Also named in the watch app's ComplicationController, which moves
    /// ClockKit complications from older versions over to this one.
    static let kind = "NowDepartingComplication"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: ComplicationFavoriteIntent.self, provider: ComplicationProvider()) { entry in
            ComplicationEntryView(entry: entry)
        }
        .configurationDisplayName("Next Train")
        .description("The next trains at a favorite station")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct NowDepartingWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowDepartingComplication()
    }
}
