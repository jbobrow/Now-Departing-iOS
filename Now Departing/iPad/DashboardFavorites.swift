//
//  DashboardFavorites.swift
//  Now Departing
//
//  The dashboard's row of favorites: one tile per saved train with its countdown
//  and the next few, then a dashed tile to add another.
//

import SwiftUI

struct DashboardFavoritesRow: View {
    let layout: DashboardLayout
    let currentTime: Date

    @EnvironmentObject var favoritesManager: FavoritesManager
    @StateObject private var trainData = FavoriteTrainDataManager()
    @State private var showingAddFavorite = false

    private var spacing: CGFloat { layout.isCompact ? 12 : 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardSectionHeader(
                title: "Favorites",
                note: trainData.updatedNote(for: favoritesManager.favorites, currentTime: currentTime)
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(favoritesManager.favorites) { favorite in
                        FavoriteTile(
                            favorite: favorite,
                            arrivals: trainData.getTrainData(for: favorite),
                            isLoaded: trainData.isLoaded(for: favorite),
                            heroSize: layout.heroTime,
                            isCompact: layout.isCompact,
                            currentTime: currentTime
                        )
                        // Three tiles fill the row beside the add tile; more scroll
                        .containerRelativeFrame(.horizontal) { length, _ in
                            max(220, (length - layout.addTileWidth - 3 * spacing) / 3)
                        }
                        .frame(maxHeight: .infinity)
                    }

                    if favoritesManager.favorites.isEmpty {
                        AddFavoriteTile(title: "Add a train you take often") { showingAddFavorite = true }
                            .containerRelativeFrame(.horizontal)
                    } else {
                        AddFavoriteTile { showingAddFavorite = true }
                            .frame(width: layout.addTileWidth)
                            .frame(maxHeight: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollClipDisabled()
        }
        .onAppear { refresh() }
        .onChange(of: favoritesManager.favorites) { _, _ in refresh() }
        .task {
            // Refresh while the dashboard is on screen; cancelled when it goes away
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                refresh(force: true)
            }
        }
        .sheet(isPresented: $showingAddFavorite, onDismiss: { refresh() }) {
            // Until the add-a-favorite popover (D5) lands: the iPhone's line
            // browser, where every departure screen has a favorite button
            LinesBrowseView()
        }
    }

    private func refresh(force: Bool = false) {
        for favorite in favoritesManager.favorites {
            trainData.fetchTrainData(for: favorite, force: force)
        }
    }
}

/// One favorite: line, station and direction, its countdown, and the next trains.
struct FavoriteTile: View {
    let favorite: FavoriteItem
    let arrivals: [TrainArrival]?
    let isLoaded: Bool
    let heroSize: CGFloat
    let isCompact: Bool
    let currentTime: Date

    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager
    @EnvironmentObject var favoritesManager: FavoritesManager

    private var line: SubwayLine { SubwayLineFactory.line(for: favorite.lineId) }

    private var station: Station {
        stationDataManager.findStation(lineId: favorite.lineId, name: favorite.stationName, gtfsStopId: favorite.stationGtfsStopId)
            ?? Station(display: favorite.stationDisplay, name: favorite.stationName, gtfsStopId: favorite.stationGtfsStopId)
    }

    private var upcoming: [TrainArrival] {
        (arrivals ?? []).filter { $0.arrivalTime.timeIntervalSince(currentTime) > -60 }
    }

    private var timeText: String {
        guard let next = upcoming.first else { return isLoaded ? "—" : " " }
        return TimeFormatter.formatArrivalTime(next.arrivalTime, currentTime: currentTime, fullText: true)
    }

    private var laterText: String {
        let later = upcoming.dropFirst().prefix(3).map {
            TimeFormatter.formatAdditionalTime($0.arrivalTime, currentTime: currentTime)
        }
        if later.isEmpty { return isLoaded && upcoming.isEmpty ? "No trains soon" : " " }
        return later.joined(separator: ", ")
    }

    var body: some View {
        NavigationLink(value: NavigationRoute.times(line, station, favorite.direction)) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    DashboardLineBullet(
                        line: line,
                        size: 40,
                        showsAlert: serviceAlertsManager.hasActiveAlerts(for: favorite.lineId)
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(favorite.stationDisplay)
                            .font(DashboardStyle.bold(15))
                            .lineLimit(1)
                        Text(DirectionHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction, stationDataManager: stationDataManager))
                            .font(DashboardStyle.regular(13))
                            .foregroundStyle(DashboardStyle.secondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 10) {
                    if let next = upcoming.first, next.isExpress {
                        ExpressDiamond(color: line.bg_color, size: 12)
                    }
                    Text(timeText)
                        .font(DashboardStyle.bold(heroSize))
                        .tracking(-1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .monospacedDigit()
                }
                // Times centered under the station; the diamond rides with the time
                .frame(maxWidth: .infinity)
                .padding(.top, 10)

                Text(laterText)
                    .font(DashboardStyle.regular(15))
                    .foregroundStyle(DashboardStyle.secondary)
                    .lineLimit(1)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.vertical, 18)
            .padding(.horizontal, isCompact ? 16 : 20)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(DashboardStyle.card)
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                favoritesManager.removeFavorite(favorite: favorite)
            } label: {
                Label("Remove from Favorites", systemImage: "heart.slash")
            }
        }
    }
}
