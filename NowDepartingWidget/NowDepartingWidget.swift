//
//  NowDepartingWidget.swift
//  NowDepartingWidget
//
//  Main widget implementation with configurable timeline provider.
//  Users can select which favorite station appears in each widget instance.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Favorite App Entity

struct FavoriteAppEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Favorite Station")
    static var defaultQuery = FavoriteEntityQuery()

    var id: String
    var lineId: String
    var stationName: String
    var stationDisplay: String
    var direction: String
    var stationGtfsStopId: String?

    var displayRepresentation: DisplayRepresentation {
        let line = SubwayLineFactory.line(for: lineId)
        let terminal = TerminalStationsHelper.getToTerminalStation(for: lineId, direction: direction)
        return DisplayRepresentation(
            title: "\(line.label) \(stationDisplay)",
            subtitle: "\(terminal)"
        )
    }
}

struct FavoriteEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [FavoriteAppEntity] {
        let favorites = loadFavorites()
        return identifiers.compactMap { id in
            favorites.first(where: { $0.id == id })?.toAppEntity()
        }
    }

    func suggestedEntities() async throws -> [FavoriteAppEntity] {
        return loadFavorites().map { $0.toAppEntity() }
    }

    func defaultResult() async -> FavoriteAppEntity? {
        return loadFavorites().first?.toAppEntity()
    }

    private func loadFavorites() -> [FavoriteItem] {
        if let sharedDefaults = UserDefaults(suiteName: "group.com.move38.Now-Departing"),
           let data = sharedDefaults.data(forKey: "savedFavorites"),
           let favorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            return favorites
        }
        if let data = UserDefaults.standard.data(forKey: "savedFavorites"),
           let favorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            return favorites
        }
        return []
    }
}

extension FavoriteItem {
    func toAppEntity() -> FavoriteAppEntity {
        FavoriteAppEntity(
            id: id,
            lineId: lineId,
            stationName: stationName,
            stationDisplay: stationDisplay,
            direction: direction,
            stationGtfsStopId: stationGtfsStopId
        )
    }
}

extension FavoriteAppEntity {
    func toFavoriteItem() -> FavoriteItem {
        FavoriteItem(
            lineId: lineId,
            stationName: stationName,
            stationDisplay: stationDisplay,
            direction: direction,
            stationGtfsStopId: stationGtfsStopId
        )
    }
}

// MARK: - Widget Configuration Intent

struct SelectFavoriteIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select Favorite"
    static var description = IntentDescription("Choose which favorite station to display in this widget")

    @Parameter(title: "Station")
    var favorite: FavoriteAppEntity?

    @Parameter(title: "Second Station")
    var secondFavorite: FavoriteAppEntity?

    @Parameter(title: "Third Station")
    var thirdFavorite: FavoriteAppEntity?

    @Parameter(title: "Fourth Station")
    var fourthFavorite: FavoriteAppEntity?

    /// Extra large only: the trains at the station the app last found closest
    @Parameter(title: "Closest Station", default: true)
    var showsClosestStation: Bool

    /// Each size offers only the stations it has room for: one small, two medium,
    /// four large, and three plus the closest station extra large (iPad).
    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemSmall) {
            Summary("Show \(\.$favorite)")
        } otherwise: {
            When(widgetFamily: .equalTo, .systemMedium) {
                Summary("Show \(\.$favorite)") {
                    \.$secondFavorite
                }
            } otherwise: {
                When(widgetFamily: .equalTo, .systemExtraLarge) {
                    Summary("Show \(\.$favorite)") {
                        \.$secondFavorite
                        \.$thirdFavorite
                        \.$showsClosestStation
                    }
                } otherwise: {
                    Summary("Show \(\.$favorite)") {
                        \.$secondFavorite
                        \.$thirdFavorite
                        \.$fourthFavorite
                    }
                }
            }
        }
    }
}

// MARK: - Widget Entry

struct FavoriteTrainData {
    let favoriteItem: FavoriteItem
    let nextTrains: [Date]
    /// Departures in `nextTrains` that are diamond-express trips.
    var expressTrains: Set<Date> = []

