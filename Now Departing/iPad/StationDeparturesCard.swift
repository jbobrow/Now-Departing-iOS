//
//  StationDeparturesCard.swift
//  Now Departing
//
//  One station on one line, drawn like a Nearby station: its name under a white
//  rule with the lines you can change to, then a row per direction. Used for the
//  closest station and a tapped stop on the line map.
//

import SwiftUI

struct StationDeparturesCard: View {
    let line: SubwayLine
    let station: Station
    /// Under the name's right side, e.g. "Closest · 350 ft"
    var caption: String? = nil
    let trips: [TrainTrip]
    let isLoaded: Bool
    let now: Date
    var onClose: (() -> Void)? = nil
    /// The rule under the last row. Off where the card has an edge of its own
    /// just below, which a rule that close would look cut off by.
    var endsWithRule = true

    @EnvironmentObject var stationDataManager: StationDataManager

    private var nameLink: some View {
        NavigationLink(value: DashboardRoute.station(station)) {
            Text(station.display)
                .font(DashboardStyle.bold(22))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every line at this station")
    }

    private var transferBullets: some View {
        ForEach(stationDataManager.transfers(at: station, from: line.id), id: \.self) { id in
            DashboardLineBullet(line: SubwayLineFactory.line(for: id), size: 22)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                // Transfers follow the name when they fit; a big complex like Times
                // Square puts them on their own line rather than squeezing the name
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        nameLink.fixedSize()
                        transferBullets
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        nameLink
                        FlowLayout(spacing: 4) { transferBullets }
                            .padding(.bottom, 10)
                    }
                }
                Spacer(minLength: 8)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DashboardStyle.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, -12)
                    .accessibilityLabel("Close")
                }
            }
            .frame(minHeight: 44)
            .padding(.top, 4)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white).frame(height: 2)
            }

            // Under the name, so a long name keeps its room
            if let caption {
                Text(caption)
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                    .lineLimit(1)
                    .padding(.top, -6)
                    .padding(.bottom, 4)
            }

            ForEach(["N", "S"], id: \.self) { direction in
                DirectionDepartureRow(
                    line: line,
                    station: station,
                    direction: direction,
                    arrivals: trips.arrivals(at: LineMapCanvas.key(station), direction: direction, after: now),
                    isLoaded: isLoaded,
                    now: now,
                    showsRule: endsWithRule || direction != "S"
                )
            }
        }
    }
}

/// One direction at a station, with the same metrics as a Nearby row: line,
/// where it's headed, the next train and the two after. Opens that direction's
/// departures.
struct DirectionDepartureRow: View {
    let line: SubwayLine
    let station: Station
    let direction: String
    let arrivals: [StopArrival]
    let isLoaded: Bool
    let now: Date
    var showsRule = true

    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager
    @EnvironmentObject var favoritesManager: FavoritesManager

    private var favorite: FavoriteItem? {
        favoritesManager.favorites.first {
            $0.lineId == line.id && $0.stationName == station.name && $0.direction == direction
        }
    }

    var body: some View {
        NavigationLink(value: NavigationRoute.times(line, station, direction)) {
            HStack(spacing: 12) {
                DashboardLineBullet(line: line, size: 38, showsAlert: serviceAlertsManager.hasActiveAlerts(for: line.id))
                VStack(alignment: .leading, spacing: 1) {
                    Text(DirectionHelper.getDestination(for: line.id, direction: direction))
                        .font(DashboardStyle.bold(17))
                        .lineLimit(1)
                    Text(DirectionHelper.getToTerminalStation(for: line.id, direction: direction, stationDataManager: stationDataManager))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 7) {
                        if let next = arrivals.first, next.isExpress {
                            ExpressDiamond(color: line.bg_color, size: 9)
                        }
                        Text(arrivals.first.map { TimeFormatter.formatArrivalTime($0.time, currentTime: now, fullText: true) } ?? (isLoaded ? "No trains" : " "))
                            .font(arrivals.isEmpty ? DashboardStyle.regular(15) : DashboardStyle.bold(22))
                            .foregroundStyle(arrivals.isEmpty ? DashboardStyle.secondary : Color.white)
                            .monospacedDigit()
                    }
                    Text(arrivals.dropFirst().prefix(2).map { TimeFormatter.formatAdditionalTime($0.time, currentTime: now) }.joined(separator: ", "))
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.white)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
                if showsRule {
                    Rectangle().fill(DashboardStyle.rule).frame(height: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let favorite {
                Button(role: .destructive) {
                    favoritesManager.removeFavorite(favorite: favorite)
                } label: {
                    Label("Remove from Favorites", systemImage: "heart.slash")
                }
            } else {
                Button {
                    favoritesManager.addFavorite(
                        lineId: line.id,
                        stationName: station.name,
                        stationDisplay: station.display,
                        direction: direction,
                        gtfsStopId: station.gtfsStopId
                    )
                } label: {
                    Label("Add to Favorites", systemImage: "heart")
                }
            }
        }
    }
}
