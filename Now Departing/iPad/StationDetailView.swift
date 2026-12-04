//
//  StationDetailView.swift
//  Now Departing
//
//  A station, iPad's way (E2): every line that stops there with both directions
//  side by side, its service changes, and the stations around it.
//

import SwiftUI
import Combine
import MapKit

/// One line's platform within a station complex.
struct StationPlatform: Identifiable {
    var id: String { line.id }
    let line: SubwayLine
    let station: Station

    /// Every line stopping in `station`'s complex, in the app's line order.
    static func all(at station: Station, in manager: StationDataManager) -> [StationPlatform] {
        SubwayLineFactory.allLines.compactMap { line -> StationPlatform? in
            guard let stations = manager.stations(for: line.id),
                  let match = stations.first(where: { candidate in
                      if let complex = station.complexId, candidate.complexId == complex { return true }
                      if let stop = station.gtfsStopId, candidate.gtfsStopId == stop { return true }
                      return false
                  }) else { return nil }
            return StationPlatform(line: line, station: match)
        }
    }
}

/// Departures for every line and direction at a station, kept fresh while it's open.
final class StationArrivalsModel: ObservableObject {
    @Published private(set) var arrivals: [String: [MTAArrival]] = [:]
    @Published private(set) var loaded: Set<String> = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isOffline = false

    static func key(_ lineId: String, _ direction: String) -> String { "\(lineId)|\(direction)" }

    func refresh(_ platforms: [StationPlatform]) {
        for platform in platforms {
            for direction in ["N", "S"] {
                let key = Self.key(platform.line.id, direction)
                MTAFeedService.shared.fetchTrainArrivals(
                    routeId: platform.line.id,
                    station: platform.station,
                    direction: direction
                ) { [weak self] result in
                    guard let self else { return }
                    switch result {
                    case .success(let list):
                        self.arrivals[key] = list
                        self.lastUpdated = Date()
                        self.isOffline = false
                    case .failure:
                        self.isOffline = true
                    }
                    self.loaded.insert(key)
                }
            }
        }
    }
}

struct StationDetailView: View {
    let station: Station

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager
    @EnvironmentObject var locationManager: LocationManager

