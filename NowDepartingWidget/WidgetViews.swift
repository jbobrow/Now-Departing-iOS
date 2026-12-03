//
//  WidgetViews.swift
//  NowDepartingWidget
//
//  Widget UI views for small, medium, and large widgets
//

import SwiftUI
import WidgetKit

// MARK: - Main Widget Entry View

struct NowDepartingWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: TrainEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallWidgetView(entry: entry)
            case .systemMedium:
                MediumWidgetView(entry: entry)
            case .systemLarge:
                LargeWidgetView(entry: entry)
            case .systemExtraLarge:
                ExtraLargeWidgetView(entry: entry)
            case .accessoryCircular, .accessoryRectangular, .accessoryInline:
                SmallWidgetView(entry: entry)
            @unknown default:
                SmallWidgetView(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            Color.black
        }
        // Rows of several favorites link to their own; anywhere else opens the first
        .widgetURL(entry.favorites.first?.favoriteItem.widgetURL)
    }
}

extension FavoriteItem {
    /// Opens this favorite's times on the app's Favorites page.
    var widgetURL: URL? {
        var components = URLComponents()
        components.scheme = "nowdeparting"
        components.host = "train"
        components.queryItems = [
            URLQueryItem(name: "lineId", value: lineId),
            URLQueryItem(name: "stationName", value: stationName),
            URLQueryItem(name: "stationDisplay", value: stationDisplay),
            URLQueryItem(name: "direction", value: direction),
            URLQueryItem(name: "stationGtfsStopId", value: stationGtfsStopId)
        ]
        return components.url
    }
}

// MARK: - Small Widget View

struct SmallWidgetView: View {
    var entry: TrainEntry

