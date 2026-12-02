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
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager

    @StateObject private var trips = LineTripsModel()
    @State private var selectedKey: String?
    /// Stop of the branch end picked under "Show trains to"; nil for all
    @State private var branchEndKey: String?
    @State private var showingAlerts = false
    @State private var now = Date()
    /// Pinch zoom and pan; 1 and zero show the whole line
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var zoomStart: (zoom: CGFloat, pan: CGSize)?
    @State private var panStart: CGSize?
    private static let maxZoom: CGFloat = 8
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
            .min { $0.1 < $1.1 }
            .map(\.0)
    }

    private var hereDistance: Double? {
        guard let here, let lat = here.latitude, let lon = here.longitude, let location = locationManager.location else { return nil }
        return CLLocation(latitude: lat, longitude: lon).distance(from: location)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            if sizeClass == .compact {
                // A narrow window: the panel over the map
                VStack(alignment: .leading, spacing: 16) {
                    panel
                    map
                }
            } else {
                HStack(alignment: .top, spacing: 32) {
                    ScrollView(.vertical, showsIndicators: false) {
                        panel.padding(.bottom, 24)
                    }
                    .frame(width: 340)
                    map
                }
            }
        }
        .padding(.horizontal, sizeClass == .compact ? 20 : 40)
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: line.id) {
            trips.load(lineId: line.id)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                trips.refresh()
            }
        }
        .onReceive(timer) { now = $0 }
        .sheet(isPresented: $showingAlerts) {
            ServiceAlertsSheet(alerts: serviceAlertsManager.alerts(for: line.id), line: line)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                    Text("Back")
                        .font(DashboardStyle.medium(15))
                }
                .foregroundStyle(.white)
                .padding(.leading, 12)
                .padding(.trailing, 16)
                .frame(height: 44)
                .background(Capsule().fill(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.32)))
            }
            .buttonStyle(.plain)

            DashboardLineBullet(line: line, size: 44)
                .padding(.leading, 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DashboardStyle.bold(22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(subtitle)
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
            }

            Spacer(minLength: 8)

            if let note = TimeFormatter.updatedNote(lastUpdated: trips.lastUpdated, isOffline: trips.isOffline, currentTime: now) {
                Text(note)
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                    .monospacedDigit()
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

            if let here {
                closestCard(here)
            }

            legend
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

    private func closestCard(_ station: Station) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(station.display)
                    .font(DashboardStyle.bold(17))
                if let hereDistance {
                    Text("Closest · \(Self.distanceText(hereDistance))")
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                }
            }
            directions(at: station)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DashboardStyle.card))
    }

    private func directions(at station: Station) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(["N", "S"], id: \.self) { direction in
                DirectionTimesBox(
                    line: line,
                    station: station,
                    direction: direction,
                    arrivals: trips.trips.arrivals(at: LineMapCanvas.key(station), direction: direction, after: now),
                    isLoaded: trips.lastUpdated != nil,
                    now: now
                )
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle().fill(Color.white).frame(width: 10, height: 10)
                Text("The \(line.label) stops here all day")
            }
            HStack(spacing: 10) {
                Circle().strokeBorder(Color.white, lineWidth: 1.5).frame(width: 10, height: 10)
                Text("Only some of the time, like late nights")
            }
            HStack(spacing: 10) {
                TrainPill(line: line, isExpress: false, text: nil, compact: true)
                Text("The next trains each way to your closest station, or to a stop you tap")
            }
        }
        .font(DashboardStyle.regular(13))
        .foregroundStyle(DashboardStyle.secondary)
    }

    // MARK: - Map

    private var map: some View {
        GeometryReader { proxy in
            LineMapCanvas(
                runs: runs,
                line: line,
                trips: shownTrips,
                here: here,
                selected: selected,
                style: .full,
                now: now,
                onTapStop: { station in
                    let key = LineMapCanvas.key(station)
                    selectedKey = selectedKey == key ? nil : key
                },
                selectedContent: selected.map { AnyView(stopPopover($0)) },
                trainsPerDirection: 2,
                zoom: zoom,
                pan: pan
            )
            .clipped()
            .simultaneousGesture(magnify(in: proxy.size))
            .simultaneousGesture(drag)
            .overlay(alignment: .bottomTrailing) {
                zoomButtons(in: proxy.size)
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

    private func zoomButtons(in size: CGSize) -> some View {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        return VStack(spacing: 0) {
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
        .padding(12)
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

    /// What a tapped stop shows: its transfers and both directions' next trains.
    private func stopPopover(_ station: Station) -> some View {
        let transfers = stationDataManager.transfers(at: station, from: line.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text(station.display)
                    .font(DashboardStyle.bold(17))
                    .lineLimit(1)
                ForEach(transfers, id: \.self) { id in
                    DashboardLineBullet(line: SubwayLineFactory.line(for: id), size: 22)
                }
                Spacer(minLength: 8)
                Button {
                    selectedKey = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DashboardStyle.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .frame(width: 312)
            directions(at: station)
                .frame(width: 312)
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.bottom, 16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(red: 44 / 255, green: 44 / 255, blue: 46 / 255))
                .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
        )
    }

    private static func distanceText(_ meters: Double) -> String {
        let feet = meters * 3.28084
        if feet < 1000 { return "\(Int(feet / 10) * 10) ft" }
        return String(format: "%.1f mi", feet / 5280)
    }
}

// MARK: - Pieces

/// One direction at a station: where it goes, the next train and the ones after.
/// Opens that direction's departures; the heart saves it as a favorite.
struct DirectionTimesBox: View {
    let line: SubwayLine
    let station: Station
    let direction: String
    let arrivals: [StopArrival]
    let isLoaded: Bool
    let now: Date

    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var favoritesManager: FavoritesManager

    private var favorite: FavoriteItem? {
        favoritesManager.favorites.first {
            $0.lineId == line.id && $0.stationName == station.name && $0.direction == direction
        }
    }

    var body: some View {
        NavigationLink(value: NavigationRoute.times(line, station, direction)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(DirectionHelper.getDestination(for: line.id, direction: direction))
                    .font(DashboardStyle.bold(15))
                    .lineLimit(1)
                    .padding(.trailing, 30)
                Text(DirectionHelper.getToTerminalStation(for: line.id, direction: direction, stationDataManager: stationDataManager))
                    .font(DashboardStyle.regular(12))
                    .foregroundStyle(DashboardStyle.secondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let next = arrivals.first, next.isExpress {
                        ExpressDiamond(color: line.bg_color, size: 9)
                    }
                    Text(arrivals.first.map { TimeFormatter.formatArrivalTime($0.time, currentTime: now, fullText: true) } ?? (isLoaded ? "—" : " "))
                        .font(DashboardStyle.bold(22))
                        .monospacedDigit()
                }
                .padding(.top, 6)
                Text(arrivals.dropFirst().prefix(2).map { TimeFormatter.formatAdditionalTime($0.time, currentTime: now) }.joined(separator: ", "))
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                    .monospacedDigit()
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button {
                if let favorite {
                    favoritesManager.removeFavorite(favorite: favorite)
                } else {
                    favoritesManager.addFavorite(
                        lineId: line.id,
                        stationName: station.name,
                        stationDisplay: station.display,
                        direction: direction,
                        gtfsStopId: station.gtfsStopId
                    )
                }
            } label: {
                Image(systemName: favorite == nil ? "heart" : "heart.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(favorite == nil ? DashboardStyle.secondary : Color.pink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(favorite == nil ? "Add to Favorites" : "Remove from Favorites")
        }
    }
}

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
