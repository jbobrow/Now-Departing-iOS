//
//  LineMapCanvas.swift
//  Now Departing
//
//  A line drawn from its stations' real positions, each branch its own run, with
//  live trains on it. The dashboard's map card and the full-screen line map
//  both draw with this.
//

import SwiftUI

struct LineMapCanvas: View {
    enum Style {
        /// The dashboard's card
        case card
        /// The full-screen line map
        case full

        var inset: CGFloat { self == .card ? 18 : 28 }
        var lineWidth: CGFloat { self == .card ? 6 : 8 }
        var dotRadius: CGFloat { self == .card ? 3 : 5 }
    }

    /// The line as runs of stations, one per branch (see `LineMaps`)
    let runs: [[Station]]
    let line: SubwayLine
    let trips: [TrainTrip]
    /// The station closest to the person, ringed and named
    let here: Station?
    var selected: Station? = nil
    var style: Style = .card
    let now: Date
    /// Called with the stop nearest a tap, when there's one close enough
    var onTapStop: ((Station) -> Void)? = nil
    /// Shown by the selected stop, below it or above it, whichever has room
    var selectedContent: AnyView? = nil
    /// How many trains to show each way: the next ones to reach the selected stop,
    /// or else the station closest to the person. With neither, none.
    var trainsPerDirection: Int = 1
    /// Pinch zoom, 1 for the whole line, and how far the zoomed map is panned
    var zoom: CGFloat = 1
    var pan: CGSize = .zero
    /// Room kept clear around the line at its whole-line size, for what floats over
    /// the map
    var contentInsets: EdgeInsets = EdgeInsets()
    /// The selected stop's card is kept this far inside the edges
    var selectedContentWidth: CGFloat = 380