    func isExpress(_ departure: Date) -> Bool {
        expressTrains.contains(departure)
    }
}

/// One line and direction at the closest station, for the extra-large widget.
struct NearbyWidgetRow {
    let lineId: String
    let direction: String
    let stationName: String
    let stationDisplay: String
    let gtfsStopId: String?
    let trains: [Date]
    var expressTrains: Set<Date> = []

    func isExpress(_ departure: Date) -> Bool { expressTrains.contains(departure) }

    /// Opens this train in the app, as a favorite's link does.
    var url: URL? {
        FavoriteItem(lineId: lineId, stationName: stationName, stationDisplay: stationDisplay,
                     direction: direction, stationGtfsStopId: gtfsStopId).widgetURL
    }
}

/// The station closest to where the app last looked for nearby trains (iPad only).
struct NearbyWidgetStation {
    let name: String
    let rows: [NearbyWidgetRow]

    /// The same station with only trains still to come at `date`.
    func active(at date: Date) -> NearbyWidgetStation {
        NearbyWidgetStation(name: name, rows: rows.map { row in
            NearbyWidgetRow(lineId: row.lineId, direction: row.direction, stationName: row.stationName,
                            stationDisplay: row.stationDisplay, gtfsStopId: row.gtfsStopId,
                            trains: row.trains.filter { $0 > date }, expressTrains: row.expressTrains)
        })
    }
}

struct TrainEntry: TimelineEntry {
    let date: Date
    let favorites: [FavoriteTrainData]
    let lastUpdated: Date
    let errorMessage: String
    /// Only the extra-large widget fills this
    var nearby: NearbyWidgetStation?
    /// Whether the extra-large widget keeps room for the closest station
    var showsNearby: Bool = true
    /// The extra-large widget's three favorite spots in order; nil where none is picked
    var slots: [FavoriteTrainData?]? = nil

    init(date: Date, favorites: [FavoriteTrainData], lastUpdated: Date, errorMessage: String,
         nearby: NearbyWidgetStation? = nil, showsNearby: Bool = true, slots: [FavoriteTrainData?]? = nil) {
        self.date = date
        self.favorites = favorites
        self.lastUpdated = lastUpdated
        self.errorMessage = errorMessage
        self.nearby = nearby
        self.showsNearby = showsNearby
        self.slots = slots
    }

    /// What the extra-large widget looks like in the gallery: three favorites and
    /// the station they share.
    static func extraLargeSample(at now: Date = Date()) -> TrainEntry {
        func minutes(_ values: [Double]) -> [Date] { values.map { now.addingTimeInterval($0 * 60) } }
        func favorite(_ line: String, _ stop: String, _ direction: String, _ times: [Double]) -> FavoriteTrainData {
            FavoriteTrainData(
                favoriteItem: FavoriteItem(lineId: line, stationName: "Grand Central-42 St",
                                           stationDisplay: "Grand Central-42nd St", direction: direction, stationGtfsStopId: stop),
                nextTrains: minutes(times)
            )
        }
        func row(_ line: String, _ stop: String, _ direction: String, _ times: [Double]) -> NearbyWidgetRow {
            NearbyWidgetRow(lineId: line, direction: direction, stationName: "Grand Central-42 St",
                            stationDisplay: "Grand Central-42nd St", gtfsStopId: stop, trains: minutes(times))
        }
        return TrainEntry(
            date: now,
            favorites: [favorite("5", "631", "N", [3.5, 6.5, 12.5]), favorite("7", "723", "N", [2.5, 6.5, 7.5]), favorite("6", "631", "N", [1.5, 2.5, 4.5])],
            lastUpdated: now,
            errorMessage: "",
            nearby: NearbyWidgetStation(name: "Grand Central-42nd St", rows: [
                row("4", "631", "N", [5.5, 8.5, 12.5]), row("4", "631", "S", [1.5, 9.5, 15.5]),
                row("6", "631", "S", [3.5, 4.5, 11.5]), row("7", "723", "S", [0.5, 3.5, 7.5])
            ])
        )
    }
}

