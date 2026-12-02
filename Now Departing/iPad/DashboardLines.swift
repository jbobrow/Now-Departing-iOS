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

            RouteMapView(runs: LineMaps.runs(for: selectedLineId, stations: stations), color: selectedLine.bg_color, here: here)
                .frame(minHeight: 140, maxHeight: mapHeight)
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

/// A line drawn from its stations' real positions, squeezed to fit the card, each
/// branch its own run, with the station closest to the person ringed.
struct RouteMapView: View {
    /// The line as runs of stations, one per branch (see `LineMaps`)
    let runs: [[Station]]
    let color: Color
    let here: Station?

    var body: some View {
        Canvas { context, size in
            let points = Self.place(runs.flatMap { $0 }, in: size, inset: 18)
            guard points.count > 1 else { return }

            for run in runs {
                let runPoints = run.compactMap { points[Self.key($0)] }
                guard runPoints.count > 1 else { continue }
                var path = Path()
                path.addLines(runPoints)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }

            let hereKey = here.map(Self.key)
            for (key, point) in points {
                let isHere = key == hereKey
                let radius: CGFloat = isHere ? 8 : 3
                let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(.white))
                if isHere {
                    context.stroke(dot, with: .color(color), lineWidth: 3)
                }
            }

            // Name the line's ends and the station closest to the person
            var named = Self.ends(of: runs)
            if let here, let hereKey, points[hereKey] != nil, !named.contains(where: { Self.key($0) == hereKey }) {
                named.append(here)
            }
            for station in named {
                guard let point = points[Self.key(station)] else { continue }
                let isHere = Self.key(station) == hereKey
                let label = Text(station.display)
                    .font(isHere ? DashboardStyle.bold(13) : DashboardStyle.regular(12))
                    .foregroundColor(isHere ? .white : DashboardStyle.secondary)
                let onRight = point.x < size.width * 0.6
                context.draw(
                    label,
                    at: CGPoint(x: point.x + (onRight ? 12 : -12), y: point.y),
                    anchor: onRight ? .leading : .trailing
                )
            }
        }
    }

    /// Stations at the end of a run that no other run continues from: where trains
    /// start and finish.
    private static func ends(of runs: [[Station]]) -> [Station] {
        var count: [String: Int] = [:]
        var tips: [Station] = []
        for run in runs {
            for station in [run.first, run.last].compactMap({ $0 }) {
                count[key(station), default: 0] += 1
                tips.append(station)
            }
        }
        var seen = Set<String>()
        return tips.filter { count[key($0)] == 1 && seen.insert(key($0)).inserted }
    }

    /// Stations are told apart by stop, not name: the 5 has two Gun Hill Roads.
    private static func key(_ station: Station) -> String {
        station.gtfsStopId ?? station.id
    }

    /// Projects latitude and longitude onto the card, keeping the line's shape. Keyed
    /// by stop.
    private static func place(_ stations: [Station], in size: CGSize, inset: CGFloat) -> [String: CGPoint] {
        var located: [(id: String, x: Double, y: Double)] = []
        for station in stations {
            guard let lat = station.latitude, let lon = station.longitude else { continue }
            located.append((id: key(station), x: lon, y: lat))
        }
        guard let first = located.first else { return [:] }

        // Degrees of longitude are shorter than degrees of latitude this far north
        let squeeze = cos(first.y * Double.pi / 180)
        let xs = located.map { $0.x * squeeze }
        let ys = located.map { $0.y }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return [:] }

        let spanX = max(maxX - minX, 0.0001)
        let spanY = max(maxY - minY, 0.0001)
        let margin = Double(inset)
        let width = max(Double(size.width) - 2 * margin, 1)
        let height = max(Double(size.height) - 2 * margin, 1)
        let scale = min(width / spanX, height / spanY)
        let offsetX = margin + (width - spanX * scale) / 2
        let offsetY = margin + (height - spanY * scale) / 2

        var points: [String: CGPoint] = [:]
        for stop in located {
            points[stop.id] = CGPoint(
                x: offsetX + (stop.x * squeeze - minX) * scale,
                y: offsetY + (maxY - stop.y) * scale
            )
        }
        return points
    }
}
