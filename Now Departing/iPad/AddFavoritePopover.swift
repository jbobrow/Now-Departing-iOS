//
//  AddFavoritePopover.swift
//  Now Departing
//
//  Adding a favorite from the dashed tile (D5): one popover that steps through
//  line, station and direction. The closest station comes first, so most
//  favorites take three taps.
//

import SwiftUI
import Combine
import CoreLocation

struct AddFavoritePopover: View {
    /// The edge its tail is on: top when it opens downward
    var tailEdge: VerticalEdge = .top

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var favoritesManager: FavoritesManager
    @EnvironmentObject var locationManager: LocationManager

    @State private var line: SubwayLine?
    @State private var station: Station?
    @State private var direction: String?
    @State private var search = ""
    @StateObject private var trips = LineTripsModel()
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// iPhone Duo's inner screen: smaller circles, and the steps scroll where the
    /// screen is too short for them (sideways)
    private var isPhone: Bool { !DashboardWidth.isPad }
    private var bulletSize: CGFloat { isPhone ? 44 : 60 }
    private var bulletSpacing: CGFloat { isPhone ? 12 : 18 }

    var body: some View {
        Group {
            if line == nil {
                // Just the grid of lines, with the same room on every side, as
                // where a line is picked for the map: it needs no title
                lineStep.padding(isPhone ? 16 : 24)
            } else if isPhone, station == nil {
                // The list of stations is the part that scrolls, and gives up
                // height where the screen is short (sideways)
                steps
                    .padding(20)
                    .frame(width: 380)
            } else if isPhone {
                ScrollView(.vertical, showsIndicators: false) {
                    steps.padding(20)
                }
                .frame(width: 380)
            } else {
                steps
                    .padding(22)
                    .frame(width: 420)
                    .frame(minHeight: 520, alignment: .top)
            }
        }
        .popoverCard(tailEdge: tailEdge)
        .onReceive(timer) { now = $0 }
        .onChange(of: line?.id) { _, id in
            if let id { trips.load(lineId: id) }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let line, let station {
                directionStep(line: line, station: station)
            } else if let line {
                stationStep(line: line)
            } else {
                lineStep
            }
        }
    }

    // MARK: - Step 1: line

    private var lineStep: some View {
        LineGrid(size: bulletSize, spacing: bulletSpacing) { line in
            Button {
                self.line = line
            } label: {
                DashboardLineBullet(line: line, size: bulletSize)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(line.label) line")
        }
    }

    // MARK: - Step 2: station

    private func stationStep(line: SubwayLine) -> some View {
        let stations = stationDataManager.stations(for: line.id) ?? []
        let runs = LineMaps.runs(for: line.id, stations: stations)
        let ordered = LineMapCanvas.unique(runs.flatMap { $0 })
        let closest = closestStation(in: stations)
        let matches = search.isEmpty ? ordered : ordered.filter {
            $0.display.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search)
        }
        return VStack(alignment: .leading, spacing: 14) {
            // Back, the line picked, and the search: the step needs no title
            stepHeader(line: line, back: {
                self.line = nil
                search = ""
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(DashboardStyle.secondary)
                    TextField("Search stations", text: $search)
                        .font(DashboardStyle.regular(15))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
            }

            if search.isEmpty, let closest {
                caption("Closest")
                Button {
                    station = closest.station
                } label: {
                    HStack {
                        Text(closest.station.display)
                            .font(DashboardStyle.bold(17))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(StationDetailView.distanceText(closest.meters))
                            .font(DashboardStyle.regular(13))
                            .foregroundStyle(DashboardStyle.secondary)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.blue.opacity(0.16))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.blue.opacity(0.5), lineWidth: 1))
                    )
                }
                .buttonStyle(.plain)
            }

