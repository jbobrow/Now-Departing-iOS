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
    /// Under the closest station's name: how far it is, and the walk
    var hereCaption: String? = nil
    /// Whether, with no stop selected, the trains shown are the next ones to the
    /// closest station with their times. If not, every train shows as a marker
    /// until a stop is selected.
    var countsDownToHere = true
    var selected: Station? = nil
    /// The branch end whose trains are showing, if one is picked. The rest of the
    /// line, where those trains don't go, is drawn dim.
    var branchEndKey: String? = nil
    var style: Style = .card
    let now: Date
    /// Called with the stop nearest a tap, when there's one close enough
    var onTapStop: ((Station) -> Void)? = nil
    /// Shown by the selected stop, below it or above it, whichever has room
    var selectedContent: AnyView? = nil
    /// How many trains to show each way: the next ones to reach the selected stop,
    /// or else the station closest to the person. With neither, every train.
    var trainsPerDirection: Int = 1
    /// Pinch zoom, 1 for the whole line, and how far the zoomed map is panned
    var zoom: CGFloat = 1
    var pan: CGSize = .zero
    /// Room kept clear around the line at its whole-line size, for what floats over
    /// the map
    var contentInsets: EdgeInsets = EdgeInsets()
    /// The selected stop's card is kept this far inside the edges
    var selectedContentWidth: CGFloat = 380
    /// How much of each edge is out of sight or under the system's own things, when
    /// the map runs past the safe area. Names and pills keep inside it.
    var hiddenEdges: EdgeInsets = EdgeInsets()
    /// What floats over the map, like the zoom buttons. Names and pills keep off it.
    var covered: [CGRect] = []

    /// Where a name or a pill can go and be seen whole
    private func visibleBounds(in size: CGSize) -> CGRect {
        CGRect(
            x: hiddenEdges.leading + 6,
            y: hiddenEdges.top + 6,
            width: size.width - hiddenEdges.leading - hiddenEdges.trailing - 12,
            height: size.height - hiddenEdges.top - hiddenEdges.bottom - 12
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let points = Self.zoomed(
                Self.place(runs.flatMap { $0 }, in: proxy.size, inset: style.inset, clear: contentInsets),
                in: proxy.size, zoom: zoom, pan: pan
            )
            let hereKey = here.map(Self.key)
            let selectedKey = selected.map(Self.key)
            let targetKey = selectedKey ?? (countsDownToHere ? hereKey : nil)
            let onLine = placedTrains(points: points, targetKey: targetKey)
            // With a stop to count down to, a few trains and their times, kept from
            // piling up. With none, every train where it is, as a bare marker
            let trains = targetKey == nil ? onLine.map(Self.bare) : layOut(onLine, points: points, size: proxy.size)

            ZStack(alignment: .topLeading) {
                // Under the line and dots, so the marker itself stays crisp
                if let hereKey, let point = points[hereKey] {
                    PulseRing(color: line.bg_color, size: style == .card ? 16 : 22)
                        .position(point)
                }

                Canvas { context, size in
                    draw(in: &context, size: size, points: points, hereKey: hereKey, selectedKey: selectedKey,
                         avoiding: trains.map(\.rect))
                    drawCallouts(for: trains, in: &context)
                }

                ForEach(trains) { train in
                    TrainPill(line: line, isExpress: train.isExpress, text: train.text, compact: style == .card || targetKey == nil)
                        .position(x: train.rect.midX, y: train.rect.midY)
                }

                if let selectedKey, let point = points[selectedKey] {
                    if let selectedContent {
                        Self.floating(selectedContent, by: point, in: proxy.size, width: selectedContentWidth)
                    } else {
                        // Whoever holds the map floats the card, over everything
                        // else on screen too, from where this says the stop is
                        Color.clear
                            .frame(width: 1, height: 1)
                            .anchorPreference(key: SelectedStopAnchorKey.self, value: .center) { $0 }
                            .position(point)
                    }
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

    private func draw(in context: inout GraphicsContext, size: CGSize, points: [String: CGPoint], hereKey: String?, selectedKey: String?, avoiding trainRects: [CGRect]) {
        let lit = branchEndKey.flatMap { Self.keys(onTheWayTo: $0, runs: runs) }
        let stroke = StrokeStyle(lineWidth: style.lineWidth, lineCap: .round, lineJoin: .round)
        if let lit {
            // The dim track first, so the branch picked lies over it where they meet
            for wantsLit in [false, true] {
                var path = Path()
                for run in runs {
                    for (a, b) in zip(run, run.dropFirst()) {
                        let isLit = lit.contains(Self.key(a)) && lit.contains(Self.key(b))
                        guard isLit == wantsLit, let from = points[Self.key(a)], let to = points[Self.key(b)] else { continue }
                        path.move(to: from)
                        path.addLine(to: to)
                    }
                }
                context.stroke(path, with: .color(line.bg_color.opacity(wantsLit ? 1 : 0.3)), style: stroke)
            }
        } else {
            for run in runs {
                let runPoints = run.compactMap { points[Self.key($0)] }
                guard runPoints.count > 1 else { continue }
                var path = Path()
                path.addLines(runPoints)
                context.stroke(path, with: .color(line.bg_color), style: stroke)
            }
        }

        var drawn = Set<String>()
        for station in runs.flatMap({ $0 }) {
            let key = Self.key(station)
            guard let point = points[key], drawn.insert(key).inserted else { continue }
            let isMarked = key == hereKey || key == selectedKey
            let white = Color(white: isMarked || lit?.contains(key) != false ? 1 : 0.4)
            // Stops the line only makes some of the time are drawn hollow
            let partTime = station.serviceHours != nil
            let radius: CGFloat = isMarked ? (style == .card ? 8 : 11) : (partTime ? style.dotRadius - 1 : style.dotRadius)
            let dot = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            if partTime && !isMarked {
                context.fill(dot, with: .color(.black))
                context.stroke(dot, with: .color(white), lineWidth: 1.5)
            } else {
                context.fill(dot, with: .color(white))
            }
            if isMarked {
                context.stroke(dot, with: .color(line.bg_color), lineWidth: style == .card ? 3 : 4)
            }
        }

        // Name the line's ends and the station closest to the person; zoomed in,
        // there's room to name every stop. The person's station goes first, then
        // the ends, so they get the clearest spots.
        var named: [Station] = []
        if let here, let hereKey, points[hereKey] != nil { named.append(here) }
        named += Self.ends(of: runs)
        if zoom >= 2.5 { named += Self.unique(runs.flatMap { $0 }) }
        drawLabels(Self.unique(named), in: &context, size: size, points: points, hereKey: hereKey, selectedKey: selectedKey, avoiding: trainRects)
    }

    // MARK: - Labels

    /// Sets each name off to one side of the line with a light callout line back
    /// to its stop, choosing the side and distance that keep it clear of the line,
    /// the names already placed and the edges. A name with no clear spot is left
    /// off, unless it's the person's station or an end of the line. Names keep clear
    /// of the trains too, which were placed first.
    private func drawLabels(_ stations: [Station], in context: inout GraphicsContext, size: CGSize, points: [String: CGPoint], hereKey: String?, selectedKey: String?, avoiding trainRects: [CGRect]) {
        let track = trackSamples(points: points)
        let ends = Set(Self.ends(of: runs).map(Self.key))
        let bounds = visibleBounds(in: size)
        let fontSize: CGFloat = style == .card ? 12 : 13
        var placed = trainRects

        for station in stations {
            let key = Self.key(station)
            guard key != selectedKey, let point = points[key], bounds.contains(point) else { continue }
            let isHere = key == hereKey
            let mustShow = isHere || ends.contains(key)

            var name = Text(station.display)
                .font(isHere ? DashboardStyle.bold(fontSize + 1) : DashboardStyle.regular(fontSize))
                .foregroundColor(isHere ? .white : DashboardStyle.secondary)
            if isHere, let hereCaption {
                name = name + Text("\n" + hereCaption)
                    .font(DashboardStyle.regular(fontSize))
                    .foregroundColor(DashboardStyle.secondary)
            }
            let text = context.resolve(name)
            let textSize = text.measure(in: CGSize(width: 260, height: 60))
            let normal = normalAtStop(key, points: points)
            let dotRadius: CGFloat = isHere ? (style == .card ? 8 : 11) : style.dotRadius

            var best: (rect: CGRect, anchor: CGPoint, side: CGPoint, score: Double)?
            // Square to the track both ways first, then straight out each way
            // then cornerwise, for a stop with trains' pills all around it
            let sides = [normal, CGPoint(x: -normal.x, y: -normal.y),
                         CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 0, y: 1),
                         CGPoint(x: 0.7, y: 0.7), CGPoint(x: -0.7, y: 0.7), CGPoint(x: 0.7, y: -0.7), CGPoint(x: -0.7, y: -0.7)]
            for (order, side) in sides.enumerated() {
                for distance in [20.0, 28.0, 34.0, 42.0, 52.0, 76.0, 104.0] {
                    let anchor = CGPoint(x: point.x + side.x * distance, y: point.y + side.y * distance)
                    var rect = Self.labelRect(size: textSize, at: anchor, side: side)
                    // Above or below a stop near the side, the name slides in from the edge
                    if abs(side.x) <= 0.4, rect.width <= bounds.width {
                        rect.origin.x = min(max(rect.minX, bounds.minX), bounds.maxX - rect.width)
                    }
                    var score = distance / 100 + (order < 2 ? 0 : 0.5)
                    let padded = rect.insetBy(dx: -4, dy: -3)
                    score += Double(track.filter { padded.contains($0) }.count) * 2
                    score += Double(placed.filter { $0.intersects(padded) }.count) * 10
                    // Cut off at the edge, or under the zoom buttons, is worse than
                    // touching the line
                    if !bounds.contains(rect) { score += 200 }
                    if covered.contains(where: { $0.intersects(padded) }) { score += 200 }
                    if score < (best?.score ?? .infinity) {
                        best = (rect, anchor, side, score)
                    }
                }
            }
            guard let best, mustShow || best.score < 10 else { continue }

            // The callout: from just outside the dot to the label
            var callout = Path()
            callout.move(to: CGPoint(x: point.x + best.side.x * (dotRadius + 3), y: point.y + best.side.y * (dotRadius + 3)))
            callout.addLine(to: best.anchor)
            context.stroke(callout, with: .color(.white.opacity(0.3)), lineWidth: 1)

            context.draw(text, at: CGPoint(x: best.rect.midX, y: best.rect.midY), anchor: .center)
            placed.append(best.rect)
        }
    }

    /// Where a label sits for a callout ending at `anchor` and pointing along `side`:
    /// beside it when the callout runs sideways, above or below when it runs up or down.
    private static func labelRect(size: CGSize, at anchor: CGPoint, side: CGPoint) -> CGRect {
        let gap: CGFloat = 4
        if side.x > 0.4 {
            return CGRect(x: anchor.x + gap, y: anchor.y - size.height / 2, width: size.width, height: size.height)
        } else if side.x < -0.4 {
            return CGRect(x: anchor.x - gap - size.width, y: anchor.y - size.height / 2, width: size.width, height: size.height)
        } else if side.y < 0 {
            return CGRect(x: anchor.x - size.width / 2, y: anchor.y - gap - size.height, width: size.width, height: size.height)
        } else {
            return CGRect(x: anchor.x - size.width / 2, y: anchor.y + gap, width: size.width, height: size.height)
        }
    }

    /// A unit vector square to the line at a stop, from its neighbors along the run.
    private func normalAtStop(_ key: String, points: [String: CGPoint]) -> CGPoint {
        for run in runs {
            guard let index = run.firstIndex(where: { Self.key($0) == key }) else { continue }
            let before = index > 0 ? points[Self.key(run[index - 1])] : nil
            let after = index + 1 < run.count ? points[Self.key(run[index + 1])] : nil
            guard let here = points[key], before != nil || after != nil else { continue }
            let a = before ?? here
            let b = after ?? here
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max(hypot(dx, dy), 0.001)
            // Square to the track; prefer pointing right, where most names read best
            let normal = CGPoint(x: -dy / length, y: dx / length)
            return normal.x < 0 ? CGPoint(x: -normal.x, y: -normal.y) : normal
        }
        return CGPoint(x: 1, y: 0)
    }

    /// Points every few pixels along the drawn line, to keep names off it.
    private func trackSamples(points: [String: CGPoint]) -> [CGPoint] {
        var samples: [CGPoint] = []
        for run in runs {
            let runPoints = run.compactMap { points[Self.key($0)] }
            for (a, b) in zip(runPoints, runPoints.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 6))
                for step in 0...steps {
                    let t = CGFloat(step) / CGFloat(steps)
                    samples.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                }
            }
        }
        return samples
    }

    // MARK: - Trains

    private struct PlacedTrain: Identifiable {
        let id: String
        /// Where the train is on the line
        let point: CGPoint
        /// Which way the line runs there, as a unit vector
        let heading: CGPoint
        let isExpress: Bool
        let text: String?
        /// When it reaches the stop the times are for
        let time: Date?
        /// Where its pill goes: on the train, or set off to one side with a callout
        var rect: CGRect = .zero
        var callout: (from: CGPoint, to: CGPoint)?
    }

    /// The next trains each way to reach `targetKey`, since every train's time at
    /// once is too many to read. With no stop to count down to (nobody tapped one,
    /// and the person isn't near the line), every train still running, so the map
    /// never looks as if the line has none.
    private func shownTrips(targetKey: String?) -> [TrainTrip] {
        guard let targetKey else { return trips.filter { $0.nextStop(after: now) != nil } }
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

    /// A train's marker centered on the train, with no time
    private static func bare(_ train: PlacedTrain) -> PlacedTrain {
        var train = train
        let size = pillSize(nil, compact: true)
        train.rect = CGRect(x: train.point.x - size.width / 2, y: train.point.y - size.height / 2,
                            width: size.width, height: size.height)
        return train
    }

    /// Each train between the stop it last left and its next one, by time. The
    /// feed only has a train's stops still to come, so the stop it left is the
    /// one before its next along the line, in the direction it's going.
    private func placedTrains(points: [String: CGPoint], targetKey: String?) -> [PlacedTrain] {
        shownTrips(targetKey: targetKey).compactMap { trip -> PlacedTrain? in
            guard let next = trip.nextStop(after: now), let nextPoint = points[next.stopId] else { return nil }
            var point = nextPoint
            var heading = CGPoint(x: 0, y: 1)
            if let previous = previousStop(before: next.stopId, direction: trip.direction, trip: trip),
               let previousPoint = points[previous] {
                let dx = nextPoint.x - previousPoint.x, dy = nextPoint.y - previousPoint.y
                let length = hypot(dx, dy)
                if length > 0.001 { heading = CGPoint(x: dx / length, y: dy / length) }
                // About a minute and a half between stops
                let remaining = next.time.timeIntervalSince(now)
                let progress = 1 - min(max(remaining / 90, 0), 1)
                point = CGPoint(
                    x: previousPoint.x + (nextPoint.x - previousPoint.x) * progress,
                    y: previousPoint.y + (nextPoint.y - previousPoint.y) * progress
                )
            }
            var text: String? = nil
            let time = targetKey.flatMap { trip.time(at: $0) }.flatMap { $0 > now ? $0 : nil }
            if let time {
                text = TimeFormatter.formatArrivalTime(time, currentTime: now, fullText: true)
            }
            return PlacedTrain(id: trip.id, point: point, heading: heading, isExpress: trip.isExpress, text: text, time: time)
        }
    }

    /// Keeps the trains' pills from piling up, the way station names do: the soonest
    /// train keeps its pill on the line, and one that would cover another pill or
    /// another train goes off to the side, choosing the side and distance that keep
    /// it clear of the line, the other pills and the edges, with a callout back to
    /// a dot where the train is.
    private func layOut(_ trains: [PlacedTrain], points: [String: CGPoint], size: CGSize) -> [PlacedTrain] {
        guard !trains.isEmpty else { return trains }
        let compact = style == .card
        let bounds = visibleBounds(in: size)
        let track = trains.count > 1 ? trackSamples(points: points) : []
        // Where each train is, which no other pill should hide
        let spots = trains.map { (id: $0.id, rect: CGRect(x: $0.point.x - 7, y: $0.point.y - 7, width: 14, height: 14)) }
        var placed: [CGRect] = []
        var result: [PlacedTrain] = []

        for var train in trains.sorted(by: { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }) {
            let pill = Self.pillSize(train.text, compact: compact)
            let others = spots.filter { $0.id != train.id }.map(\.rect)
            let onTrain = CGRect(x: train.point.x - pill.width / 2, y: train.point.y - pill.height / 2,
                                 width: pill.width, height: pill.height)
            let paddedOnTrain = onTrain.insetBy(dx: -3, dy: -3)

            if !placed.contains(where: { $0.intersects(paddedOnTrain) }) && !others.contains(where: { $0.intersects(onTrain) }) {
                train.rect = onTrain
            } else {
                let square = CGPoint(x: -train.heading.y, y: train.heading.x)
                let normal = square.x < 0 ? CGPoint(x: -square.x, y: -square.y) : square
                // Square to the line both ways first, then straight out each way
                let sides = [normal, CGPoint(x: -normal.x, y: -normal.y),
                             CGPoint(x: 1, y: 0), CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 0, y: 1)]
                var best: (rect: CGRect, side: CGPoint, anchor: CGPoint, score: Double)?
                for (order, side) in sides.enumerated() {
                    for distance in [24.0, 40.0, 58.0] {
                        let anchor = CGPoint(x: train.point.x + side.x * distance, y: train.point.y + side.y * distance)
                        let rect = Self.labelRect(size: pill, at: anchor, side: side)
                        let padded = rect.insetBy(dx: -3, dy: -3)
                        var score = distance / 100 + (order < 2 ? 0 : 0.5)
                        score += Double(track.filter { padded.contains($0) }.count) * 0.5
                        score += Double(placed.filter { $0.intersects(padded) }.count) * 10
                        score += Double(others.filter { $0.intersects(padded) }.count) * 5
                        if !bounds.contains(rect) { score += 200 }
                        if covered.contains(where: { $0.intersects(padded) }) { score += 200 }
                        if score < (best?.score ?? .infinity) {
                            best = (rect, side, anchor, score)
                        }
                    }
                }
                if let best {
                    train.rect = best.rect
                    train.callout = (
                        from: CGPoint(x: train.point.x + best.side.x * 7, y: train.point.y + best.side.y * 7),
                        to: best.anchor
                    )
                } else {
                    train.rect = onTrain
                }
            }
            placed.append(train.rect)
            result.append(train)
        }
        return result
    }

    /// For each pill set off to the side, a line back to a dot where its train is.
    private func drawCallouts(for trains: [PlacedTrain], in context: inout GraphicsContext) {
        let radius: CGFloat = style == .card ? 4 : 5
        for train in trains {
            guard let callout = train.callout else { continue }
            var path = Path()
            path.move(to: callout.from)
            path.addLine(to: callout.to)
            context.stroke(path, with: .color(.white.opacity(0.6)), lineWidth: 1.5)
            let dot = Path(ellipseIn: CGRect(x: train.point.x - radius, y: train.point.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(line.bg_color))
            context.stroke(dot, with: .color(.white), lineWidth: 1.5)
        }
    }

    /// How big a `TrainPill` is, worked out from its parts so pills can be placed
    /// before they're drawn
    private static func pillSize(_ text: String?, compact: Bool) -> CGSize {
        let badge: CGFloat = compact ? 18 : 22
        let height = badge + 6
        guard let text else { return CGSize(width: height, height: height) }
        let fontSize: CGFloat = compact ? 12 : 13
        let font = UIFont(name: "HelveticaNeue-Bold", size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        // Padding, badge, spacing, text, its trailing padding, padding
        return CGSize(width: 3 + badge + 4 + textWidth + 6 + 3, height: height)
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

    /// The stops a train passes on its way to the branch end `end`: the line from
    /// there back the way trains come. Runs list stops north end first, so that's
    /// everything south of a north end, and everything north of a south one; the
    /// other branches at the same end of the line are left out. Nil if `end` isn't
    /// an end of a run.
    static func keys(onTheWayTo end: String, runs: [[Station]]) -> Set<String>? {
        let runKeys = runs.map { $0.map(key) }
        let southward: Bool
        if runKeys.contains(where: { $0.first == end }) {
            southward = true
        } else if runKeys.contains(where: { $0.last == end }) {
            southward = false
        } else {
            return nil
        }
        var found: Set<String> = [end]
        var queue = [end]
        while let next = queue.popLast() {
            for run in runKeys {
                guard let index = run.firstIndex(of: next) else { continue }
                for stop in southward ? run[index...] : run[...index] where found.insert(stop).inserted {
                    queue.append(stop)
                }
            }
        }
        return found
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
            // A train, in the line's color: the page already says which line
            Image(systemName: "tram.fill")
                .font(.system(size: size * 0.55, weight: .semibold))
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

extension LineMapCanvas {
    /// A selected stop's card: just under the stop, or over it near the bottom,
    /// slid sideways to stay on screen
    static func floating<Content: View>(_ content: Content, by point: CGPoint, in size: CGSize, width: CGFloat) -> some View {
        let below = point.y < size.height * 0.6
        let half = width / 2 + 16
        let x = min(max(point.x, half), max(half, size.width - half))
        return Color.clear
            .frame(width: 1, height: 1)
            .overlay(alignment: below ? .top : .bottom) {
                content
                    .fixedSize()
                    .offset(x: x - point.x, y: below ? 18 : -18)
            }
            .position(point)
    }
}

/// Where the selected stop is on a map that leaves its card to the view holding it
struct SelectedStopAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = value ?? nextValue()
    }
}