    @StateObject private var model = StationArrivalsModel()
    @State private var alertLine: SubwayLine?
    /// Too narrow for the side column, as in portrait
    @State private var isNarrow = false
    /// iPhone Duo folded: one direction per row, and the title over its button
    @State private var isSlim = false
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var platforms: [StationPlatform] { StationPlatform.all(at: station, in: stationDataManager) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                BackButtons { dismiss() }
                Spacer()
            }
            titleRow
            if sizeClass == .compact || isNarrow {
                // Portrait and narrow windows: the lines get the full width, the
                // service changes and nearby stations follow
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 28) {
                        lineRows
                        if sizeClass == .compact {
                            aside
                        } else {
                            // Side by side, so the width under the lines isn't left empty
                            HStack(alignment: .top, spacing: 40) {
                                alsoNearby.frame(maxWidth: .infinity, alignment: .topLeading)
                                serviceChanges.frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            } else {
                HStack(alignment: .top, spacing: 40) {
                    ScrollView(.vertical, showsIndicators: false) {
                        lineRows.padding(.bottom, 40)
                    }
                    .overlay(alignment: .bottom) { ColumnBottomFade(height: 50) }
                    ScrollView(.vertical, showsIndicators: false) {
                        aside.padding(.bottom, 24)
                    }
                    .frame(width: 360)
                }
            }
        }
        .padding(.horizontal, sizeClass == .compact ? 20 : 40)
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: Bool.self) { $0.size.width < 1150 } action: { isNarrow = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 500 } action: { isSlim = $0 }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .swipeBackEnabled()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh(platforms) }
        }
        .task(id: station.id) {
            model.refresh(platforms)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                if scenePhase == .active { model.refresh(platforms) }
            }
        }
        .onReceive(timer) { now = $0 }
        .sheet(item: $alertLine) { line in
            ServiceAlertsSheet(alerts: serviceAlertsManager.alerts(for: line.id), line: line)
        }
    }

    // MARK: - Title

    @ViewBuilder
    private var titleRow: some View {
        if isSlim {
            VStack(alignment: .leading, spacing: 12) {
                titleText
                directionsButton
            }
        } else {
            HStack(alignment: .center, spacing: 16) {
                titleText
                Spacer(minLength: 16)
                directionsButton
            }
        }
    }

    private var titleText: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(station.display)
                .font(DashboardStyle.bold(30))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                if let meters = distance(to: station) {
                    Text(Self.distanceText(meters) + " ·")
                    WalkTime.format(WalkTime.estimatedSeconds(meters))
                    Text("·")
                }
                if let note = TimeFormatter.updatedNote(lastUpdated: model.lastUpdated, isOffline: model.isOffline, currentTime: now) {
                    Text(note).monospacedDigit()
                }
            }
            .font(DashboardStyle.regular(15))
            .foregroundStyle(DashboardStyle.secondary)
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private var directionsButton: some View {
        if station.coordinate != nil {
            Button {
                openDirections()
            } label: {
                Label("Get Directions", systemImage: "figure.walk")
                    .font(DashboardStyle.bold(15))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Capsule().fill(DashboardStyle.fill))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Lines

    private var lineRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(platforms) { platform in
                HStack(alignment: .center, spacing: 16) {
                    DashboardLineBullet(
                        line: platform.line,
                        size: 56,
                        showsAlert: serviceAlertsManager.hasActiveAlerts(for: platform.line.id)
                    )
                    // Side by side with room for both; one over the other without
                    let directions = isSlim
                        ? AnyLayout(VStackLayout(spacing: 10))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                    directions {
                        ForEach(["N", "S"], id: \.self) { direction in
                            directionBox(platform, direction: direction)
                        }
                    }
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(DashboardStyle.rule).frame(height: 1)
                }
            }
        }
    }

    private func directionBox(_ platform: StationPlatform, direction: String) -> some View {
        let key = StationArrivalsModel.key(platform.line.id, direction)
        let upcoming = (model.arrivals[key] ?? []).filter { $0.time.timeIntervalSince(now) > -30 }
        let line = platform.line
        return NavigationLink(value: NavigationRoute.times(line, platform.station, direction)) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocationBasedDirectionHelper.getContextualDestination(for: line.id, direction: direction, currentLocation: locationManager.location))
                        .font(DashboardStyle.bold(17))
                        .lineLimit(1)
                    Text(DirectionHelper.getToTerminalStation(for: line.id, direction: direction, stationDataManager: stationDataManager))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 7) {
                        if let first = upcoming.first, first.isExpress {
                            ExpressDiamond(color: line.bg_color, size: 9)
                        }
                        Text(upcoming.first.map { TimeFormatter.formatArrivalTime($0.time, currentTime: now, fullText: true) }
                             ?? (model.loaded.contains(key) ? "No trains" : " "))
                            .font(upcoming.isEmpty ? DashboardStyle.regular(15) : DashboardStyle.bold(22))
                            .foregroundStyle(upcoming.isEmpty ? DashboardStyle.secondary : Color.white)
                            .monospacedDigit()
                    }
                    Text(upcoming.dropFirst().prefix(2).map { TimeFormatter.formatAdditionalTime($0.time, currentTime: now) }.joined(separator: ", "))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DashboardStyle.card))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Aside

    private var aside: some View {
        VStack(alignment: .leading, spacing: 24) {
            serviceChanges
            alsoNearby
        }
    }

    @ViewBuilder
    private var serviceChanges: some View {
        let changed = platforms.filter { serviceAlertsManager.hasActiveAlerts(for: $0.line.id) }
        if !changed.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(changed) { platform in
                    Button {
                        alertLine = platform.line
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            DashboardLineBullet(line: platform.line, size: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Service change")
                                    .font(DashboardStyle.bold(15))
                                Text(serviceAlertsManager.alerts(for: platform.line.id).first?.headerText ?? "")
                                    .font(DashboardStyle.regular(13))
                                    .foregroundStyle(DashboardStyle.secondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.white)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(DashboardStyle.alertYellow.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var alsoNearby: some View {
        let nearby = NearbyStation.around(station, in: stationDataManager, limit: 4)
        if !nearby.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("ALSO NEARBY")
                    .font(DashboardStyle.medium(13))
                    .tracking(0.6)
                    .foregroundStyle(DashboardStyle.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(nearby) { other in
                    NavigationLink(value: DashboardRoute.station(other.station)) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(other.station.display)
                                    .font(DashboardStyle.bold(15))
                                    .lineLimit(1)
                                Text("\(Self.distanceText(other.meters)) away")
                                    .font(DashboardStyle.regular(13))
                                    .foregroundStyle(DashboardStyle.secondary)
                            }
                            Spacer(minLength: 8)
                            HStack(spacing: 3) {
                                ForEach(other.lineIds, id: \.self) { id in
                                    DashboardLineBullet(line: SubwayLineFactory.line(for: id), size: 22)
                                }
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DashboardStyle.rule).frame(height: 1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Helpers

    private func distance(to station: Station) -> Double? {
        guard let location = locationManager.location, let coordinate = station.coordinate else { return nil }
        return CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: location)
    }

    private func openDirections() {
        guard let coordinate = station.coordinate else { return }
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        mapItem.name = station.display
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    static func distanceText(_ meters: Double) -> String {
        let feet = meters * 3.28084
        if feet < 1000 { return "\(Int(feet / 10) * 10) ft" }
        return String(format: "%.1f mi", feet / 5280)
    }
}

/// A station near another one, with the lines that stop there.
struct NearbyStation: Identifiable {
    var id: String { LineMapCanvas.key(station) }
    let station: Station
    let meters: Double
    let lineIds: [String]

    /// The closest stations to `station`, each complex once, not counting its own.
    static func around(_ station: Station, in manager: StationDataManager, limit: Int) -> [NearbyStation] {
        guard let origin = station.coordinate else { return [] }
        let here = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        let ownGroup = station.complexId ?? station.gtfsStopId ?? station.id
        var groups: [String: (station: Station, meters: Double, lines: Set<String>)] = [:]
        for line in SubwayLineFactory.allLines {
            for candidate in manager.stations(for: line.id) ?? [] {
                guard let coordinate = candidate.coordinate, candidate.isScheduled() else { continue }
                let group = candidate.complexId ?? candidate.gtfsStopId ?? candidate.id
                guard group != ownGroup else { continue }
                let meters = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: here)
                guard meters < 1200 else { continue }
                var entry = groups[group] ?? (station: candidate, meters: meters, lines: [])
                entry.lines.insert(line.id)
                if meters < entry.meters { entry.station = candidate; entry.meters = meters }
                groups[group] = entry
            }
        }
        let order = SubwayLineFactory.allLines.map(\.id)
        return groups.values
            .sorted { $0.meters < $1.meters }
            .prefix(limit)
            .map { entry in
                NearbyStation(
                    station: entry.station,
                    meters: entry.meters,
                    lineIds: entry.lines.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
                )
            }
    }
}
