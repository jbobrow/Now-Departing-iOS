//
//  TrainDetailView.swift
//  Now Departing
//
//  One train at one station, iPad's way (E1): a big countdown with the trains
//  after it, the trains on their way drawn on the line, and the other direction
//  a tap away.
//

import SwiftUI
import Combine
import MapKit

struct TrainDetailView: View {
    let line: SubwayLine
    let station: Station

    @State private var direction: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var favoritesManager: FavoritesManager
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager
    @EnvironmentObject var locationManager: LocationManager

    @StateObject private var times = TimesViewModeliOS()
    @StateObject private var trips = LineTripsModel()
    @State private var showingAlerts = false
    @State private var countedForReview = false
    @State private var now = Date()
    /// Taller than wide: the stops on the way get the room under the countdown
    @State private var isTall = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(line: SubwayLine, station: Station, direction: String) {
        self.line = line
        self.station = station
        self._direction = State(initialValue: direction)
    }

    private var otherDirection: String { direction == "N" ? "S" : "N" }
    private var stopKey: String { LineMapCanvas.key(station) }

    private var favorite: FavoriteItem? {
        favoritesManager.favorites.first {
            $0.lineId == line.id && $0.stationName == station.name && $0.direction == direction
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            if sizeClass == .compact {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 28) {
                        countdown
                        otherDirectionCard
                    }
                    .padding(.bottom, 24)
                }
            } else if isTall {
                countdownTop
                onItsWay
                    .padding(.top, 28)
                // Side by side where there's room; on a narrower screen (iPhone Duo)
                // the other direction sits above the two buttons
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: 16) {
                        actions
                            .frame(minWidth: 420, maxWidth: .infinity, alignment: .leading)
                        otherDirectionCard
                            .frame(width: 380)
                    }
                    VStack(spacing: 12) {
                        otherDirectionCard
                        actions
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 40) {
                    countdown
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 16) {
                        onItsWay
                        otherDirectionCard
                    }
                    .frame(width: 380)
                }
            }
        }
        .padding(.horizontal, sizeClass == .compact ? 20 : 40)
        .padding(.top, 16)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: Bool.self) { $0.size.height > $0.size.width } action: { isTall = $0 }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .swipeBackEnabled()
        .onChange(of: scenePhase) { _, phase in
            // Nothing refreshes in the background; back on screen, it's fresh at once
            if phase == .active {
                times.startFetchingTimes(for: line, station: station, direction: direction)
                trips.refresh()
            } else if phase == .background {
                times.stopFetchingTimes()
            }
        }
        .onAppear {
            // Opening a train means they're checking a departure: don't ask now
            ReviewPrompter.shared.cancelPendingRequest()
            times.startFetchingTimes(for: line, station: station, direction: direction)
            serviceAlertsManager.fetchAlerts()
        }
        .onDisappear {
            ReviewPrompter.shared.cancelPendingRequest()
            times.stopFetchingTimes()
        }
        .onChange(of: direction) { _, newDirection in
            times.clearTimes()
            times.startFetchingTimes(for: line, station: station, direction: newDirection)
        }
        .onReceive(times.$departures) { departures in
            // Live times for the train they wanted: what the app is for
            if !departures.isEmpty, !countedForReview, !times.isOffline {
                countedForReview = true
                ReviewPrompter.shared.recordSignificantEvent()
            }
        }
        .task(id: line.id) {
            trips.load(lineId: line.id)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                if scenePhase == .active { trips.refresh() }
            }
        }
        .onReceive(timer) { now = $0 }
        // The stop list and the other direction come from the line's trips: take
        // them from the same copy of the feed as the countdown, as it lands
        .onReceive(times.$lastUpdated.dropFirst()) { _ in trips.refresh() }
        .sheet(isPresented: $showingAlerts) {
            ServiceAlertsSheet(alerts: serviceAlertsManager.alerts(for: line.id), line: line)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            BackButtons { dismiss() }
            Spacer(minLength: 8)
            if serviceAlertsManager.hasActiveAlerts(for: line.id) {
                Button {
                    showingAlerts = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("Service Change")
                    }
                    .font(DashboardStyle.bold(15))
                    .foregroundStyle(DashboardStyle.alertYellow)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(Capsule().fill(DashboardStyle.alertYellow.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Countdown

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            countdownTop
            Spacer(minLength: 24)
            actions
        }
    }

    private var heroSize: CGFloat {
        DashboardWidth.isPad || sizeClass == .compact ? 160 : 112
    }

    /// The station, the direction, and the big countdown with the trains after it
    private var countdownTop: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                DashboardLineBullet(line: line, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(station.display)
                        .font(DashboardStyle.bold(30))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Button {
                        switchDirection()
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(LocationBasedDirectionHelper.getContextualDestination(for: line.id, direction: direction, currentLocation: locationManager.location)) · \(DirectionHelper.getToTerminalStation(for: line.id, direction: direction, stationDataManager: stationDataManager))")
                                .font(DashboardStyle.regular(17))
                                .foregroundStyle(DashboardStyle.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Label("Switch", systemImage: "arrow.left.arrow.right")
                                .font(DashboardStyle.bold(13))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Switch to the other direction")
                }
            }

            // The countdown sits close under the station, with room around it
            // rather than filling the screen
            HStack(alignment: .center, spacing: 20) {
                if let first = upcoming.first, first.isExpress {
                    ExpressDiamond(color: line.bg_color, size: 30)
                }
                Text(heroText)
                    // Smaller on iPhone Duo's inside, where "Now" at full size crowds the
                    // column and "12 min" would shrink to fit anyway
                    .font(DashboardStyle.bold(heroSize))
                    .tracking(heroSize * -0.025)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 48)
            .padding(.bottom, 8)
            .id("hero-\(direction)")

            // Up to five of the trains after it, as many as fit across
            ViewThatFits(in: .horizontal) {
                ForEach([5, 4, 3, 2, 1], id: \.self) { count in
                    nextTrains(count)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            if let note = TimeFormatter.updatedNote(lastUpdated: times.lastUpdated, isOffline: times.isOffline, currentTime: now) {
                Text(note)
                    .font(DashboardStyle.regular(15))
                    .foregroundStyle(DashboardStyle.secondary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 14)
            }
        }
    }

    private func nextTrains(_ count: Int) -> some View {
        // In step with the smaller countdown on iPhone Duo's inside
        let small = heroSize < 160
        return HStack(spacing: small ? 8 : 10) {
            ForEach(Array(upcoming.dropFirst().prefix(count).enumerated()), id: \.offset) { _, train in
                HStack(spacing: 6) {
                    if train.isExpress {
                        ExpressDiamond(color: line.bg_color, size: 10)
                    }
                    Text(TimeFormatter.formatAdditionalTime(train.time, currentTime: now))
                        .font(DashboardStyle.bold(small ? 18 : 22))
                        .monospacedDigit()
                        .fixedSize()
                }
                .padding(.horizontal, small ? 13 : 16)
                .frame(height: small ? 36 : 44)
                .background(Capsule().fill(DashboardStyle.card))
            }
        }
        .fixedSize()
    }

    private var actions: some View {
        HStack(spacing: 14) {
            ActionButton(title: "Get Directions", systemImage: "figure.walk") {
                openDirections()
            }
            ActionButton(
                title: favorite == nil ? "Add to Favorites" : "In Favorites",
                systemImage: favorite == nil ? "heart" : "heart.fill",
                isOn: favorite != nil
            ) {
                toggleFavorite()
            }
        }
        .frame(maxWidth: 640)
    }

    /// The trains still to come, read against the same clock and by the same
    /// rounding as the stop list and the other direction, so one train never
    /// shows two different times on this page
    private var upcoming: [MTAArrival] {
        times.departures.filter { $0.time > now }.sorted { $0.time < $1.time }
    }

    private var heroText: String {
        if let first = upcoming.first {
            return TimeFormatter.formatArrivalTime(first.time, currentTime: now, fullText: true)
        }
        if times.loading { return " " }
        return times.isOffline ? "Offline" : "No trains"
    }

    // MARK: - On its way

    /// The stops before this one on the way trains come, with the trains on them.
    private var onItsWay: some View {
        let stops = upstreamStops
        let arriving = arrivingTrains(along: stops)
        return VStack(alignment: .leading, spacing: 8) {
            Text("ON ITS WAY")
                .font(DashboardStyle.medium(13))
                .tracking(0.6)
                .foregroundStyle(DashboardStyle.secondary)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    let all = [station] + stops
                    ForEach(Array(all.enumerated()), id: \.offset) { index, stop in
                        OnItsWayRow(
                            line: line,
                            name: stop.display,
                            isStation: index == 0,
                            isFirst: index == 0,
                            isLast: index == stops.count,
                            train: arriving[LineMapCanvas.key(stop)]
                        )
                        if let next = all.at(index + 1), let border = BoroughBorder.between(stop, next, line: line) {
                            border
                        }
                    }
                }
                // Room inside the scroll's edges for the pulse at this station
                .padding(.leading, 18)
                .padding(.top, 18)
                .padding(.bottom, 40)
            }
            .overlay(alignment: .bottom) { ColumnBottomFade(height: 50) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Stops before this one, nearest first, on the way trains in this direction
    /// come. Where branches join, follows the branch with trains coming.
    private var upstreamStops: [Station] {
        let runs = LineMaps.runs(for: line.id, stations: stationDataManager.stations(for: line.id) ?? [])
        let coming = Set(trips.trips.filter { $0.direction == direction && $0.time(at: stopKey) != nil }
            .compactMap { $0.nextStop(after: now)?.stopId })
        var result: [Station] = []
        var visited: Set<String> = [stopKey]
        var current = stopKey
        while result.count < 16 {
            let options = Self.neighbors(of: current, comingFrom: direction, in: runs).filter { !visited.contains(LineMapCanvas.key($0)) }
            guard !options.isEmpty else { break }
            let pick = options.max { a, b in
                Self.reach(from: a, direction: direction, runs: runs, hits: coming) < Self.reach(from: b, direction: direction, runs: runs, hits: coming)
            } ?? options[0]
            current = LineMapCanvas.key(pick)
            visited.insert(current)
            // Walk through stops the line skips at this hour, like an express's
            // late-night locals, without listing them
            if pick.isScheduled() { result.append(pick) }
        }
        return result
    }

    /// The stops a train in `direction` could have just left to reach `key`. Runs
    /// list stops north end first, so a northbound train comes from further down.
    private static func neighbors(of key: String, comingFrom direction: String, in runs: [[Station]]) -> [Station] {
        runs.compactMap { run in
            guard let index = run.firstIndex(where: { LineMapCanvas.key($0) == key }) else { return nil }
            let before = direction == "N" ? index + 1 : index - 1
            return run.indices.contains(before) ? run[before] : nil
        }
    }

    /// How many of `hits` lie along the way back from `station`, to pick a branch.
    private static func reach(from station: Station, direction: String, runs: [[Station]], hits: Set<String>) -> Int {
        var count = 0
        var frontier = [station]
        var seen = Set<String>()
        for _ in 0..<20 {
            var next: [Station] = []
            for stop in frontier {
                let key = LineMapCanvas.key(stop)
                guard seen.insert(key).inserted else { continue }
                if hits.contains(key) { count += 1 }
                next += neighbors(of: key, comingFrom: direction, in: runs)
            }
            guard !next.isEmpty else { break }
            frontier = next
        }
        return count
    }

    /// Trains coming to this station, by the stop each is heading for next, with
    /// how long until it gets here.
    private func arrivingTrains(along stops: [Station]) -> [String: OnItsWayRow.Train] {
        let shown = Set(([station] + stops).map(LineMapCanvas.key))
        var result: [String: OnItsWayRow.Train] = [:]
        for trip in trips.trips where trip.direction == direction {
            guard let time = trip.time(at: stopKey), time > now,
                  let next = trip.nextStop(after: now), shown.contains(next.stopId),
                  result[next.stopId] == nil else { continue }
            result[next.stopId] = OnItsWayRow.Train(
                text: TimeFormatter.formatArrivalTime(time, currentTime: now, fullText: true),
                isExpress: trip.isExpress
            )
        }
        return result
    }

    // MARK: - Other direction

    private var otherDirectionCard: some View {
        let arrivals = trips.trips.arrivals(at: stopKey, direction: otherDirection, after: now)
        return Button {
            switchDirection()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Other direction")
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                    Text(LocationBasedDirectionHelper.getContextualDestination(for: line.id, direction: otherDirection, currentLocation: locationManager.location))
                        .font(DashboardStyle.bold(17))
                        .lineLimit(1)
                    Text(DirectionHelper.getToTerminalStation(for: line.id, direction: otherDirection, stationDataManager: stationDataManager))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 7) {
                        if let first = arrivals.first, first.isExpress {
                            ExpressDiamond(color: line.bg_color, size: 9)
                        }
                        Text(arrivals.first.map { TimeFormatter.formatArrivalTime($0.time, currentTime: now, fullText: true) } ?? "—")
                            .font(DashboardStyle.bold(22))
                            .monospacedDigit()
                    }
                    Text(arrivals.dropFirst().prefix(2).map { TimeFormatter.formatAdditionalTime($0.time, currentTime: now) }.joined(separator: ", "))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DashboardStyle.card))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows this direction instead")
    }

    // MARK: - Actions

    private func switchDirection() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.easeInOut(duration: 0.3)) {
            direction = otherDirection
        }
    }

    private func openDirections() {
        guard let coordinate = station.coordinate else { return }
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        mapItem.name = station.display
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    private func toggleFavorite() {
        if let favorite {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            favoritesManager.removeFavorite(favorite: favorite)
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            favoritesManager.addFavorite(
                lineId: line.id,
                stationName: station.name,
                stationDisplay: station.display,
                direction: direction,
                gtfsStopId: station.gtfsStopId
            )
            // Saving a trip is a calm, deliberate moment, so it's when we ask
            ReviewPrompter.shared.recordSignificantEvent(promptIfAppropriate: true)
        }
    }
}

