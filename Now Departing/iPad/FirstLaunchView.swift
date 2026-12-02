//
//  FirstLaunchView.swift
//  Now Departing
//
//  iPad's first launch (D3), in place of the iPhone's walkthrough: a welcome
//  under the subway lamp and three ways to start. Each card shows it's done once
//  it is, and Get started opens the dashboard when they're ready.
//

import SwiftUI
import UIKit
import CoreLocation

struct FirstLaunchView: View {
    /// Called on Get started
    let onStarted: () -> Void
    /// "Done" when opened again from About
    var finishTitle = "Get started"

    @EnvironmentObject var locationManager: LocationManager
    @EnvironmentObject var favoritesManager: FavoritesManager
    @State private var showingAddFavorite = false

    private static let gridSlots: [String?] = ["1", "2", "3", nil, "4", "5", "6", "7", "A", "C", "E", "G",
                                               "B", "D", "F", "M", "N", "Q", "R", "W", "J", "Z", "L", nil]

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 900
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: wide ? 36 : 28) {
                    welcome(wide: wide)
                    if wide {
                        HStack(alignment: .top, spacing: 20) {
                            nearbyCard
                            favoriteCard
                            linesCard
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            nearbyCard
                            favoriteCard
                            linesCard
                        }
                    }
                    getStarted
                }
                .padding(.horizontal, wide ? 40 : 28)
                .padding(.top, 24)
                .padding(.bottom, 40)
                .frame(minHeight: proxy.size.height, alignment: .center)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.3), value: locationManager.authorizationStatus)
        .animation(.easeInOut(duration: 0.3), value: favoritesManager.favorites.count)
    }

    private var isLocationOn: Bool {
        locationManager.authorizationStatus == .authorizedWhenInUse || locationManager.authorizationStatus == .authorizedAlways
    }

    /// Opens the dashboard: always there, so nothing here is required
    private var getStarted: some View {
        VStack(spacing: 10) {
            Button(action: onStarted) {
                Text(finishTitle)
                    .font(DashboardStyle.bold(17))
                    .foregroundStyle(.black)
                    .frame(maxWidth: 420)
                    .frame(height: 56)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
            Text(isLocationOn || !favoritesManager.favorites.isEmpty
                 ? "Your dashboard is ready."
                 : "You can do any of these later, from the dashboard.")
                .font(DashboardStyle.regular(13))
                .foregroundStyle(DashboardStyle.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    // MARK: - Welcome

    private func welcome(wide: Bool) -> some View {
        HStack(alignment: .center, spacing: wide ? 40 : 24) {
            SubwayGlobeArt(height: wide ? 240 : 180)
                .frame(width: wide ? 200 : 150)
            VStack(alignment: .leading, spacing: 10) {
                Text("WELCOME")
                    .font(DashboardStyle.medium(13))
                    .tracking(0.6)
                    .foregroundStyle(DashboardStyle.secondary)
                Text("Now Departing")
                    .font(DashboardStyle.bold(wide ? 64 : 52))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                (Text("Know when your train is coming.\nThat's it. ")
                    + Text("iPad Edition, and lots more!").foregroundColor(DashboardStyle.secondary))
                    .font(DashboardStyle.regular(22))
                Text("Three ways to start. Each one becomes part of this screen as you use it.")
                    .font(DashboardStyle.regular(15))
                    .foregroundStyle(DashboardStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
    }

    // MARK: - The three ways in

    private var nearbyCard: some View {
        StartCard(
            symbol: "location.fill",
            title: "Trains near you",
            text: "Live countdowns for every train at the stations around you, with the walk to each."
        ) {
            VStack(spacing: 8) {
                SkeletonRow()
                SkeletonRow()
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                switch locationManager.authorizationStatus {
                case .authorizedWhenInUse, .authorizedAlways:
                    DoneLabel(title: "Location is on")
                case .denied, .restricted:
                    StartButton(title: "Turn on in Settings", filled: false) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                default:
                    StartButton(title: "Allow location") {
                        locationManager.enableForNearby()
                    }
                }
                Text("Only used to find stations near you, never collected.")
                    .font(DashboardStyle.regular(12))
                    .foregroundStyle(DashboardStyle.secondary)
            }
        }
    }

    private var favoriteCard: some View {
        StartCard(
            symbol: "plus",
            title: "The trains you ride",
            text: "Save a train and it sits up top with a big countdown, and in a Home Screen widget."
        ) {
            if favoritesManager.favorites.isEmpty {
                HStack(spacing: 12) {
                    DashboardLineBullet(line: SubwayLineFactory.line(for: "6"), size: 36)
                    Text("2 min")
                        .font(DashboardStyle.bold(30))
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                .accessibilityHidden(true)
            } else {
                // What they've saved so far, in place of the example
                VStack(spacing: 8) {
                    ForEach(favoritesManager.favorites.prefix(3)) { favorite in
                        HStack(spacing: 10) {
                            DashboardLineBullet(line: SubwayLineFactory.line(for: favorite.lineId), size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(favorite.stationDisplay)
                                    .font(DashboardStyle.bold(15))
                                    .lineLimit(1)
                                Text(DirectionHelper.getToDestination(for: favorite.lineId, direction: favorite.direction))
                                    .font(DashboardStyle.regular(13))
                                    .foregroundStyle(DashboardStyle.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if !favoritesManager.favorites.isEmpty {
                    DoneLabel(title: favoritesManager.favorites.count == 1 ? "1 favorite saved" : "\(favoritesManager.favorites.count) favorites saved")
                }
                StartButton(title: favoritesManager.favorites.isEmpty ? "Add a favorite" : "Add another", filled: favoritesManager.favorites.isEmpty) {
                    showingAddFavorite = true
                }
                // Center screen, where there's room, rather than a popover off the card
                .sheet(isPresented: $showingAddFavorite) {
                    AddFavoritePopover(inSheet: true)
                        .presentationDragIndicator(.visible)
                        .presentationBackground(DashboardStyle.card)
                }
            }
        }
    }

    private var linesCard: some View {
        StartCard(
            symbol: nil,
            title: "Or browse any line",
            text: "Its route, every station, and the next trains both ways."
        ) {
            // Fixed cells with the same gap across and down, so every circle has
            // equal space on all four sides
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 14), count: 4), spacing: 14) {
                ForEach(Array(Self.gridSlots.enumerated()), id: \.offset) { _, id in
                    if let id {
                        let line = SubwayLineFactory.line(for: id)
                        NavigationLink(value: DashboardRoute.lineMap(line)) {
                            DashboardLineBullet(line: line, size: 48)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(width: 48, height: 48)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        } footer: {
            Text("Tap a line to look around; you'll come back here.")
                .font(DashboardStyle.regular(12))
                .foregroundStyle(DashboardStyle.secondary)
        }
    }
}

// MARK: - Pieces

/// One way to start: an icon, what it does, a small picture of it, and how.
private struct StartCard<Art: View, Footer: View>: View {
    let symbol: String?
    let title: String
    let text: String
    @ViewBuilder let art: Art
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.blue))
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(DashboardStyle.bold(22))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(DashboardStyle.regular(15))
                .foregroundStyle(DashboardStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            art
                .padding(.vertical, 4)
            Spacer(minLength: 0)
            footer
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(DashboardStyle.card))
    }
}

private struct StartButton: View {
    let title: String
    var filled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DashboardStyle.bold(17))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Capsule().fill(filled ? Color.blue : DashboardStyle.fill))
        }
        .buttonStyle(.plain)
    }
}

/// A card's step, done.
private struct DoneLabel: View {
    let title: String

    var body: some View {
        Label(title, systemImage: "checkmark.circle.fill")
            .font(DashboardStyle.bold(17))
            .foregroundStyle(Color.green)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .transition(.opacity)
    }
}

/// A gray stand-in for a train row.
private struct SkeletonRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Color.white.opacity(0.14)).frame(width: 30, height: 30)
            RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.14)).frame(height: 12)
            RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.22)).frame(width: 44, height: 16)
        }
        .accessibilityHidden(true)
    }
}
