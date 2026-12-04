//
//  DashboardLines.swift
//  Now Departing
//
//  The dashboard's Lines section: a map card for one line, whose circle opens a
//  grid of every line, with the signature at the bottom of the column.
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
    @State private var showingLines = false
    /// Opened once the About sheet has closed
    @State private var afterAbout: AboutSheet.AboutDestination?
    @State private var aboutDestination: AboutSheet.AboutDestination?
    @Environment(\.dashboardZoomNamespace) private var zoomNamespace
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var trips = LineTripsModel()
    /// Ticks so trains move along the map between refreshes, and each second so
    /// their times turn over with the ones in Favorites and Nearby
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var selectedLine: SubwayLine { SubwayLineFactory.line(for: selectedLineId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardSectionHeader(title: "Lines")

            // Sized to fit the column without scrolling: the map gives up height
            // first when space is short, and the signature sits at the bottom
            if layout.mapFills {
                // The map takes whatever height the column has left
                routeCard(mapHeight: .infinity)
                    .layoutPriority(1)
            } else {
                routeCard(mapHeight: layout.isCompact ? 368 : 460)
                    .layoutPriority(1)
            }

            if layout.isPhone {
                // iPhone Duo's inner screen gives the map the room; About is on the
                // Lines page when folded
                Color.clear.frame(height: 24)   // clear of the home indicator
            } else {
                Spacer(minLength: 12)

                SignatureButton { showAbout = true }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 36)   // clear of the home indicator
            }
        }
        .task(id: selectedLineId) {
            // Trains on the picked line, refreshed while the dashboard is up
            trips.load(lineId: selectedLineId)
        }
        // In step with Favorites and Nearby, on coming back to the dashboard too
        .onAppear { trips.refresh() }
        .onReceive(DashboardRefresh.tick) { _ in
            if scenePhase == .active { trips.refresh() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { trips.refresh() }
        }
        .onReceive(timer) { now = $0 }
        // Folding an iPhone Duo swaps the dashboard out: take the sheet with it.
        // (Not the full-screen pages, whose own showing fires this too.)
        .onDisappear { showAbout = false }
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

    private func routeCard(mapHeight: CGFloat) -> some View {
        let stations = stationDataManager.stations(for: selectedLineId) ?? []
        let terminals = DirectionHelper.getTerminalStationNames(for: selectedLineId, stationDataManager: stationDataManager)
        let here = locationManager.location.flatMap { Self.closest(in: stations, to: $0) }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                linePicker
                // In a narrow card the count goes under the name, which can then take two lines
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text(title(terminals: terminals))
                            .font(DashboardStyle.bold(22))
                            .lineLimit(1)
                            .fixedSize()
                        Text("\(stations.count) stations")
                            .font(DashboardStyle.regular(13))
                            .foregroundStyle(DashboardStyle.secondary)
                            .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(terminals: terminals))
                            .font(DashboardStyle.bold(17))
                            .lineLimit(2)
                        Text("\(stations.count) stations")
                            .font(DashboardStyle.regular(13))
                            .foregroundStyle(DashboardStyle.secondary)
                    }
                }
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

    private var pickerBullet: CGFloat { layout.isPhone ? 38 : 56 }

    /// The picked line's circle, which opens every line to choose from
    private var linePicker: some View {
        Button {
            showingLines = true
        } label: {
            HStack(spacing: 6) {
                DashboardLineBullet(line: selectedLine, size: 44)
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DashboardStyle.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(selectedLine.label) line")
        .accessibilityHint("Choose another line")
        .popover(isPresented: $showingLines, arrowEdge: .top) {
            // iPhone Duo's inside has under 300 pt below the card's header, so
            // the six rows are smaller there
            LineGrid(size: pickerBullet, spacing: layout.isPhone ? 8 : 16) { line in
                Button {
                    selectedLineId = line.id
                    showingLines = false
                } label: {
                    DashboardLineBullet(line: line, size: pickerBullet)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(line.id == selectedLineId ? .isSelected : [])
            }
            // The same room on every side of the grid
            .padding(layout.isPhone ? 12 : 24)
            .presentationCompactAdaptation(.popover)
            .presentationBackground(DashboardStyle.card)
            .preferredColorScheme(.dark)
        }
    }

    private func title(terminals: (north: String?, south: String?)) -> String {
        guard let north = terminals.north, let south = terminals.south else {
            return "\(selectedLine.label) train"
        }
        return "\(north) to \(south)"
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
