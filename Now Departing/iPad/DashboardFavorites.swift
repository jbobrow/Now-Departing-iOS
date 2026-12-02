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
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var trainData = FavoriteTrainDataManager()
    @State private var showingAddFavorite = false
    /// Removing and reordering (E4), started from a favorite's menu
    @State private var isEditing = false

    private var spacing: CGFloat { layout.isCompact ? 12 : 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isEditing {
                HStack(alignment: .center, spacing: 12) {
                    DashboardSectionHeader(title: "Favorites")
                        .fixedSize()
                    Text("Drag to reorder. The widget shows them in this order.")
                        .font(DashboardStyle.regular(13))
                        .foregroundStyle(DashboardStyle.secondary)
                    Spacer(minLength: 8)
                    Button {
                        withAnimation { isEditing = false }
                    } label: {
                        Text("Done")
                            .font(DashboardStyle.bold(15))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .frame(height: 44)
                            .background(Capsule().fill(Color.blue))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                DashboardSectionHeader(
                    title: "Favorites",
                    note: trainData.updatedNote(for: favoritesManager.favorites, currentTime: currentTime)
                )
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(Array(favoritesManager.favorites.enumerated()), id: \.element.id) { index, favorite in
                        FavoriteTile(
                            favorite: favorite,
                            arrivals: trainData.getTrainData(for: favorite),
                            isLoaded: trainData.isLoaded(for: favorite),
                            heroSize: layout.heroTime,
                            isCompact: layout.isCompact,
                            currentTime: currentTime,
                            isEditing: isEditing,
                            jiggle: index.isMultiple(of: 2) ? -0.7 : 0.7,
                            onEdit: { withAnimation { isEditing = true } }
                        )
                        .draggable(favorite.id)
                        .dropDestination(for: String.self) { ids, _ in
                            guard isEditing, let id = ids.first else { return false }
                            move(id, to: favorite.id)
                            return true
                        }
                        // Three tiles fill the row beside the add tile; more scroll
                        .containerRelativeFrame(.horizontal) { length, _ in
                            max(220, (length - layout.addTileWidth - 3 * spacing) / 3)
                        }
                        .frame(maxHeight: .infinity)
                    }

                    if favoritesManager.favorites.isEmpty {
                        AddFavoriteTile(title: "Add a train you take often") { showingAddFavorite = true }
                            .containerRelativeFrame(.horizontal)
                            .popover(isPresented: $showingAddFavorite, arrowEdge: .top) {
                                AddFavoritePopover()
                            }
                    } else {
                        AddFavoriteTile { showingAddFavorite = true }
                            .frame(width: layout.addTileWidth)
                            .frame(maxHeight: .infinity)
                            .popover(isPresented: $showingAddFavorite, arrowEdge: .top) {
                                AddFavoritePopover()
                            }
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
                // Nothing refreshes in the background
                if scenePhase == .active { refresh(force: true) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh(force: true) }
        }

    }

    /// Puts the favorite `id` where `target` is.
    private func move(_ id: String, to target: String) {
        let favorites = favoritesManager.favorites
        guard id != target,
              let from = favorites.firstIndex(where: { $0.id == id }),
              let to = favorites.firstIndex(where: { $0.id == target }) else { return }
        withAnimation {
            // Same sense as a list's move: the index before the move, past the target when moving later
            favoritesManager.reorderFavorites(from: IndexSet(integer: from), to: to > from ? to + 1 : to)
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
    var isEditing: Bool = false
    /// Degrees each tile rocks while editing, alternating so the row wobbles
    var jiggle: Double = 0.7
    var onEdit: (() -> Void)? = nil
    @State private var rocking = false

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
        if isEditing {
            tile
                .rotationEffect(.degrees(rocking ? jiggle : -jiggle))
                .overlay(alignment: .topLeading) {
                    Button {
                        withAnimation { favoritesManager.removeFavorite(favorite: favorite) }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color(white: 0.39)))
                            .overlay(Circle().strokeBorder(Color.black, lineWidth: 3))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: -14, y: -14)
                    .accessibilityLabel("Remove \(favorite.lineId) at \(favorite.stationDisplay)")
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) {
                        rocking = true
                    }
                }
                .onDisappear { rocking = false }
        } else {
            NavigationLink(value: NavigationRoute.times(line, station, favorite.direction)) {
                tile
            }
            .buttonStyle(.plain)
            .contextMenu {
                if let onEdit {
                    Button(action: onEdit) {
                        Label("Edit Favorites", systemImage: "arrow.left.arrow.right")
                    }
                }
                Button(role: .destructive) {
                    favoritesManager.removeFavorite(favorite: favorite)
                } label: {
                    Label("Remove from Favorites", systemImage: "heart.slash")
                }
            }
        }
    }

    private var tile: some View {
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
}
