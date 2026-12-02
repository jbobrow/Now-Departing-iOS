//
//  DashboardLines.swift
//  Now Departing
//
//  The dashboard's Lines section: every line as a circle, and a map card for the
//  one picked, with the signature at the bottom of the column.
//

import SwiftUI
import CoreLocation

struct DashboardLinesSection: View {
    let layout: DashboardLayout

    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var locationManager: LocationManager
    /// Remembered between launches, like a tab you left open
    @AppStorage("dashboardSelectedLine") private var selectedLineId = "6"
    @State private var showAbout = false
    /// Opened once the About sheet has closed
    @State private var afterAbout: AboutSheet.AboutDestination?
    @State private var aboutDestination: AboutSheet.AboutDestination?
    @Environment(\.dashboardZoomNamespace) private var zoomNamespace
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var trips = LineTripsModel()
    /// Ticks so trains move along the map between refreshes
    @State private var now = Date()
    private let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    private static let gridSpacing: CGFloat = 10

    /// The canvas's order. In four columns the blanks keep each color group on its own row.
    private var slots: [String?] {
        if layout == .landscape {
            return ["1", "2", "3", "4", "5", "6", "7", "A", "C", "E", "G",
                    "B", "D", "F", "M", "N", "Q", "R", "W", "J", "Z", "L"]
        }
        return ["1", "2", "3", nil, "4", "5", "6", "7", "A", "C", "E", "G",
                "B", "D", "F", "M", "N", "Q", "R", "W", "J", "Z", "L", nil]
    }

    private var columnCount: Int { layout == .landscape ? 11 : 4 }
    private var selectedLine: SubwayLine { SubwayLineFactory.line(for: selectedLineId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardSectionHeader(title: "Lines")

            // Sized to fit the column without scrolling: the map gives up height
            // first when space is short, and the signature sits at the bottom
            if layout == .landscape {
                grid
                    .padding(.bottom, 4)
                // The map takes whatever height the column has left
                routeCard(mapHeight: .infinity)
                    .layoutPriority(1)
            } else {
                HStack(alignment: .top, spacing: layout.isCompact ? 24 : 32) {
                    grid
                        .frame(width: 4 * layout.lineCircle + 3 * 16)
                    routeCard(mapHeight: layout.isCompact ? 368 : 460)
                }
                .layoutPriority(1)
            }

            Spacer(minLength: 12)

            SignatureButton { showAbout = true }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 36)   // clear of the home indicator
        }
        .task(id: selectedLineId) {
            // Trains on the picked line, refreshed while the dashboard is up
            trips.load(lineId: selectedLineId)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                if scenePhase == .active { trips.refresh() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { trips.refresh() }
        }
        .onReceive(timer) { now = $0 }
        .fullScreenCover(item: $aboutDestination) { destination in
            aboutPage(destination)
        }
        .sheet(isPresented: $showAbout, onDismiss: {
            aboutDestination = afterAbout
            afterAbout = nil
        }) {
            AboutSheet { destination in
                afterAbout = destination
                showAbout = false
            }
                .presentationCornerRadius(22)
                .presentationBackground(.regularMaterial)
        }
    }

    /// The welcome again, or What's New, over everything
    @ViewBuilder
    private func aboutPage(_ destination: AboutSheet.AboutDestination) -> some View {
        switch destination {
        case .welcome:
            NavigationStack {
                FirstLaunchView(onStarted: { aboutDestination = nil }, finishTitle: "Done")
                    .navigationDestination(for: DashboardRoute.self) { route in
                        DashboardDestination(route: route)
                    }
                    .navigationDestination(for: NavigationRoute.self) { route in
                        if case let .times(line, station, direction) = route {
                            TrainDetailView(line: line, station: station, direction: direction)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
        case .whatsNew(let whatsNew):
            WhatsNewView(whatsNew: whatsNew) { aboutDestination = nil }
        }
    }

    private var grid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Self.gridSpacing), count: columnCount),
            spacing: Self.gridSpacing
        ) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, id in
                if let id {
                    let line = SubwayLineFactory.line(for: id)
                    Button {
                        selectedLineId = id
                    } label: {
                        // No alert signs here: they're on the trains themselves
                        DashboardLineBullet(line: line, size: layout.lineCircle)
                    }
                    .buttonStyle(.plain)
                    // The picked line stands out by dimming the rest, with no outline
                    .opacity(id == selectedLineId ? 1 : 0.4)
                    .accessibilityAddTraits(id == selectedLineId ? .isSelected : [])
                } else {
                    Color.clear.frame(width: layout.lineCircle, height: layout.lineCircle)
                }
            }
        }
    }

    private func routeCard(mapHeight: CGFloat) -> some View {
        let stations = stationDataManager.stations(for: selectedLineId) ?? []
        let terminals = DirectionHelper.getTerminalStationNames(for: selectedLineId, stationDataManager: stationDataManager)
        let here = locationManager.location.flatMap { Self.closest(in: stations, to: $0) }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(title(terminals: terminals))
                    .font(DashboardStyle.bold(22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(stations.count) stations")
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                Spacer(minLength: 0)
                NavigationLink(value: DashboardRoute.lineMap(selectedLine)) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.32)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show the \(selectedLine.label) map full screen")
            }

            // Tapping the map grows it into the full-screen map
            NavigationLink(value: DashboardRoute.lineMap(selectedLine)) {
                LineMapCanvas(
                    runs: LineMaps.runs(for: selectedLineId, stations: stations),
                    line: selectedLine,
                    trips: trips.trips,
                    here: here,
                    style: .card,
                    now: now
                )
                .frame(minHeight: 140, maxHeight: mapHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .zoomSource(id: LineMapView.zoomID(selectedLine), in: zoomNamespace)
            .accessibilityLabel("Map of the \(selectedLine.label) line")
            .accessibilityHint("Shows the map full screen")
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 22)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(DashboardStyle.mapCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private func title(terminals: (north: String?, south: String?)) -> String {
        guard let north = terminals.north, let south = terminals.south else {
            return "\(selectedLine.label) train"
        }
        return "\(selectedLine.label) · \(north) to \(south)"
    }

    private static func closest(in stations: [Station], to location: CLLocation) -> Station? {
        stations
            .compactMap { station -> (Station, Double)? in
                guard let lat = station.latitude, let lon = station.longitude else { return nil }
                return (station, CLLocation(latitude: lat, longitude: lon).distance(from: location))
            }
            .filter { $0.1 < Nearness.stationMeters }
            .min { $0.1 < $1.1 }
            .map(\.0)
    }
}