            caption(search.isEmpty ? "All stations" : "\(matches.count) found")
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.offset) { index, candidate in
                        Button {
                            station = candidate
                        } label: {
                            LineStopRow(
                                line: line,
                                station: candidate,
                                // Searching breaks the line into pieces, so draw dots alone
                                joinsAbove: search.isEmpty && index > 0,
                                joinsBelow: search.isEmpty && index < matches.count - 1
                            )
                        }
                        .buttonStyle(.plain)
                        if search.isEmpty, let next = matches.at(index + 1),
                           let border = BoroughBorder.between(candidate, next, line: line) {
                            border
                        }
                    }
                }
            }
            .frame(minHeight: 140, idealHeight: 300, maxHeight: 300)
        }
    }

    // MARK: - Step 3: direction

    private func directionStep(line: SubwayLine, station: Station) -> some View {
        let chosen = direction ?? "N"
        let already = favoritesManager.isFavorite(lineId: line.id, stationName: station.name, direction: chosen)
        return VStack(alignment: .leading, spacing: 14) {
            stepHeader(line: line, back: {
                self.station = nil
                direction = nil
            }) {
                Text(station.display)
                    .font(DashboardStyle.bold(20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }

            ForEach(["N", "S"], id: \.self) { option in
                let arrivals = trips.trips.arrivals(at: LineMapCanvas.key(station), direction: option, after: now)
                let isOn = option == chosen
                Button {
                    direction = option
                } label: {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(DirectionHelper.getDestination(for: line.id, direction: option))
                                .font(DashboardStyle.bold(17))
                            Text(DirectionHelper.getToTerminalStation(for: line.id, direction: option, stationDataManager: stationDataManager))
                                .font(DashboardStyle.regular(13))
                                .foregroundStyle(DashboardStyle.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(arrivals.first.map { TimeFormatter.formatArrivalTime($0.time, currentTime: now, fullText: true) } ?? "—")
                                .font(DashboardStyle.bold(22))
                                .monospacedDigit()
                            Text(arrivals.dropFirst().prefix(2).map { TimeFormatter.formatAdditionalTime($0.time, currentTime: now) }.joined(separator: ", "))
                                .font(DashboardStyle.regular(13))
                                .foregroundStyle(DashboardStyle.secondary)
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isOn ? Color.blue.opacity(0.12) : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(isOn ? Color.blue : Color.white.opacity(0.14), lineWidth: isOn ? 2 : 1)
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }

            Button {
                favoritesManager.addFavorite(
                    lineId: line.id,
                    stationName: station.name,
                    stationDisplay: station.display,
                    direction: chosen,
                    gtfsStopId: station.gtfsStopId
                )
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                // Saving a trip is a calm, deliberate moment, so it's when we ask
                ReviewPrompter.shared.recordSignificantEvent(promptIfAppropriate: true)
                dismiss()
            } label: {
                Text(already ? "Already in Favorites" : "Add to Favorites")
                    .font(DashboardStyle.bold(17))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Capsule().fill(already ? Color.white.opacity(0.14) : Color.blue))
            }
            .buttonStyle(.plain)
            .disabled(already)
            .padding(.top, 6)

            Text("Press and hold a favorite to reorder or remove it.")
                .font(DashboardStyle.regular(13))
                .foregroundStyle(DashboardStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Pieces

    /// Back, the line picked, and what the step is about
    private func stepHeader<Content: View>(line: SubwayLine, back: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, -12)
            .accessibilityLabel("Back")
            DashboardLineBullet(line: line, size: 30)
            content()
        }
        .frame(minHeight: 44)
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased())
            .font(DashboardStyle.medium(12))
            .tracking(0.6)
            .foregroundStyle(DashboardStyle.secondary)
    }

    private func closestStation(in stations: [Station]) -> (station: Station, meters: Double)? {
        guard let location = locationManager.location else { return nil }
        var best: (station: Station, meters: Double)?
        for station in stations {
            guard let coordinate = station.coordinate else { continue }
            let meters = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: location)
            if meters < Nearness.stationMeters, meters < (best?.meters ?? .infinity) { best = (station, meters) }
        }
        return best
    }
}
