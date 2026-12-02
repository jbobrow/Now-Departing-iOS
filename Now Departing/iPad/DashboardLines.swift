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
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager
    /// Remembered between launches, like a tab you left open
    @AppStorage("dashboardSelectedLine") private var selectedLineId = "6"
    @State private var showAbout = false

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

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    if layout == .landscape {
                        grid
                        routeCard(mapHeight: 220)
                    } else {
                        HStack(alignment: .top, spacing: layout.isCompact ? 24 : 32) {
                            grid
                                .frame(width: 4 * layout.lineCircle + 3 * 16)
                            routeCard(mapHeight: layout.isCompact ? 368 : 460)
                        }
                    }

                    SignatureButton { showAbout = true }
                        .padding(.top, 28)
                        .padding(.bottom, 16)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(isPresented: $showAbout) {
            AboutView(app: .nowDeparting) { EmptyView() }
                .presentationCornerRadius(22)
                .presentationBackground(.regularMaterial)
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
                        DashboardLineBullet(
                            line: line,
                            size: layout.lineCircle,
                            showsAlert: serviceAlertsManager.hasActiveAlerts(for: id)
                        )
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
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title(terminals: terminals))
                    .font(DashboardStyle.bold(22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(stations.count) stations")
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                Spacer(minLength: 0)
            }

            RouteMapView(stations: stations, color: selectedLine.bg_color, here: here)
                .frame(height: mapHeight)
                .accessibilityLabel("Map of the \(selectedLine.label) line")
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
            .min { $0.1 < $1.1 }
            .map(\.0)
    }
}

// MARK: - Route map

/// A line drawn from its stations' real positions, squeezed to fit the card, with
/// the station closest to the person ringed. Lines with branches draw as one run
/// until the branch data lands.
struct RouteMapView: View {
    let stations: [Station]
    let color: Color
    let here: Station?

    var body: some View {
        Canvas { context, size in
            let placed = Self.place(stations, in: size, inset: 18)
            guard placed.count > 1 else { return }

            var line = Path()
            line.addLines(placed.map(\.point))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))

            for stop in placed {
                let isHere = stop.station.id == here?.id
                let radius: CGFloat = isHere ? 8 : 3
                let dot = Path(ellipseIn: CGRect(x: stop.point.x - radius, y: stop.point.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(.white))
                if isHere {
                    context.stroke(dot, with: .color(color), lineWidth: 3)
                }
            }

            // Name the ends and the station closest to the person
            var named = [placed[0], placed[placed.count - 1]]
            if let here, let stop = placed.first(where: { $0.station.id == here.id }) {
                named.append(stop)
            }
            for stop in named {
                let isHere = stop.station.id == here?.id
                let label = Text(stop.station.display)
                    .font(isHere ? DashboardStyle.bold(13) : DashboardStyle.regular(12))
                    .foregroundColor(isHere ? .white : DashboardStyle.secondary)
                let onRight = stop.point.x < size.width * 0.6
                context.draw(
                    label,
                    at: CGPoint(x: stop.point.x + (onRight ? 12 : -12), y: stop.point.y),
                    anchor: onRight ? .leading : .trailing
                )
            }
        }
    }

    private struct PlacedStop {
        let station: Station
        let point: CGPoint
    }

    /// Projects latitude and longitude onto the card, keeping the line's shape.
    private static func place(_ stations: [Station], in size: CGSize, inset: CGFloat) -> [PlacedStop] {
        var located: [(station: Station, x: Double, y: Double)] = []
        for station in stations {
            guard let lat = station.latitude, let lon = station.longitude else { continue }
            located.append((station: station, x: lon, y: lat))
        }
        guard let first = located.first else { return [] }

        // Degrees of longitude are shorter than degrees of latitude this far north
        let squeeze = cos(first.y * Double.pi / 180)
        let xs = located.map { $0.x * squeeze }
        let ys = located.map { $0.y }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return [] }

        let spanX = max(maxX - minX, 0.0001)
        let spanY = max(maxY - minY, 0.0001)
        let margin = Double(inset)
        let width = max(Double(size.width) - 2 * margin, 1)
        let height = max(Double(size.height) - 2 * margin, 1)
        let scale = min(width / spanX, height / spanY)
        let offsetX = margin + (width - spanX * scale) / 2
        let offsetY = margin + (height - spanY * scale) / 2

        return located.map { stop in
            PlacedStop(
                station: stop.station,
                point: CGPoint(
                    x: offsetX + (stop.x * squeeze - minX) * scale,
                    y: offsetY + (maxY - stop.y) * scale
                )
            )
        }
    }
}