// MARK: - Pieces

/// One stop on the way, on a continuous line: this station at the top, ringed,
/// and a train marker where one is heading.
struct OnItsWayRow: View {
    struct Train {
        let text: String
        let isExpress: Bool
    }

    let line: SubwayLine
    let name: String
    let isStation: Bool
    let isFirst: Bool
    let isLast: Bool
    let train: Train?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                // The line runs through every row, joining the stops
                Rectangle()
                    .fill(line.bg_color)
                    .frame(width: 6)
                    .padding(.top, isFirst ? 22 : 0)
                    .padding(.bottom, isLast ? 22 : 0)
                if isStation {
                    PulseRing(color: line.bg_color, size: 20)
                }
                Circle()
                    .fill(Color.white)
                    .frame(width: isStation ? 20 : 12, height: isStation ? 20 : 12)
                    .overlay(Circle().strokeBorder(line.bg_color, lineWidth: isStation ? 5 : 3))
            }
            .frame(width: 24)

            Text(name)
                .font(isStation ? DashboardStyle.bold(17) : DashboardStyle.regular(15))
                .foregroundStyle(isStation ? Color.white : Color(white: 0.9))
                .lineLimit(1)

            Spacer(minLength: 8)

            if let train {
                TrainPill(line: line, isExpress: train.isExpress, text: train.text)
            }
        }
        .frame(height: 44)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.leading, 36)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "‹ Back", the way out of every iPad screen.
struct BackPill: View {
    var title: String = "Back"
    /// Just the arrow, where there's no room for the word
    var arrowOnly = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                if !arrowOnly {
                    Text(title)
                        .font(DashboardStyle.medium(15))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(.leading, arrowOnly ? 0 : 12)
            .padding(.trailing, arrowOnly ? 0 : 16)
            .frame(minWidth: 44)
            .frame(height: 44)
            .background(Capsule().fill(DashboardStyle.fill))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// A wide button under the countdown.
struct ActionButton: View {
    let title: String
    let systemImage: String
    var isOn: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(DashboardStyle.bold(17))
                .foregroundStyle(isOn ? Color.pink : Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DashboardStyle.card))
        }
        .buttonStyle(.plain)
    }
}
