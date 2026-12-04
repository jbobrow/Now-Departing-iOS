//
//  LineMapView.swift
//  Now Departing
//
//  A line's map full screen (D4): every stop and branch, the trains on it now, and
//  departures from the closest station or any stop tapped.
//

import SwiftUI
import CoreLocation

struct LineMapView: View {
    let line: SubwayLine

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager

    @StateObject private var trips = LineTripsModel()
    @ObservedObject private var walkTimes = WalkTimes.shared
    @State private var selectedKey: String?
    /// Stop of the branch end picked under "Show trains to"; nil for all
    @State private var branchEndKey: String?
    @State private var showingAlerts = false
    /// The line's stations as a list (E3) instead of its map
    @State private var showsStations = false
    @State private var now = Date()
    /// Pinch zoom and pan; 1 and zero show the whole line
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var zoomStart: (zoom: CGFloat, pan: CGSize)?
    @State private var panStart: CGSize?
    private static let maxZoom: CGFloat = 8
    /// The legend's size at the bottom left, which the map keeps clear of
    @State private var legendSize: CGSize = .zero
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var stations: [Station] { stationDataManager.stations(for: line.id) ?? [] }
    private var runs: [[Station]] { LineMaps.runs(for: line.id, stations: stations) }
    private var ends: [Station] { LineMapCanvas.ends(of: runs) }

    private var here: Station? {
        guard let location = locationManager.location else { return nil }
        return stations
            .compactMap { station -> (Station, Double)? in
                guard let lat = station.latitude, let lon = station.longitude else { return nil }
                return (station, CLLocation(latitude: lat, longitude: lon).distance(from: location))
            }
            .filter { $0.1 < Nearness.stationMeters }
            .min { $0.1 < $1.1 }
            .map(\.0)
    }

    private var hereDistance: Double? {
        guard let here, let lat = here.latitude, let lon = here.longitude, let location = locationManager.location else { return nil }
        return CLLocation(latitude: lat, longitude: lon).distance(from: location)
    }

    /// By the closest station on the map: "Closest · 520 ft · 2 min walk", with
    /// Maps' walking time once it answers and an estimate until then
    private var hereCaption: String? {
        guard let here, let lat = here.latitude, let lon = here.longitude, let meters = hereDistance else { return nil }
        let seconds = walkTimes.seconds(to: CLLocationCoordinate2D(latitude: lat, longitude: lon))
            ?? WalkTime.estimatedSeconds(meters)
        let minutes = max(1, Int((seconds / 60).rounded()))
        return "Closest · \(Self.distanceText(meters)) · \(minutes) min walk"
    }

