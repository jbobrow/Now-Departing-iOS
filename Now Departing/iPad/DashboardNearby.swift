//
//  DashboardNearby.swift
//  Now Departing
//
//  The dashboard's Nearby section: the closest stations, each with a row per line
//  and direction. With two columns, each column scrolls on its own.
//

import SwiftUI
import CoreLocation
import UIKit

struct DashboardNearbySection: View {
    let columns: Int
    let currentTime: Date

    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var stationDataManager: StationDataManager
    @StateObject private var nearby = NearbyTrainsManager(stationDataManager: StationDataManager())
    /// Where fetching last started, so small moves don't restart it
    @State private var fetchedFrom: CLLocation?

    private var groups: [NearbyStationGroup] {
        NearbyStationGroup.groups(from: nearby.nearbyTrains, now: currentTime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardSectionHeader(
                title: "Nearby",
                note: TimeFormatter.updatedNote(lastUpdated: nearby.lastUpdated, isOffline: nearby.isOffline, currentTime: currentTime)
            )
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear {
            nearby.updateStationDataManager(stationDataManager)
            start(force: true)
        }
        .onDisappear {
            nearby.stopFetching()
            fetchedFrom = nil
        }
        .onChange(of: locationManager.location) { _, _ in start() }
    }

    @ViewBuilder
    private var content: some View {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            prompt("See departures from the stations around you.", button: "Allow Location") {
                locationManager.enableForNearby()
            }
        case .denied, .restricted:
            prompt("Location is off for Now Departing. Turn it on in Settings to see nearby trains.", button: "Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        default:
            if groups.isEmpty {
                Text(statusText)
                    .font(DashboardStyle.regular(15))
                    .foregroundStyle(DashboardStyle.secondary)
                    .padding(.top, 8)
            } else {
                // One scroll for both columns. Stations sit side by side in bands, so
                // each band's titles can stick to the top while its rows pass under.
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(bands(of: groups)) { band in
                            Section {
                                HStack(alignment: .top, spacing: Self.columnSpacing) {
                                    ForEach(band.groups) { group in
                                        NearbyStationRows(group: group, currentTime: currentTime)
                                            .frame(maxWidth: .infinity, alignment: .topLeading)
                                    }
                                    ForEach(0..<(columns - band.groups.count), id: \.self) { _ in
                                        Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                                    }
                                }
                            } header: {
                                HStack(alignment: .top, spacing: Self.columnSpacing) {
                                    ForEach(band.groups) { group in
                                        NearbyStationTitle(group: group)
                                            .frame(maxWidth: .infinity, alignment: .topLeading)
                                    }
                                    ForEach(0..<(columns - band.groups.count), id: \.self) { _ in
                                        Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                                    }
                                }
                                .padding(.top, 14)
                                // Opaque, so rows scrolling up pass under the titles
                                .background(Color.black)
                            }
                        }
                    }
                    .padding(.bottom, 80)
                }
                .overlay(alignment: .bottom) { ColumnBottomFade() }
            }
        }
    }

    private var statusText: String {
        if nearby.lastUpdated == nil || nearby.isLoading { return "Finding trains near you…" }
        return nearby.errorMessage.isEmpty ? "No trains nearby" : nearby.errorMessage
    }

    private static let columnSpacing: CGFloat = 36

    /// Stations side by side, closest first, filling each band left to right.
    private func bands(of groups: [NearbyStationGroup]) -> [NearbyStationBand] {
        stride(from: 0, to: groups.count, by: columns).map { start in
            NearbyStationBand(groups: Array(groups[start..<min(start + columns, groups.count)]))
        }
    }

    private func prompt(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text)
                .font(DashboardStyle.regular(17))
                .foregroundStyle(DashboardStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: action) {
                Text(button)
                    .font(DashboardStyle.bold(17))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(height: 44)
                    .background(Capsule().fill(Color.blue))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    /// Starts fetching from where the person is, or asks for a fix. Moves under
    /// 100 m don't restart it; its own timer refreshes every minute.
    private func start(force: Bool = false) {
        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            break
        default:
            return
        }
        guard let location = locationManager.location else {
            locationManager.requestOneTimeUpdate()
            return
        }
        if !force, let fetchedFrom, fetchedFrom.distance(from: location) < 100 { return }
        fetchedFrom = location
        nearby.startFetching(location: location)
    }
}

// MARK: - A station

/// One station (or complex of connected platforms) and its departures.
struct NearbyStationGroup: Identifiable {
    let id: String
    let name: String
    let distanceText: String
    let distance: Double
    let rows: [NearbyDepartureRow]