// MARK: - Timeline Provider

struct TrainTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TrainEntry {
        if context.family == .systemExtraLarge { return .extraLargeSample() }
        let now = Date()
        return TrainEntry(
            date: now,
            favorites: [
                FavoriteTrainData(
                    favoriteItem: FavoriteItem(
                        lineId: "1",
                        stationName: "Times Sq-42 St",
                        stationDisplay: "Times Sq-42 St",
                        direction: "N"
                    ),
                    nextTrains: [
                        now.addingTimeInterval(5 * 60),
                        now.addingTimeInterval(12 * 60)
                    ]
                )
            ],
            lastUpdated: now,
            errorMessage: ""
        )
    }

    func snapshot(for configuration: SelectFavoriteIntent, in context: Context) async -> TrainEntry {
        let favorites = loadFavorites()
        let selectedFavorite = resolveSelectedFavorite(from: configuration, allFavorites: favorites)

        if context.isPreview && context.family == .systemExtraLarge {
            return .extraLargeSample()
        } else if context.isPreview {
            let now = Date()
            let favorite = selectedFavorite ?? FavoriteItem(
                lineId: "1",
                stationName: "Times Sq-42 St",
                stationDisplay: "Times Sq-42 St",
                direction: "N"
            )
            return TrainEntry(
                date: now,
                favorites: [
                    FavoriteTrainData(
                        favoriteItem: favorite,
                        nextTrains: [
                            now.addingTimeInterval(5 * 60),
                            now.addingTimeInterval(12 * 60)
                        ]
                    )
                ],
                lastUpdated: now,
                errorMessage: ""
            )
        } else if let favorite = selectedFavorite {
            let (trains, express, error, fetchTime) = await fetchTrainTimesAsync(for: favorite)
            return TrainEntry(
                date: Date(),
                favorites: [FavoriteTrainData(favoriteItem: favorite, nextTrains: trains, expressTrains: express)],
                lastUpdated: fetchTime,
                errorMessage: error
            )
        } else {
            return TrainEntry(
                date: Date(),
                favorites: [],
                lastUpdated: Date(),
                errorMessage: "No favorites set"
            )
        }
    }

    func timeline(for configuration: SelectFavoriteIntent, in context: Context) async -> Timeline<TrainEntry> {
        if context.family == .systemExtraLarge {
            return await extraLargeTimeline(for: configuration)
        }
        let allFavorites = loadFavorites()
        let primaryFavorite = resolveSelectedFavorite(from: configuration, allFavorites: allFavorites)
        let secondFavorite = resolveSecondFavorite(from: configuration, allFavorites: allFavorites)

        guard let primary = primaryFavorite else {
            let entry = TrainEntry(
                date: Date(),
                favorites: [],
                lastUpdated: Date(),
                errorMessage: "No favorites set"
            )
            return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(300)))
        }

        // Fetch train times for primary favorite
        let (primaryTrains, primaryExpress, primaryError, fetchTime) = await fetchTrainTimesAsync(for: primary)

        // Fetch train times for additional favorites if configured
        var secondData: FavoriteTrainData?
        if let second = secondFavorite {
            let (secondTrains, secondExpress, _, _) = await fetchTrainTimesAsync(for: second)
            secondData = FavoriteTrainData(favoriteItem: second, nextTrains: secondTrains, expressTrains: secondExpress)
        }

        let thirdFavorite = resolveThirdFavorite(from: configuration, allFavorites: allFavorites)
        var thirdData: FavoriteTrainData?
        if let third = thirdFavorite {
            let (thirdTrains, thirdExpress, _, _) = await fetchTrainTimesAsync(for: third)
            thirdData = FavoriteTrainData(favoriteItem: third, nextTrains: thirdTrains, expressTrains: thirdExpress)
        }

        let fourthFavorite = resolveFourthFavorite(from: configuration, allFavorites: allFavorites)
        var fourthData: FavoriteTrainData?
        if let fourth = fourthFavorite {
            let (fourthTrains, fourthExpress, _, _) = await fetchTrainTimesAsync(for: fourth)
            fourthData = FavoriteTrainData(favoriteItem: fourth, nextTrains: fourthTrains, expressTrains: fourthExpress)
        }

        let currentDate = Date()

        // Each entry recomputes every favorite's remaining trains for its scheduled
        // display time, so departed trains drop off and the next train becomes primary
        // at exactly the right moment.
        func makeEntry(at date: Date) -> TrainEntry {
            func active(_ trains: [Date]) -> [Date] { trains.filter { $0 > date } }
            func active(_ data: FavoriteTrainData) -> FavoriteTrainData {
                FavoriteTrainData(favoriteItem: data.favoriteItem, nextTrains: active(data.nextTrains), expressTrains: data.expressTrains)
            }
            var favs = [FavoriteTrainData(favoriteItem: primary, nextTrains: active(primaryTrains), expressTrains: primaryExpress)]
            if let second = secondData { favs.append(active(second)) }
            if let third = thirdData { favs.append(active(third)) }
            if let fourth = fourthData { favs.append(active(fourth)) }
            return TrainEntry(
                date: date,
                favorites: favs,
                lastUpdated: fetchTime,
                errorMessage: primaryError
            )
        }

        var entries: [TrainEntry] = [makeEntry(at: currentDate)]

        let allDepartures = Set(
            (primaryTrains
             + (secondData?.nextTrains ?? [])
             + (thirdData?.nextTrains ?? [])
             + (fourthData?.nextTrains ?? [])
            ).filter { $0 > currentDate }
        )
        for departure in allDepartures {
            entries.append(makeEntry(at: departure))
        }

        // The "X min" counts are baked per snapshot, so add an entry each minute while
        // trains remain. Capped at 90 minutes to stay well under WidgetKit's entry
        // limits (~130 entries worst case vs. the unbounded per-train loops this replaces).
        if let lastDeparture = allDepartures.max() {
            let horizon = min(currentDate.addingTimeInterval(90 * 60), lastDeparture)
            var minuteDate = currentDate.addingTimeInterval(60)
            while minuteDate < horizon {
                entries.append(makeEntry(at: minuteDate))
                minuteDate += 60
            }
        }

        // WidgetKit requires entries in ascending chronological order.
        entries.sort { $0.date < $1.date }

        // Refresh with fresh MTA data periodically. The pre-baked entries keep the display
        // accurate meanwhile; requesting more often just burns the widget refresh budget.
        let refreshDate = currentDate.addingTimeInterval(15 * 60)
        return Timeline(entries: entries, policy: .after(refreshDate))
    }

    // MARK: - Extra Large

    /// The extra-large widget's timeline. Each of its three spots shows the favorite
    /// picked for it, or stays empty when none is; with nothing picked at all, it
    /// starts with the first three favorites.
    private func extraLargeTimeline(for configuration: SelectFavoriteIntent) async -> Timeline<TrainEntry> {
        let allFavorites = loadFavorites()
        let picked: [FavoriteItem?] = [configuration.favorite, configuration.secondFavorite, configuration.thirdFavorite].map { entity in
            entity.map { entity in allFavorites.first { $0.id == entity.id } ?? entity.toFavoriteItem() }
        }
        let chosen: [FavoriteItem?] = picked.allSatisfy { $0 == nil }
            ? (0..<3).map { allFavorites.indices.contains($0) ? allFavorites[$0] : nil }
            : picked

        var slots: [FavoriteTrainData?] = []
        var fetchTime = Date()
        for favorite in chosen {
            guard let favorite else { slots.append(nil); continue }
            let (trains, express, _, fetched) = await fetchTrainTimesAsync(for: favorite)
            fetchTime = min(fetchTime, fetched)
            slots.append(FavoriteTrainData(favoriteItem: favorite, nextTrains: trains, expressTrains: express))
        }
        var nearbyStation: NearbyWidgetStation?
        if configuration.showsClosestStation {
            nearbyStation = await fetchNearbyStation()
        }

        let now = Date()
        func makeEntry(at date: Date) -> TrainEntry {
            let active = slots.map { slot in
                slot.map { FavoriteTrainData(favoriteItem: $0.favoriteItem, nextTrains: $0.nextTrains.filter { $0 > date }, expressTrains: $0.expressTrains) }
            }
            return TrainEntry(
                date: date,
                favorites: active.compactMap { $0 },
                lastUpdated: fetchTime,
                errorMessage: "",
                nearby: nearbyStation?.active(at: date),
                showsNearby: configuration.showsClosestStation,
                slots: active
            )
        }

        // An entry at each departure and each minute, as for the other sizes
        let departures = Set((slots.compactMap { $0 }.flatMap(\.nextTrains) + (nearbyStation?.rows.flatMap(\.trains) ?? []))
            .filter { $0 > now })
        var entries = [makeEntry(at: now)] + departures.map(makeEntry(at:))
        if let last = departures.max() {
            var minute = now.addingTimeInterval(60)
            while minute < min(now.addingTimeInterval(90 * 60), last) {
                entries.append(makeEntry(at: minute))
                minute += 60
            }
        }
        entries.sort { $0.date < $1.date }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60)))
    }

    // MARK: - Favorite Resolution

    private func resolveSelectedFavorite(from configuration: SelectFavoriteIntent, allFavorites: [FavoriteItem]) -> FavoriteItem? {
        if let selected = configuration.favorite {
            // Try to find the matching favorite in the current list (in case it was updated)
            if let match = allFavorites.first(where: { $0.id == selected.id }) {
                return match
            }
            // Fall back to the entity data
            return selected.toFavoriteItem()
        }
        // Default to first favorite
        return allFavorites.first
    }

    private func resolveSecondFavorite(from configuration: SelectFavoriteIntent, allFavorites: [FavoriteItem]) -> FavoriteItem? {
        guard let selected = configuration.secondFavorite else { return nil }
        if let match = allFavorites.first(where: { $0.id == selected.id }) {
            return match
        }
        return selected.toFavoriteItem()
    }

    private func resolveThirdFavorite(from configuration: SelectFavoriteIntent, allFavorites: [FavoriteItem]) -> FavoriteItem? {
        guard let selected = configuration.thirdFavorite else { return nil }
        if let match = allFavorites.first(where: { $0.id == selected.id }) {
            return match
        }
        return selected.toFavoriteItem()
    }

    private func resolveFourthFavorite(from configuration: SelectFavoriteIntent, allFavorites: [FavoriteItem]) -> FavoriteItem? {
        guard let selected = configuration.fourthFavorite else { return nil }
        if let match = allFavorites.first(where: { $0.id == selected.id }) {
            return match
        }
        return selected.toFavoriteItem()
    }

    // MARK: - Data Loading

    private func loadFavorites() -> [FavoriteItem] {
        if let sharedDefaults = UserDefaults(suiteName: "group.com.move38.Now-Departing"),
           let data = sharedDefaults.data(forKey: "savedFavorites"),
           let favorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            return favorites
        }
        if let data = UserDefaults.standard.data(forKey: "savedFavorites"),
           let favorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            return favorites
        }
        return []
    }

    /// The station closest to where the app last fetched Nearby, with fresh times for
    /// up to four of its lines and directions. The widget can't find the person
    /// itself, so it follows the app. Nil until the app has looked.
    private func fetchNearbyStation() async -> NearbyWidgetStation? {
        guard let snapshot = ArrivalSnapshotStore.lastNearby(), !snapshot.arrivals.isEmpty else { return nil }
        let groups = Dictionary(grouping: snapshot.arrivals) { $0.complexId ?? $0.stationName }
        func distance(_ arrivals: [MTANearbyArrival]) -> Double { arrivals.map(\.distanceInMeters).min() ?? .infinity }
        guard let nearest = groups.values.min(by: { distance($0) < distance($1) }),
              let closest = nearest.min(by: { $0.distanceInMeters < $1.distanceInMeters }) else { return nil }

        let order = SubwayLineFactory.allLines.map(\.id)
        func rank(_ arrival: MTANearbyArrival) -> (Int, String) {
            (order.firstIndex(of: ExpressRoute.baseLine(for: arrival.routeId)) ?? order.count, arrival.direction)
        }
        var seen = Set<String>()
        var platforms: [MTANearbyArrival] = []
        for arrival in nearest.sorted(by: { rank($0) < rank($1) }) {
            if seen.insert(ExpressRoute.baseLine(for: arrival.routeId) + arrival.direction).inserted {
                platforms.append(arrival)
            }
        }

        var rows: [NearbyWidgetRow] = []
        for platform in platforms.prefix(4) {
            let lineId = ExpressRoute.baseLine(for: platform.routeId)
            let station = Station(display: platform.stationDisplay, name: platform.stationName, gtfsStopId: platform.gtfsStopId)
            // Without service, fall back to what the app saw
            let arrivals = await fetchArrivals(routeId: lineId, station: station, direction: platform.direction)
                ?? snapshot.arrivals
                    .filter { ExpressRoute.baseLine(for: $0.routeId) == lineId && $0.direction == platform.direction && $0.gtfsStopId == platform.gtfsStopId }
                    .map { MTAArrival(time: $0.arrivalTime, routeId: $0.routeId) }
            rows.append(NearbyWidgetRow(
                lineId: lineId,
                direction: platform.direction,
                stationName: platform.stationName,
                stationDisplay: platform.stationDisplay,
                gtfsStopId: platform.gtfsStopId,
                trains: arrivals.map(\.time),
                expressTrains: Set(arrivals.filter(\.isExpress).map(\.time))
            ))
        }
        return NearbyWidgetStation(name: closest.stationDisplay, rows: rows)
    }

    private func fetchArrivals(routeId: String, station: Station, direction: String) async -> [MTAArrival]? {
        await withCheckedContinuation { continuation in
            MTAFeedService.shared.fetchTrainArrivals(routeId: routeId, station: station, direction: direction) { result in
                if case .success(let arrivals) = result {
                    continuation.resume(returning: arrivals)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Fetches arrival times for a favorite station via the MTA GTFS-RT feed (async wrapper).
    private func fetchTrainTimesAsync(for favorite: FavoriteItem) async -> (trains: [Date], express: Set<Date>, errorMessage: String, fetchTime: Date) {
        await withCheckedContinuation { continuation in
            let fetchTime = Date()
            let station = Station(
                display: favorite.stationDisplay,
                name: favorite.stationName,
                gtfsStopId: favorite.stationGtfsStopId
            )

            MTAFeedService.shared.fetchTrainArrivals(
                routeId: favorite.lineId,
                station: station,
                direction: favorite.direction
            ) { result in
                switch result {
                case .success(let arrivals):
                    if arrivals.isEmpty {
                        continuation.resume(returning: ([], [], "No trains", fetchTime))
                    } else {
                        let express = Set(arrivals.filter(\.isExpress).map(\.time))
                        continuation.resume(returning: (arrivals.map(\.time), express, "", fetchTime))
                    }
                case .failure(let error):
                    // Without service (underground, say), fall back to the last times the
                    // app or widget saw here; the entry's "updated" time shows their age.
                    if let snapshot = ArrivalSnapshotStore.load(routeId: favorite.lineId, stopId: favorite.stationGtfsStopId, direction: favorite.direction) {
                        let express = Set(snapshot.arrivals.filter(\.isExpress).map(\.time))
                        continuation.resume(returning: (snapshot.arrivals.map(\.time), express, "", snapshot.fetchedAt))
                    } else {
                        continuation.resume(returning: ([], [], error.localizedDescription, fetchTime))
                    }
                }
            }
        }
    }
}

// MARK: - Widget Configuration

struct NowDepartingWidget: Widget {
    let kind: String = "NowDepartingWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectFavoriteIntent.self, provider: TrainTimelineProvider()) { entry in
            NowDepartingWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Now Departing")
        .description("See train times for your favorite station")
        // Extra large is iPad's alone; iPhone leaves it out of the gallery
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

// MARK: - Widget Bundle

@main
struct NowDepartingWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowDepartingWidget()
        NowDepartingWidgetLiveActivity()
    }
}