    private var hereCoordinate: CLLocationCoordinate2D? {
        guard let here, let lat = here.latitude, let lon = here.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private var selected: Station? {
        guard let selectedKey else { return nil }
        return runs.flatMap { $0 }.first { LineMapCanvas.key($0) == selectedKey }
    }

    /// Trains heading to the branch end picked, or all of them
    private var shownTrips: [TrainTrip] {
        guard let branchEndKey else { return trips.trips }
        return trips.trips.filter { $0.stops.last?.stopId == branchEndKey }
    }

    /// What the dashboard's map card and this screen share for the zoom between them
    static func zoomID(_ line: SubwayLine) -> String { "line-map-\(line.id)" }

    private var isCompact: Bool { sizeClass == .compact }
    private static let panelWidth: CGFloat = 360

    private var phoneStations: Bool { showsStations && !DashboardWidth.isPad }

    var body: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets
            // iPhone Duo folded: no room for the title beside the switch
            let narrow = proxy.size.width < 500
            ZStack(alignment: .topLeading) {
                // The map runs under everything, edge to edge, so nothing clips it;
                // at its whole-line size it keeps clear of the header and panel
                if !showsStations {
                    // The whole screen, centered: the panel holds nothing until a
                    // stop is tapped, and floats over the map then. A narrow screen
                    // (iPhone Duo folded) keeps the map under its band
                    let portrait = proxy.size.height > proxy.size.width
                    // Left of the zoom buttons, and as far in from the other side
                    let side = 40 + Self.headerTrailing + Self.zoomButtonsSize.width + 12
                    map(clear: EdgeInsets(
                        top: safe.top + (isCompact ? 330 : 96) + (narrow ? Self.narrowTitleHeight : 0),
                        leading: safe.leading + (isCompact || portrait ? 24 : side),
                        // The line stops above the legend, which would otherwise sit
                        // on a line that ends bottom left, like the 6
                        bottom: safe.bottom + 16 + (isCompact ? 0 : legendSize.height + 16),
                        trailing: safe.trailing + (isCompact || portrait ? 24 : side)
                    ), safe: safe)
                    .ignoresSafeArea()
                }

                VStack(alignment: .leading, spacing: 16) {
                    header(narrow: narrow)
                    if showsStations {
                        LineStationList(
                            line: line,
                            runs: runs,
                            here: here,
                            hereCaption: hereDistance.map { "Closest · \(Self.distanceText($0))" } ?? "Closest",
                            trips: trips.trips,
                            isLoaded: trips.lastUpdated != nil,
                            now: now,
                            // Side by side only with room for both: not iPhone Duo upright
                            columns: isCompact || proxy.size.width < 800 ? 1 : 2
                        )
                        .padding(.top, 8)
                    } else if isCompact {
                        // A narrow window: a band under the header
                        sidebar(ScrollView(.vertical, showsIndicators: false) { panel.padding(16) })
                            .frame(height: 240)
                    } else {
                        // Just as tall as what's in it; scrolls only when that's
                        // taller than the screen
                        ViewThatFits(in: .vertical) {
                            sidebar(panel.padding(16))
                            sidebar(ScrollView(.vertical, showsIndicators: false) { panel.padding(16) })
                        }
                        .frame(width: Self.panelWidth)
                    }
                    if !showsStations {
                        Spacer(minLength: 0)
                        // Bottom left where there's room; on a narrow screen (iPhone
                        // Duo folded) it stays in the panel, which scrolls
                        if !isCompact {
                            // On the panel's own translucent backing, so the line and
                            // its names read through but don't tangle with the text
                            sidebar(legend.padding(.vertical, 12).padding(.horizontal, 14))
                                .frame(maxWidth: Self.panelWidth, alignment: .leading)
                                .onGeometryChange(for: CGSize.self) { $0.size } action: { legendSize = $0 }
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(.horizontal, isCompact ? 20 : 40)
                .padding(.top, 16)
                .padding(.bottom, isCompact || phoneStations ? 0 : 24)
                // On iPhone Duo the stations run on to the bottom edge
                .ignoresSafeArea(.container, edges: phoneStations ? .bottom : [])
            }
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .swipeBackEnabled()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { trips.refresh() }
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
        .task(id: WalkTimes.requestID(to: hereCoordinate, from: locationManager.location)) {
            if let hereCoordinate, let location = locationManager.location {
                walkTimes.request(to: hereCoordinate, from: location)
            }
        }
        .sheet(isPresented: $showingAlerts) {
            ServiceAlertsSheet(alerts: serviceAlertsManager.alerts(for: line.id), line: line)
        }
    }

    /// The panel's dark backing over the map.
    private func sidebar<Content: View>(_ content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.black.opacity(0.82))
            )
    }

    // MARK: - Header

    /// The title's line under the header on a narrow screen, with the gap above it
    private static let narrowTitleHeight: CGFloat = 26

    @ViewBuilder
    private func header(narrow: Bool) -> some View {
        if narrow {
            // iPhone Duo folded: the title goes on a line of its own underneath
            VStack(alignment: .leading, spacing: 8) {
                headerBar(headerRow(wide: false, narrow: true))
                Text(title)
                    .font(DashboardStyle.medium(14))
                    .foregroundStyle(DashboardStyle.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(height: Self.narrowTitleHeight - 8)
                    .padding(.leading, 6)
            }
        } else {
            headerBar(headerRow)
        }
    }

    private func headerBar<Content: View>(_ row: Content) -> some View {
        row
            .padding(.vertical, 6)
            .padding(.leading, 6)
            .padding(.trailing, Self.headerTrailing)
            .background(Capsule().fill(Color.black.opacity(0.82)))
    }

    /// Between the header's last thing and its right edge; the zoom buttons line
    /// up with it
    private static let headerTrailing: CGFloat = 16

    /// The whole title and the updated note where they fit; on a narrower screen
    /// (iPhone Duo upright) the note goes and the title takes two lines
    private var headerRow: some View {
        ViewThatFits(in: .horizontal) {
            headerRow(wide: true)
            headerRow(wide: false)
        }
    }

    private func headerRow(wide: Bool, narrow: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 14) {
            BackButtons(arrowOnly: narrow) { dismiss() }

            DashboardLineBullet(line: line, size: 44)
                .padding(.leading, 6)

            if !narrow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(DashboardStyle.bold(wide ? 22 : 17))
                        .lineLimit(wide ? 1 : 2)
                        .fixedSize(horizontal: wide, vertical: false)
                    Text(subtitle)
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            MapStationsSwitch(showsStations: $showsStations)
                .fixedSize()

            if wide, let note = TimeFormatter.updatedNote(lastUpdated: trips.lastUpdated, isOffline: trips.isOffline, currentTime: now) {
                Text(note)
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                    .monospacedDigit()
                    .fixedSize()
            }
        }
    }

    private var title: String {
        let terminals = DirectionHelper.getTerminalStationNames(for: line.id, stationDataManager: stationDataManager)
        guard let north = terminals.north, let south = terminals.south else { return "\(line.label) train" }
        return "\(north) to \(south)"
    }

    private var subtitle: String {
        var keys = Set<String>()
        for station in runs.flatMap({ $0 }) { keys.insert(LineMapCanvas.key(station)) }
        let branchCount = max(ends.count - 1, 1)
        return branchCount > 1 ? "\(keys.count) stations · \(branchCount) branches" : "\(keys.count) stations"
    }

    // MARK: - Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 20) {
            if serviceAlertsManager.hasActiveAlerts(for: line.id) {
                Button {
                    showingAlerts = true
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Color(red: 250 / 255, green: 204 / 255, blue: 48 / 255))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Service change")
                                .font(DashboardStyle.bold(15))
                            Text(serviceAlertsManager.alerts(for: line.id).first?.headerText ?? "")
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
                            .fill(Color(red: 250 / 255, green: 204 / 255, blue: 48 / 255).opacity(0.12))
                    )
                }
                .buttonStyle(.plain)
            }

            if ends.count > 2 {
                branchPicker
            }

            // A tapped stop's trains, until it's closed. With none tapped the map
            // shows every train, and the closest station says so by its name
            if let selected {
                stationCard(selected, isHere: here.map(LineMapCanvas.key) == LineMapCanvas.key(selected)) {
                    selectedKey = nil
                }
            }

            if isCompact {
                legend
            }
        }
    }

    private var branchPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SHOW TRAINS TO")
                .font(DashboardStyle.medium(13))
                .tracking(0.6)
                .foregroundStyle(DashboardStyle.secondary)
            FlowChips(options: branchOptions, selected: branchEndKey ?? "all") { key in
                branchEndKey = key == "all" ? nil : key
            }
        }
    }

    private var branchOptions: [ChipOption] {
        [ChipOption(id: "all", title: "All branches")]
            + ends.map { ChipOption(id: LineMapCanvas.key($0), title: $0.display) }
    }

    private func stationCard(_ station: Station, isHere: Bool, onClose: (() -> Void)? = nil) -> some View {
        StationDeparturesCard(
            line: line,
            station: station,
            caption: isHere ? (hereDistance.map { "Closest · \(Self.distanceText($0))" } ?? "Closest") : nil,
            trips: trips.trips,
            isLoaded: trips.lastUpdated != nil,
            now: now,
            onClose: onClose
        )
    }

    /// Marks centered in one column, their meanings in line down the next
    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            legendRow("The \(line.label) stops here all day") {
                Circle().fill(Color.white).frame(width: 10, height: 10)
            }
            legendRow("Only some of the time, like late nights") {
                Circle().strokeBorder(Color.white, lineWidth: 1.5).frame(width: 10, height: 10)
            }
            legendRow(selected == nil
                      ? "Trains on the line now. Tap a stop for the next ones to reach it"
                      : "The next trains each way to the stop you tapped") {
                TrainPill(line: line, isExpress: false, text: nil, compact: true)
            }
        }
        .font(DashboardStyle.regular(13))
        .foregroundStyle(DashboardStyle.secondary)
    }

    private func legendRow<Mark: View>(_ text: String, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(alignment: .center, spacing: 10) {
            mark().frame(width: 24)
            Text(text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Map

    private func map(clear: EdgeInsets, safe: EdgeInsets) -> some View {
        GeometryReader { proxy in
            // In line with the header's switch above
            let zoomTrailing = safe.trailing + (isCompact ? 20 : 40) + Self.headerTrailing
            let zoomBottom = safe.bottom + (isCompact ? 20 : 24)
            LineMapCanvas(
                runs: runs,
                line: line,
                trips: shownTrips,
                here: here,
                hereCaption: hereCaption,
                countsDownToHere: false,
                selected: selected,
                style: .full,
                now: now,
                onTapStop: { station in
                    let key = LineMapCanvas.key(station)
                    selectedKey = selectedKey == key ? nil : key
                },
                trainsPerDirection: 2,
                zoom: zoom,
                pan: pan,
                contentInsets: clear,
                selectedContentWidth: 400,
                hiddenEdges: safe,
                covered: [
                    CGRect(
                        x: proxy.size.width - zoomTrailing - Self.zoomButtonsSize.width,
                        y: proxy.size.height - zoomBottom - Self.zoomButtonsSize.height,
                        width: Self.zoomButtonsSize.width,
                        height: Self.zoomButtonsSize.height
                    ),
                    // The legend, bottom left, where it's there
                    isCompact ? .zero : CGRect(
                        x: safe.leading + 40,
                        y: proxy.size.height - zoomBottom - legendSize.height,
                        width: legendSize.width,
                        height: legendSize.height
                    ),
                ]
            )
            .simultaneousGesture(magnify(in: proxy.size))
            .simultaneousGesture(drag)
            .overlay(alignment: .bottomTrailing) {
                zoomButtons(in: proxy.size, around: CGPoint(
                    x: (clear.leading + proxy.size.width - clear.trailing) / 2,
                    y: (clear.top + proxy.size.height - clear.bottom) / 2
                ))
                .padding(.trailing, zoomTrailing)
                .padding(.bottom, zoomBottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of the \(line.label) line")
    }

    // MARK: - Zoom

    /// Pinch to zoom, keeping the spot under the fingers in place.
    private func magnify(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomStart ?? (zoom: zoom, pan: pan)
                if zoomStart == nil { zoomStart = start }
                setZoom(start.zoom * value.magnification, about: value.startLocation, from: start, in: size)
            }
            .onEnded { _ in
                zoomStart = nil
                if zoom < 1.05 { fitWholeLine() }
            }
    }

    /// Drag to move around a zoomed map.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard zoom > 1 else { return }
                let start = panStart ?? pan
                if panStart == nil { panStart = start }
                pan = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
            }
            .onEnded { _ in panStart = nil }
    }

    private func setZoom(_ target: CGFloat, about anchor: CGPoint, from start: (zoom: CGFloat, pan: CGSize), in size: CGSize) {
        let newZoom = min(max(target, 1), Self.maxZoom)
        let ratio = newZoom / start.zoom
        let dx = anchor.x - size.width / 2
        let dy = anchor.y - size.height / 2
        pan = CGSize(width: dx - (dx - start.pan.width) * ratio, height: dy - (dy - start.pan.height) * ratio)
        zoom = newZoom
    }

    private func fitWholeLine() {
        withAnimation(.easeOut(duration: 0.25)) {
            zoom = 1
            pan = .zero
        }
    }

    /// Two 44 pt buttons with a divider between
    private static let zoomButtonsSize = CGSize(width: 44, height: 89)

    /// Plus and minus zoom about `center`, the middle of the open part of the map.
    private func zoomButtons(in size: CGSize, around center: CGPoint) -> some View {
        VStack(spacing: 0) {
            zoomButton("plus", label: "Zoom in") {
                withAnimation(.easeOut(duration: 0.25)) {
                    setZoom(zoom * 1.6, about: center, from: (zoom: zoom, pan: pan), in: size)
                }
            }
            Divider().frame(width: 44)
            zoomButton("minus", label: "Zoom out") {
                if zoom / 1.6 < 1.05 {
                    fitWholeLine()
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        setZoom(zoom / 1.6, about: center, from: (zoom: zoom, pan: pan), in: size)
                    }
                }
            }
            .disabled(zoom == 1)
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DashboardStyle.card))
    }

    private func zoomButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private static func distanceText(_ meters: Double) -> String {
        let feet = meters * 3.28084
        if feet < 1000 { return "\(Int(feet / 10) * 10) ft" }
        return String(format: "%.1f mi", feet / 5280)
    }
}

// MARK: - Pieces

struct ChipOption: Identifiable {
    let id: String
    let title: String
}

/// Choices in pills that wrap onto as many lines as they need.
struct FlowChips: View {
    let options: [ChipOption]
    let selected: String
    let pick: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options) { option in
                let isOn = option.id == selected
                Button {
                    pick(option.id)
                } label: {
                    Text(option.title)
                        .font(DashboardStyle.medium(15))
                        .foregroundStyle(isOn ? .black : .white)
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .background(
                            Capsule().fill(isOn ? Color.white : Color.clear)
                        )
                        .overlay(
                            Capsule().strokeBorder(Color.white.opacity(isOn ? 0 : 0.25), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Map or Stations, for a line's screen.
struct MapStationsSwitch: View {
    @Binding var showsStations: Bool

    var body: some View {
        HStack(spacing: 2) {
            option("Map", isOn: !showsStations) { showsStations = false }
            option("Stations", isOn: showsStations) { showsStations = true }
        }
        .padding(2)
        .background(Capsule().fill(DashboardStyle.fill))
    }

    private func option(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DashboardStyle.medium(15))
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 18)
                .frame(height: 40)
                .background(Capsule().fill(isOn ? Color(white: 0.39) : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