    var body: some View {
        if let data = entry.favorites.first {
            let favorite = data.favoriteItem
            let line = getSubwayLine(for: favorite.lineId)

            VStack(spacing: 0) {
                // Top row: Line badge and update time
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top) {
                        WidgetLineBullet(line: line, size: 44, fontSize: 28)

                        Spacer()

                        VStack(alignment: .trailing) {
                            Text("Last updated")
                                .font(.custom("HelveticaNeue", size: 10))
                                .foregroundColor(.white.opacity(0.5))
                            RelativeTimeView(date: entry.lastUpdated)
                                .font(.custom("HelveticaNeue", size: 10))
                                .foregroundColor(.white.opacity(0.5))
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }

                Spacer(minLength: 0)

                // Center: train time
                VStack(spacing: 2) {
                    if !entry.errorMessage.isEmpty {
                        Text("--")
                            .font(.custom("HelveticaNeue-Bold", size: 32))
                            .foregroundColor(.white)
                    } else if !data.nextTrains.isEmpty {
                        DynamicTrainTimeView(arrivalDate: data.nextTrains[0], entryDate: entry.date, fullText: true, isExpress: data.isExpress(data.nextTrains[0]), lineColor: line.bg_color, fontSize: 32)
                            .font(.custom("HelveticaNeue-Bold", size: 32))
                            .foregroundColor(.white)

                        if data.nextTrains.count > 1 {
                            HStack(spacing: 4) {
                                ForEach(Array(data.nextTrains.dropFirst().prefix(2).enumerated()), id: \.offset) { index, trainDate in
                                    // The comma rides with its time, so the gap falls after it, not before
                                    HStack(spacing: 0) {
                                        DynamicTrainTimeView(arrivalDate: trainDate, entryDate: entry.date, fullText: false, isExpress: data.isExpress(trainDate), lineColor: line.bg_color, fontSize: 13)
                                        if index < data.nextTrains.dropFirst().prefix(2).count - 1 {
                                            Text(",")
                                        }
                                    }
                                }
                            }
                            .font(.custom("HelveticaNeue", size: 13))
                            .foregroundColor(.white.opacity(0.6))
                            .padding(.top, 2)
                        }
                    } else {
                        Text("--")
                            .font(.custom("HelveticaNeue-Bold", size: 32))
                            .foregroundColor(.white)
                    }
                }

                Spacer(minLength: 0)

                // Bottom: Station name and destination
                VStack(spacing: 2) {
                    Text(favorite.stationDisplay)
                        .font(.custom("HelveticaNeue-Bold", size: 13))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    Text(TerminalStationsHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction))
                        .font(.custom("HelveticaNeue", size: 11))
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "star.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.yellow)
                Text("Add a favorite\nin the app")
                    .font(.custom("HelveticaNeue", size: 14))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }
}

// MARK: - Medium Widget View

struct MediumWidgetView: View {
    var entry: TrainEntry

    var body: some View {
        if entry.favorites.count >= 2 {
            DualFavoriteCompactView(entry: entry)
        } else if let data = entry.favorites.first {
            let favorite = data.favoriteItem
            let line = getSubwayLine(for: favorite.lineId)

            VStack(spacing: 8) {
                Spacer(minLength: 0)

                HStack(spacing: 16) {
                    // Left side - Line and station info
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            WidgetLineBullet(line: line, size: 48, fontSize: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(favorite.stationDisplay)
                                    .font(.custom("HelveticaNeue-Bold", size: 16))
                                    .foregroundColor(.white)
                                    .lineLimit(2)
                                Text(TerminalStationsHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction))
                                    .font(.custom("HelveticaNeue", size: 12))
                                    .foregroundColor(.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                // Right side - train times
                VStack(spacing: 4) {
                    if !entry.errorMessage.isEmpty {
                        Text("--")
                            .font(.custom("HelveticaNeue-Bold", size: 28))
                            .foregroundColor(.white.opacity(0.6))
                    } else if !data.nextTrains.isEmpty {
                        DynamicTrainTimeView(arrivalDate: data.nextTrains[0], entryDate: entry.date, fullText: true, isExpress: data.isExpress(data.nextTrains[0]), lineColor: line.bg_color, fontSize: 28)
                            .font(.custom("HelveticaNeue-Bold", size: 28))
                            .foregroundColor(.white)

                        if data.nextTrains.count > 1 {
                            HStack(spacing: 4) {
                                ForEach(Array(data.nextTrains.dropFirst().prefix(2).enumerated()), id: \.offset) { index, trainDate in
                                    // The comma rides with its time, so the gap falls after it, not before
                                    HStack(spacing: 0) {
                                        DynamicTrainTimeView(arrivalDate: trainDate, entryDate: entry.date, fullText: false, isExpress: data.isExpress(trainDate), lineColor: line.bg_color, fontSize: 14)
                                        if index < data.nextTrains.dropFirst().prefix(2).count - 1 {
                                            Text(",")
                                        }
                                    }
                                }
                            }
                            .font(.custom("HelveticaNeue", size: 14))
                            .foregroundColor(.white.opacity(0.6))
                        }
                    } else {
                        Text("--")
                            .font(.custom("HelveticaNeue-Bold", size: 28))
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                }

                Spacer(minLength: 0)

                // Update time, centered on the bottom edge
                RelativeTimeView(date: entry.lastUpdated, prefix: "Last updated")
                    .font(.custom("HelveticaNeue", size: 9))
                    .foregroundColor(.white.opacity(0.5))
            }
        } else {
            HStack {
                Image(systemName: "star.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.yellow)
                Text("Add a favorite in the app")
                    .font(.custom("HelveticaNeue", size: 16))
                    .foregroundColor(.white)
            }
            .padding()
        }
    }
}

// MARK: - Large Widget View

struct LargeWidgetView: View {
    var entry: TrainEntry

    var body: some View {
        if entry.favorites.count >= 2 {
            // Multi-favorite layout (2–4 favorites)
            MultiFavoriteView(entry: entry, maxFavorites: 4)
        } else if let data = entry.favorites.first {
            // Single-favorite layout
            SingleFavoriteLargeView(data: data, entry: entry)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "star.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.yellow)
                Text("Add a favorite in the app")
                    .font(.custom("HelveticaNeue-Bold", size: 18))
                    .foregroundColor(.white)
                Text("Go to a station and tap 'Add to Favorites'")
                    .font(.custom("HelveticaNeue", size: 14))
                    .foregroundColor(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            .padding()
        }
    }
}

// MARK: - Single Favorite Large View

struct SingleFavoriteLargeView: View {
    let data: FavoriteTrainData
    let entry: TrainEntry

    var body: some View {
        let favorite = data.favoriteItem
        let line = getSubwayLine(for: favorite.lineId)

        VStack(spacing: 16) {
            // Header
            HStack(alignment: .top, spacing: 12) {
                WidgetLineBullet(line: line, size: 72, fontSize: 50)

                VStack(alignment: .leading, spacing: 4) {
                    Text(favorite.stationDisplay)
                        .font(.custom("HelveticaNeue-Bold", size: 24))
                        .foregroundColor(.white)
                    Text(TerminalStationsHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction))
                        .font(.custom("HelveticaNeue", size: 16))
                        .foregroundColor(.white.opacity(0.6))
                }
                Spacer()
            }

            // Update time
            HStack {
                RelativeTimeView(date: entry.lastUpdated, prefix: "Last updated")
                    .font(.custom("HelveticaNeue", size: 11))
                    .foregroundColor(.white.opacity(0.5))
                Spacer()
            }

            Divider()
                .background(Color.white.opacity(0.3))

            // Train times
            if !entry.errorMessage.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.orange)
                    Text(entry.errorMessage)
                        .font(.custom("HelveticaNeue", size: 14))
                        .foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                }
                Spacer()
            } else if !data.nextTrains.isEmpty {
                VStack(spacing: 12) {
                    // Primary time
                    DynamicTrainTimeView(arrivalDate: data.nextTrains[0], entryDate: entry.date, fullText: true, isExpress: data.isExpress(data.nextTrains[0]), lineColor: line.bg_color, fontSize: 72)
                        .font(.custom("HelveticaNeue-Bold", size: 72))
                        .foregroundColor(.white)

                    // Additional times
                    if data.nextTrains.count > 1 {
                        HStack(spacing: 4) {
                            ForEach(Array(data.nextTrains.dropFirst().prefix(5).enumerated()), id: \.offset) { index, trainDate in
                                // The comma rides with its time, so the gap falls after it, not before
                                HStack(spacing: 0) {
                                    DynamicTrainTimeView(arrivalDate: trainDate, entryDate: entry.date, fullText: false, isExpress: data.isExpress(trainDate), lineColor: line.bg_color, fontSize: 20)
                                    if index < data.nextTrains.dropFirst().prefix(5).count - 1 {
                                        Text(",")
                                    }
                                }
                            }
                        }
                        .font(.custom("HelveticaNeue", size: 20))
                        .foregroundColor(.white.opacity(0.6))
                    }
                }

                Spacer()
            } else {
                Spacer()
                Text("No trains")
                    .font(.custom("HelveticaNeue", size: 18))
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
            }
        }
        .padding(24)
    }
}

// MARK: - Multi Favorite View (Large: 2–4 favorites)

struct MultiFavoriteView: View {
    let entry: TrainEntry
    let maxFavorites: Int

    var body: some View {
        let favorites = Array(entry.favorites.prefix(maxFavorites))

        VStack(spacing: 0) {
            ForEach(Array(favorites.enumerated()), id: \.offset) { index, data in
                linked(FavoriteRowView(data: data, entryDate: entry.date),
                       to: data.favoriteItem.widgetURL)
                    .padding(.horizontal, 16)
                    .padding(.top, index == 0 ? 12 : 0)

                if index < favorites.count - 1 {
                    Divider()
                        .background(Color.white.opacity(0.2))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
            }

            Spacer(minLength: 0)

            // Update time, centered on the bottom edge
            RelativeTimeView(date: entry.lastUpdated, prefix: "Last updated")
                .font(.custom("HelveticaNeue", size: 9))
                .foregroundColor(.white.opacity(0.5))
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
    }
}

extension MultiFavoriteView {
    /// The row opens its own favorite when tapped.
    @ViewBuilder
    private func linked(_ row: some View, to url: URL?) -> some View {
        if let url {
            Link(destination: url) { row }
        } else {
            row
        }
    }
}

// MARK: - Dual Favorite Compact View (Medium: 2 favorites)

struct DualFavoriteCompactView: View {
    let entry: TrainEntry

    var body: some View {
        MultiFavoriteView(entry: entry, maxFavorites: 2)
    }
}

/// A compact row showing a single favorite's line, station, destination, and next trains.
/// Used within the dual-favorite large widget layout.
struct FavoriteRowView: View {
    let data: FavoriteTrainData
    let entryDate: Date

    var body: some View {
        let favorite = data.favoriteItem
        let line = getSubwayLine(for: favorite.lineId)

        HStack(spacing: 12) {
            // Line badge
            WidgetLineBullet(line: line, size: 44, fontSize: 28)

            // Station info
            VStack(alignment: .leading, spacing: 2) {
                Text(favorite.stationDisplay)
                    .font(.custom("HelveticaNeue-Bold", size: 15))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(TerminalStationsHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction))
                    .font(.custom("HelveticaNeue", size: 12))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
            }

            Spacer()

            // Train times
            VStack(alignment: .trailing, spacing: 4) {
                if !data.nextTrains.isEmpty {
                    DynamicTrainTimeView(arrivalDate: data.nextTrains[0], entryDate: entryDate, fullText: true, isExpress: data.isExpress(data.nextTrains[0]), lineColor: line.bg_color, fontSize: 28)
                        .font(.custom("HelveticaNeue-Bold", size: 28))
                        .foregroundColor(.white)

                    if data.nextTrains.count > 1 {
                        HStack(spacing: 4) {
                            ForEach(Array(data.nextTrains.dropFirst().prefix(2).enumerated()), id: \.offset) { index, trainDate in
                                // The comma rides with its time, so the gap falls after it, not before
                                HStack(spacing: 0) {
                                    DynamicTrainTimeView(arrivalDate: trainDate, entryDate: entryDate, fullText: false, isExpress: data.isExpress(trainDate), lineColor: line.bg_color, fontSize: 13)
                                    if index < data.nextTrains.dropFirst().prefix(2).count - 1 {
                                        Text(",")
                                    }
                                }
                            }
                        }
                        .font(.custom("HelveticaNeue", size: 13))
                        .foregroundColor(.white.opacity(0.6))
                    }
                } else {
                    Text("--")
                        .font(.custom("HelveticaNeue-Bold", size: 28))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Helper Views

struct DirectionalBackground: View {
    let direction: String
    let lineColor: Color

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                let width = geometry.size.width
                let height = geometry.size.height

                if direction == "N" {
                    // Northbound - curve at top
                    path.move(to: CGPoint(x: 0, y: height * 0.3))
                    path.addQuadCurve(
                        to: CGPoint(x: width, y: height * 0.3),
                        control: CGPoint(x: width / 2, y: 0)
                    )
                    path.addLine(to: CGPoint(x: width, y: height))
                    path.addLine(to: CGPoint(x: 0, y: height))
                    path.closeSubpath()
                } else {
                    // Southbound - curve at bottom
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: width, y: 0))
                    path.addLine(to: CGPoint(x: width, y: height * 0.7))
                    path.addQuadCurve(
                        to: CGPoint(x: 0, y: height * 0.7),
                        control: CGPoint(x: width / 2, y: height)
                    )
                    path.closeSubpath()
                }
            }
            .fill(lineColor.opacity(0.15))
        }
    }
}

// MARK: - Helper Functions

func getSubwayLine(for lineId: String) -> SubwayLine {
    return SubwayLineFactory.line(for: lineId)
}

// MARK: - Dynamic Time Views

/// Displays a train's remaining time as "X min" or "Now", computed against the entry's
/// scheduled display date so pre-rendered snapshots show the correct minute count.
/// The timeline provider bakes an entry per minute; the self-updating date styles can't
/// be used here because none of them match the app's minute-only "X min" design.
struct DynamicTrainTimeView: View {
    let arrivalDate: Date
    let entryDate: Date
    let fullText: Bool
    /// Diamond-express trips get a diamond in the line's color before the time.
    var isExpress: Bool = false
    var lineColor: Color = .white
    /// The font size the caller sets, used to size the diamond.
    var fontSize: CGFloat = 14

    var body: some View {
        // Use entryDate (the timeline entry's scheduled display time) rather than Date()
        // so pre-rendered snapshots bake in the correct minute count for when they'll be shown.
        let secondsUntil = arrivalDate.timeIntervalSince(entryDate)

        if secondsUntil <= 0 {
            EmptyView()
        } else if secondsUntil < 60 {
            ExpressMark.label("Now", isExpress: isExpress, color: lineColor, fontSize: fontSize, textOnly: true)
        } else {
            let minutes = Int(secondsUntil) / 60
            ExpressMark.label(fullText ? "\(minutes) min" : "\(minutes)m", isExpress: isExpress, color: lineColor, fontSize: fontSize, textOnly: true)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

/// View that displays relative time since last update using native SwiftUI dynamic text
struct RelativeTimeView: View {
    let date: Date
    /// Words before the time on the same line, e.g. "Last updated 3 min, 21 sec"
    var prefix: String? = nil

    var body: some View {
        // Use native SwiftUI .relative style for dynamic "X ago" text in widgets
        // This is the only way to get truly dynamic "time ago" in widgets
        if let prefix {
            // A relative date fills the width it's given, so center its words within it
            (Text(prefix + " ") + Text(date, style: .relative))
                .lineLimit(1)
                .multilineTextAlignment(.center)
        } else {
            Text(date, style: .relative)
        }
    }
}

// MARK: - Extra Large Widget View (iPad)

/// The dashboard's top half on the Home Screen: up to three favorites, then the
/// closest station's trains.
struct ExtraLargeWidgetView: View {
    var entry: TrainEntry
    @Environment(\.widgetRenderingMode) private var renderingMode

    private static let card = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    private static let secondary = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)

    /// The layout holds still whatever's in it: three favorite spots, then the
    /// closest station's four rows, with faint placeholders where there's nothing yet.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { index in
                    // Each spot keeps its place; one with nothing picked stays empty
                    if let data = entry.slots.map({ $0.at(index) ?? nil }) ?? entry.favorites.at(index) {
                        linked(favoriteTile(data), to: data.favoriteItem.widgetURL)
                    } else {
                        placeholder(cornerRadius: 22) {
                            if index == 0 && entry.favorites.isEmpty {
                                Text("Add favorites in the app")
                                    .font(.custom("HelveticaNeue", size: 13))
                                    .foregroundColor(Self.secondary)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: entry.showsNearby ? 136 : .infinity)

            if entry.showsNearby {
                nearbySection(entry.nearby)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Favorites

    private func favoriteTile(_ data: FavoriteTrainData) -> some View {
        let favorite = data.favoriteItem
        let line = getSubwayLine(for: favorite.lineId)
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                bullet(line, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(favorite.stationDisplay)
                        .font(.custom("HelveticaNeue-Bold", size: 13))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(TerminalStationsHelper.getToTerminalStation(for: favorite.lineId, direction: favorite.direction))
                        .font(.custom("HelveticaNeue", size: 12))
                        .foregroundColor(Self.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 2)
            // Times centered, like the dashboard's tiles
            if let first = data.nextTrains.first {
                DynamicTrainTimeView(arrivalDate: first, entryDate: entry.date, fullText: true, isExpress: data.isExpress(first), lineColor: line.bg_color, fontSize: 34)
                    .font(.custom("HelveticaNeue-Bold", size: 34))
                    .foregroundColor(.white)
            } else {
                Text("--")
                    .font(.custom("HelveticaNeue-Bold", size: 34))
                    .foregroundColor(Self.secondary)
            }
            Text(laterText(data.nextTrains))
                .font(.custom("HelveticaNeue", size: 12))
                .foregroundColor(Self.secondary)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(cardFill))
    }

    // MARK: Closest station

    private func nearbySection(_ nearby: NearbyWidgetStation?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(nearby?.name ?? "Closest station")
                    .font(.custom("HelveticaNeue-Bold", size: 17))
                    .foregroundColor(nearby == nil ? Self.secondary : .white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if nearby != nil {
                    RelativeTimeView(date: entry.lastUpdated, prefix: "Updated")
                        .font(.custom("HelveticaNeue", size: 12))
                        .foregroundColor(Self.secondary)
                        .frame(maxWidth: 200, alignment: .trailing)
                } else {
                    Text("Appears once the app finds trains near you")
                        .font(.custom("HelveticaNeue", size: 12))
                        .foregroundColor(Self.secondary)
                }
            }
            .padding(.top, 4)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(nearby == nil ? 0.25 : 1)).frame(height: 2)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(0..<4, id: \.self) { index in
                    if let row = nearby?.rows.at(index) {
                        linked(nearbyRow(row), to: row.url)
                    } else {
                        placeholder(cornerRadius: 14) { EmptyView() }
                            .frame(height: 50)
                    }
                }
            }
        }
    }

    private func nearbyRow(_ row: NearbyWidgetRow) -> some View {
        let line = getSubwayLine(for: row.lineId)
        return HStack(spacing: 10) {
            bullet(line, size: 34)
            Text(TerminalStationsHelper.getToTerminalStation(for: row.lineId, direction: row.direction))
                .font(.custom("HelveticaNeue-Bold", size: 15))
                .foregroundColor(.white)
                .lineLimit(1)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                if let first = row.trains.first {
                    DynamicTrainTimeView(arrivalDate: first, entryDate: entry.date, fullText: true, isExpress: row.isExpress(first), lineColor: line.bg_color, fontSize: 22)
                        .font(.custom("HelveticaNeue-Bold", size: 22))
                        .foregroundColor(.white)
                } else {
                    Text("--")
                        .font(.custom("HelveticaNeue-Bold", size: 22))
                        .foregroundColor(Self.secondary)
                }
                Text(laterText(row.trains))
                    .font(.custom("HelveticaNeue", size: 12))
                    .foregroundColor(Self.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardFill))
    }

    // MARK: Pieces

    /// An empty spot, barely there.
    private func placeholder<Content: View>(cornerRadius: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
            )
            .overlay(content())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bullet(_ line: SubwayLine, size: CGFloat) -> some View {
        WidgetLineBullet(line: line, size: size)
    }

    /// The cards' fill: the dashboard's dark gray in full color; tinted and clear
    /// Home Screens draw it in their tint, so there it's a faint wash instead.
    private var cardFill: Color {
        renderingMode == .fullColor ? Self.card : Color.white.opacity(0.1)
    }

    /// The two trains after the next, like "6m, 12m"
    private func laterText(_ trains: [Date]) -> String {
        trains.dropFirst().prefix(2)
            .map { "\(max(1, Int($0.timeIntervalSince(entry.date)) / 60))m" }
            .joined(separator: ", ")
    }

    @ViewBuilder
    private func linked(_ content: some View, to url: URL?) -> some View {
        if let url {
            Link(destination: url) { content }
        } else {
            content
        }
    }
}

// MARK: - Line Bullet

/// A line's circle. Tinted and clear Home Screens draw a widget in a single tint,
/// where a filled circle would swallow its letter, so there it's drawn as an
/// outline in the accent tint instead.
struct WidgetLineBullet: View {
    let line: SubwayLine
    let size: CGFloat
    var fontSize: CGFloat? = nil

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            Text(line.label)
                .font(.custom("HelveticaNeue-Bold", size: fontSize ?? size * 0.67))
                .foregroundColor(line.fg_color)
                .frame(width: size, height: size)
                .background(Circle().fill(line.bg_color))
        } else {
            Text(line.label)
                .font(.custom("HelveticaNeue-Bold", size: fontSize ?? size * 0.67))
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(lineWidth: max(1.5, size * 0.06)))
                .widgetAccentable()
        }
    }
}

private extension Array {
    func at(_ index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
