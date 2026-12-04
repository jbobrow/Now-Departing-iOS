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
    @Environment(\.dashboardHome) private var dashboardHome
    @StateObject private var trainData = FavoriteTrainDataManager()
    @State private var showingAddFavorite = false
    /// Removing and reordering (E4), started from a favorite's menu
    @State private var isEditing = false
    /// While a tile is dragged: the order as it's being rearranged, which tile,
    /// where it started, and how far it sits from its slot
    @State private var order: [FavoriteItem]?
    @State private var draggingId: String?
    @State private var dragStart = 0
    @State private var dragOffset: CGFloat = 0
    @State private var tileWidth: CGFloat = 240
    /// True only while a finger is down; resets on its own if the system cancels
    /// the drag, so a lost touch can't leave the row stuck mid-drag
    @GestureState private var isDragging = false

    private var shown: [FavoriteItem] { order ?? favoritesManager.favorites }

    private var spacing: CGFloat { layout.isCompact ? 12 : 16 }

    /// A favorite's width in a row `length` wide: three (two on an upright iPhone
    /// Duo) fill it beside the narrow add tile
    private func tileWidth(in length: CGFloat) -> CGFloat {
        max(layout.isPhone ? 160 : 220, (length - layout.addTileWidth - layout.tilesInView * spacing) / layout.tilesInView)
    }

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
                        endEditing()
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
            }
            // No header otherwise: the tiles say what they are, the empty row's
            // tile names itself, and Nearby's header has the same "Updated" note

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, favorite in
                        FavoriteTile(
                            favorite: favorite,
                            arrivals: trainData.getTrainData(for: favorite),
                            isLoaded: trainData.isLoaded(for: favorite),
                            heroSize: layout.heroTime,
                            isCompact: layout.isCompact,
                            currentTime: currentTime,
                            isEditing: isEditing,
                            // By the saved order, which holds still mid-drag, so a
                            // tile sliding past doesn't jump to the other swing
                            jiggle: (favoritesManager.favorites.firstIndex { $0.id == favorite.id } ?? index).isMultiple(of: 2) ? -0.7 : 0.7,
                            isLifted: draggingId == favorite.id,
                            onEdit: { withAnimation { isEditing = true } }
                        )
                        // While editing, drag a tile along the row; the others make room
                        .scaleEffect(draggingId == favorite.id ? 1.04 : 1)
                        .offset(x: draggingId == favorite.id ? dragOffset : 0)
                        .zIndex(draggingId == favorite.id ? 1 : 0)
                        .highPriorityGesture(reorder(favorite), including: isEditing ? .all : .subviews)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tileWidth = $0 }
                        // Three tiles (two on an upright iPhone Duo) fill the row beside the add tile; more scroll
                        .containerRelativeFrame(.horizontal) { length, _ in tileWidth(in: length) }
                        .frame(maxHeight: .infinity)
                    }

                    if favoritesManager.favorites.isEmpty {
                        AddFavoriteTile(title: "Add a train to Favorites") { showingAddFavorite = true }
                            .containerRelativeFrame(.horizontal)
                            .popover(isPresented: $showingAddFavorite, arrowEdge: .top) {
                                AddFavoritePopover()
                            }
                    } else if CGFloat(favoritesManager.favorites.count) < layout.tilesInView {
                        // With room in the row, the size of the favorites beside it
                        AddFavoriteTile(title: "Add favorite") { showingAddFavorite = true }
                            .containerRelativeFrame(.horizontal) { length, _ in tileWidth(in: length) }
                            .frame(maxHeight: .infinity)
                            .popover(isPresented: $showingAddFavorite, arrowEdge: .top) {
                                AddFavoritePopover()
                            }
                    } else {
                        // A full row: narrow, so it still shows without scrolling
                        AddFavoriteTile { showingAddFavorite = true }
                            .frame(width: layout.addTileWidth)
                            .frame(maxHeight: .infinity)
                            .popover(isPresented: $showingAddFavorite, arrowEdge: .top) {
                                AddFavoritePopover()
                            }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .coordinateSpace(.named(Self.rowSpace))
            }
            .scrollClipDisabled()
            .scrollDisabled(draggingId != nil)
            .onChange(of: isDragging) { _, dragging in
                // Ended or cancelled, either way
                if !dragging, draggingId != nil { finishDrag() }
            }
        }
        // Fresh on coming back from another screen, as Nearby and the map are, so
        // the three stay on one copy of the times
        .onAppear { refresh(force: true) }
        .onChange(of: favoritesManager.favorites) { _, _ in refresh() }
        // In step with Nearby and the line map; nothing refreshes in the background
        .onReceive(DashboardRefresh.tick) { _ in
            if scenePhase == .active { refresh(force: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh(force: true) }
            // Leaving the app finishes editing, as Done would
            if phase == .background { endEditing() }
        }
        // So does opening another screen: a train, a station, a line map
        .onChange(of: dashboardHome?.depth ?? 0) { _, depth in
            if depth > 0 { endEditing() }
        }
        .onDisappear { endEditing() }

    }

    private static let rowSpace = "favoritesRow"

    /// Drags a tile to a new place in the row. The others slide aside as it passes
    /// their middle; the new order is saved when it's let go.
    private func reorder(_ favorite: FavoriteItem) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.rowSpace))
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                var list = order ?? favoritesManager.favorites
                if draggingId == nil {
                    dragStart = list.firstIndex { $0.id == favorite.id } ?? 0
                    order = list
                    withAnimation(.easeOut(duration: 0.15)) { draggingId = favorite.id }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                let step = tileWidth + spacing
                let target = min(max(dragStart + Int((value.translation.width / step).rounded()), 0), list.count - 1)
                if let current = list.firstIndex(where: { $0.id == favorite.id }), current != target {
                    list.move(fromOffsets: IndexSet(integer: current), toOffset: target > current ? target + 1 : target)
                    withAnimation(.easeInOut(duration: 0.2)) { order = list }
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                // Keep the tile under the finger, whatever slot it's in now
                let slot = (order ?? list).firstIndex { $0.id == favorite.id } ?? dragStart
                dragOffset = value.translation.width - CGFloat(slot - dragStart) * step
            }
    }

    /// Done, or anything that takes them away from the dashboard: a drag in
    /// progress is saved where it is, and the tiles stop wobbling.
    private func endEditing() {
        guard isEditing else { return }
        if draggingId != nil { finishDrag() }
        withAnimation { isEditing = false }
    }

    /// Saves where the dragged tile ended up and puts the row back to rest.
    private func finishDrag() {
        if let order, let id = draggingId,
           let from = favoritesManager.favorites.firstIndex(where: { $0.id == id }),
           let to = order.firstIndex(where: { $0.id == id }), from != to {
            // Same sense as a list's move: past the target when moving later
            favoritesManager.reorderFavorites(from: IndexSet(integer: from), to: to > from ? to + 1 : to)
        }
        withAnimation(.spring(duration: 0.3)) {
            dragOffset = 0
            draggingId = nil
            order = nil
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
    /// Being dragged: held still, like a lifted Home Screen icon
    var isLifted = false
    var onEdit: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            // Rocks by the clock rather than by a repeating animation, so tiles
            // keep wobbling while others slide past them, until editing ends
            TimelineView(.animation(paused: reduceMotion || isLifted)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate * 2 * .pi / 0.28
                tile
                    .overlay(alignment: .topLeading) { removeButton }
                    .rotationEffect(.degrees(reduceMotion || isLifted ? 0 : sin(phase) * jiggle))
            }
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

    /// The minus at the tile's corner while editing
    private var removeButton: some View {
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