    /// Groups trains by station complex, closest first, with a row per line and direction.
    static func groups(from trains: [NearbyTrain], now: Date) -> [NearbyStationGroup] {
        let live = trains.filter { $0.arrivalTime.timeIntervalSince(now) > -60 }
        let byStation = Dictionary(grouping: live) { $0.complexId ?? $0.stationName }
        let lineOrder = SubwayLineFactory.allLines.map(\.id)

        return byStation.compactMap { key, stationTrains -> NearbyStationGroup? in
            guard let nearest = stationTrains.min(by: { $0.distanceInMeters < $1.distanceInMeters }) else { return nil }
            let byRow = Dictionary(grouping: stationTrains) { "\($0.lineId)|\($0.direction)|\($0.stationName)" }
            let rows = byRow.compactMap { rowKey, rowTrains -> NearbyDepartureRow? in
                let sorted = rowTrains.sorted { $0.arrivalTime < $1.arrivalTime }
                guard let first = sorted.first else { return nil }
                return NearbyDepartureRow(id: rowKey, first: first, trains: sorted)
            }
            .sorted { a, b in
                let ai = lineOrder.firstIndex(of: a.first.lineId) ?? lineOrder.count
                let bi = lineOrder.firstIndex(of: b.first.lineId) ?? lineOrder.count
                if ai != bi { return ai < bi }
                return a.first.direction < b.first.direction
            }
            return NearbyStationGroup(
                id: key,
                name: nearest.stationDisplay,
                distanceText: nearest.distanceText,
                distance: nearest.distanceInMeters,
                rows: rows
            )
        }
        .sorted { $0.distance < $1.distance }
    }
}

/// Stations shown side by side, one per column, sharing a sticky title row.
struct NearbyStationBand: Identifiable {
    let groups: [NearbyStationGroup]
    var id: String { groups.map(\.id).joined(separator: "+") }
}

/// One line and direction at a station.
struct NearbyDepartureRow: Identifiable {
    let id: String
    /// The next train; its line, direction and station describe the row.
    let first: NearbyTrain
    let trains: [NearbyTrain]
}

/// A station's name and distance under a white rule. Sticks to the top of the
/// list while the station's rows scroll.
struct NearbyStationTitle: View {
    let group: NearbyStationGroup

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.name)
                .font(DashboardStyle.bold(22))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Text(group.distanceText)
                .font(DashboardStyle.regular(13))
                .foregroundStyle(DashboardStyle.secondary)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white).frame(height: 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A station's departures, a row per line and direction.
struct NearbyStationRows: View {
    let group: NearbyStationGroup
    let currentTime: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(group.rows) { row in
                NearbyDepartureRowView(row: row, currentTime: currentTime)
            }
        }
    }
}

struct NearbyDepartureRowView: View {
    let row: NearbyDepartureRow
    let currentTime: Date

    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager

    private var train: NearbyTrain { row.first }
    private var line: SubwayLine { SubwayLineFactory.line(for: train.lineId) }

    private var station: Station {
        stationDataManager.findStation(lineId: train.lineId, name: train.stationName, gtfsStopId: train.gtfsStopId)
            ?? Station(display: train.stationDisplay, name: train.stationName, gtfsStopId: train.gtfsStopId)
    }

    private var upcoming: [NearbyTrain] {
        row.trains.filter { $0.arrivalTime.timeIntervalSince(currentTime) > -60 }
    }

    var body: some View {
        NavigationLink(value: NavigationRoute.times(line, station, train.direction)) {
            HStack(spacing: 12) {
                DashboardLineBullet(
                    line: line,
                    size: 38,
                    showsAlert: serviceAlertsManager.hasActiveAlerts(for: train.lineId)
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(train.destination)
                        .font(DashboardStyle.bold(17))
                        .lineLimit(1)
                    Text(DirectionHelper.getToTerminalStation(for: train.lineId, direction: train.direction, stationDataManager: stationDataManager))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 7) {
                        if let next = upcoming.first, next.isExpress {
                            ExpressDiamond(color: line.bg_color, size: 9)
                        }
                        Text(upcoming.first.map { TimeFormatter.formatArrivalTime($0.arrivalTime, currentTime: currentTime, fullText: true) } ?? "—")
                            .font(DashboardStyle.bold(22))
                            .monospacedDigit()
                    }
                    Text(upcoming.dropFirst().prefix(2).map { TimeFormatter.formatAdditionalTime($0.arrivalTime, currentTime: currentTime) }.joined(separator: ", "))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .monospacedDigit()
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