    var body: some View {
        GeometryReader { proxy in
            let points = Self.zoomed(
                Self.place(runs.flatMap { $0 }, in: proxy.size, inset: style.inset, clear: contentInsets),
                in: proxy.size, zoom: zoom, pan: pan
            )
            let hereKey = here.map(Self.key)
            let selectedKey = selected.map(Self.key)

            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    draw(in: &context, size: size, points: points, hereKey: hereKey, selectedKey: selectedKey)
                }

                ForEach(placedTrains(points: points, targetKey: selectedKey ?? hereKey)) { train in
                    TrainPill(line: line, isExpress: train.isExpress, text: train.text, compact: style == .card)
                        .position(train.point)
                }

                if let selectedKey, let point = points[selectedKey], let selectedContent {
                    // Hovers just under the stop, or over it near the bottom, slid
                    // sideways to stay on screen
                    let below = point.y < proxy.size.height * 0.6
                    let half = selectedContentWidth / 2 + 16
                    let x = min(max(point.x, half), max(half, proxy.size.width - half))
                    Color.clear
                        .frame(width: 1, height: 1)
                        .overlay(alignment: below ? .top : .bottom) {
                            selectedContent
                                .fixedSize()
                                .offset(x: x - point.x, y: below ? 18 : -18)
                        }
                        .position(point)
                }
            }
            .contentShape(Rectangle())
            // Only where stops can be tapped; elsewhere a tap goes to what holds the map
            .gesture(
                SpatialTapGesture().onEnded { value in
                    guard let onTapStop else { return }
                    if let station = nearestStop(to: value.location, points: points, within: 36) {
                        onTapStop(station)
                    }
                },
                including: onTapStop == nil ? .subviews : .all
            )
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize, points: [String: CGPoint], hereKey: String?, selectedKey: String?) {
        for run in runs {
            let runPoints = run.compactMap { points[Self.key($0)] }
            guard runPoints.count > 1 else { continue }
            var path = Path()
            path.addLines(runPoints)
            context.stroke(path, with: .color(line.bg_color), style: StrokeStyle(lineWidth: style.lineWidth, lineCap: .round, lineJoin: .round))
        }

        var drawn = Set<String>()
        for station in runs.flatMap({ $0 }) {
            let key = Self.key(station)
            guard let point = points[key], drawn.insert(key).inserted else { continue }
            let isMarked = key == hereKey || key == selectedKey
            // Stops the line only makes some of the time are drawn hollow
            let partTime = station.serviceHours != nil
            let radius: CGFloat = isMarked ? (style == .card ? 8 : 11) : (partTime ? style.dotRadius - 1 : style.dotRadius)
            let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            if partTime && !isMarked {
                context.fill(dot, with: .color(.black))
                context.stroke(dot, with: .color(.white), lineWidth: 1.5)
            } else {
                context.fill(dot, with: .color(.white))
            }
            if isMarked {
                context.stroke(dot, with: .color(line.bg_color), lineWidth: style == .card ? 3 : 4)
            }
        }

        // Name the line's ends and the station closest to the person; zoomed in,
        // there's room to name every stop
        var named = zoom >= 2.5 ? Self.unique(runs.flatMap { $0 }) : Self.ends(of: runs)
        if let here, let hereKey, !named.contains(where: { Self.key($0) == hereKey }) {
            named.append(here)
        }
        for station in named {
            let key = Self.key(station)
            guard let point = points[key], key != selectedKey,
                  point.x > -40, point.x < size.width + 40, point.y > -20, point.y < size.height + 20 else { continue }
            let isHere = key == hereKey
            let fontSize: CGFloat = style == .card ? 12 : 13
            let label = Text(station.display)
                .font(isHere ? DashboardStyle.bold(fontSize + 1) : DashboardStyle.regular(fontSize))
                .foregroundColor(isHere ? .white : DashboardStyle.secondary)
            let onRight = point.x < size.width * 0.6
            context.draw(
                label,
                at: CGPoint(x: point.x + (onRight ? 14 : -14), y: point.y),
                anchor: onRight ? .leading : .trailing
            )
        }
    }

    // MARK: - Trains

    private struct PlacedTrain: Identifiable {
        let id: String
        let point: CGPoint
        let isExpress: Bool
        let text: String?
    }

    /// The next trains each way to reach `targetKey`, which is all a map needs:
    /// every train on a line at once is too many to read.
    private func shownTrips(targetKey: String?) -> [TrainTrip] {
        guard let targetKey else { return [] }
        return ["N", "S"].flatMap { direction in
            trips
                .filter { $0.direction == direction }
                .compactMap { trip -> (TrainTrip, Date)? in
                    guard let time = trip.time(at: targetKey), time > now else { return nil }
                    return (trip, time)
                }
                .sorted { $0.1 < $1.1 }
                .prefix(trainsPerDirection)
                .map(\.0)
        }
    }

    /// Each train between the stop it last left and its next one, by time. The
    /// feed only has a train's stops still to come, so the stop it left is the
    /// one before its next along the line, in the direction it's going.
    private func placedTrains(points: [String: CGPoint], targetKey: String?) -> [PlacedTrain] {
        shownTrips(targetKey: targetKey).compactMap { trip -> PlacedTrain? in
            guard let next = trip.nextStop(after: now), let nextPoint = points[next.stopId] else { return nil }
            var point = nextPoint
            if let previous = previousStop(before: next.stopId, direction: trip.direction, trip: trip),
               let previousPoint = points[previous] {
                // About a minute and a half between stops
                let remaining = next.time.timeIntervalSince(now)
                let progress = 1 - min(max(remaining / 90, 0), 1)
                point = CGPoint(
                    x: previousPoint.x + (nextPoint.x - previousPoint.x) * progress,
                    y: previousPoint.y + (nextPoint.y - previousPoint.y) * progress
                )
            }
            var text: String? = nil
            if let targetKey, let time = trip.time(at: targetKey), time > now {
                text = TimeFormatter.formatArrivalTime(time, currentTime: now, fullText: true)
            }
            return PlacedTrain(id: trip.id, point: point, isExpress: trip.isExpress, text: text)
        }
    }

    /// The stop before `stopId` on the way the train is going. Runs list stops
    /// north end first, so a northbound train comes from the stop after.
    private func previousStop(before stopId: String, direction: String, trip: TrainTrip) -> String? {
        for run in runs {
            guard let index = run.firstIndex(where: { Self.key($0) == stopId }) else { continue }
            let previousIndex = direction == "N" ? index + 1 : index - 1
            guard run.indices.contains(previousIndex) else { continue }
            let previous = Self.key(run[previousIndex])
            // At a junction, the branch it came along isn't still ahead of it
            if trip.time(at: previous) == nil { return previous }
        }
        return nil
    }

    private func nearestStop(to location: CGPoint, points: [String: CGPoint], within distance: CGFloat) -> Station? {
        var best: (station: Station, distance: CGFloat)?
        for station in runs.flatMap({ $0 }) {
            guard let point = points[Self.key(station)] else { continue }
            let d = hypot(point.x - location.x, point.y - location.y)
            if d <= distance, d < (best?.distance ?? .infinity) {
                best = (station, d)
            }
        }
        return best?.station
    }

    // MARK: - Geometry

    /// Stations are told apart by stop, not name: the 5 has two Gun Hill Roads.
    static func key(_ station: Station) -> String {
        station.gtfsStopId ?? station.id
    }

    /// Stations at the end of a run that no other run continues from: where trains
    /// start and finish.
    static func ends(of runs: [[Station]]) -> [Station] {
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

    /// Each station once, by stop, in line order.
    static func unique(_ stations: [Station]) -> [Station] {
        var seen = Set<String>()
        return stations.filter { seen.insert(key($0)).inserted }
    }

    /// Points scaled `zoom` times about the middle of the space, then moved by `pan`.
    static func zoomed(_ points: [String: CGPoint], in size: CGSize, zoom: CGFloat, pan: CGSize) -> [String: CGPoint] {
        guard zoom != 1 || pan != .zero else { return points }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        return points.mapValues { point in
            CGPoint(
                x: center.x + pan.width + (point.x - center.x) * zoom,
                y: center.y + pan.height + (point.y - center.y) * zoom
            )
        }
    }

    /// Projects latitude and longitude onto the space, keeping the line's shape.
    /// Keyed by stop.
    static func place(_ stations: [Station], in size: CGSize, inset: CGFloat, clear: EdgeInsets = EdgeInsets()) -> [String: CGPoint] {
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
        let width = max(Double(size.width - clear.leading - clear.trailing) - 2 * margin, 1)
        let height = max(Double(size.height - clear.top - clear.bottom) - 2 * margin, 1)
        let scale = min(width / spanX, height / spanY)
        let offsetX = Double(clear.leading) + margin + (width - spanX * scale) / 2
        let offsetY = Double(clear.top) + margin + (height - spanY * scale) / 2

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

/// A train on the map: its line, and when it reaches the station closest to the
/// person if it stops there.
struct TrainPill: View {
    let line: SubwayLine
    let isExpress: Bool
    let text: String?
    var compact: Bool = false

    var body: some View {
        let size: CGFloat = compact ? 18 : 22
        HStack(spacing: 4) {
            Text(line.label)
                .font(DashboardStyle.bold(size * 0.65))
                .foregroundStyle(line.fg_color)
                .frame(width: size, height: size)
                .background {
                    if isExpress {
                        Rectangle().fill(line.bg_color).rotationEffect(.degrees(45)).scaleEffect(0.78)
                    } else {
                        Circle().fill(line.bg_color)
                    }
                }
            if let text {
                Text(text)
                    .font(DashboardStyle.bold(compact ? 12 : 13))
                    .foregroundStyle(.black)
                    .padding(.trailing, 6)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white))
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.map { "\(line.label) train, \($0) away" } ?? "\(line.label) train")
    }
}
