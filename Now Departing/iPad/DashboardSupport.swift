//
//  DashboardSupport.swift
//  Now Departing
//
//  When iPad shows the dashboard instead of the tabs, which arrangement fits the
//  window, and the small pieces every part of the dashboard shares.
//

import SwiftUI
import Combine
import UIKit
import CoreLocation

// MARK: - When to show it

/// The dashboard replaces the tabs on iPad in windows at least 700 pt wide. Narrower
/// windows (Split View, Slide Over, small Stage Manager windows) keep the tabs.
/// On iPhone it takes a screen at least 600 pt both ways: iPhone Duo's inner
/// screen (669 × 951), never its outer one (466 × 678) or a big iPhone turned
/// sideways (956 × 440).
enum DashboardWidth {
    static let minimum: CGFloat = 700
    /// iPhone's minimum, across and down
    static let phoneMinimum: CGFloat = 600
    /// Extra width needed to come back to the dashboard once a window has dropped
    /// below the minimum, so dragging a window's edge near the line doesn't flicker.
    static let hysteresis: CGFloat = 20

    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Whether a window `width` wide shows the dashboard, given whether it does now.
    static func usesDashboard(width: CGFloat, current: Bool) -> Bool {
        guard isPad else { return false }
        return width >= (current ? minimum : minimum + hysteresis)
    }

    /// Whether a window of `size` shows the dashboard, given whether it does now.
    /// iPad goes by width alone; iPhone needs room both ways.
    static func usesDashboard(size: CGSize, current: Bool) -> Bool {
        if isPad { return usesDashboard(width: size.width, current: current) }
        let needed = current ? phoneMinimum : phoneMinimum + hysteresis
        return size.width >= needed && size.height >= needed
    }
}

// MARK: - Distance

enum Nearness {
    /// Close enough to call a line's station yours: about a 25-minute walk. Past
    /// it, maps show the whole line with no station marked and no trains picked.
    static let stationMeters: Double = 2000
    /// Farther than this from every station is out of town, as on iPhone (3 miles).
    static let outOfTownMeters: Double = 4828

    /// How far `location` is from the closest station on any line.
    static func nearestStationMeters(to location: CLLocation, in manager: StationDataManager) -> Double? {
        var best: Double?
        for stations in manager.stationsByLine.values {
            for station in stations {
                guard let lat = station.latitude, let lon = station.longitude else { continue }
                let meters = CLLocation(latitude: lat, longitude: lon).distance(from: location)
                if meters < (best ?? .infinity) { best = meters }
            }
        }
        return best
    }
}

// MARK: - Arrangement

/// Which of the canvas layouts fits the window.
enum DashboardLayout: Equatable {
    /// Wider than tall: favorites across the top, Nearby and Lines side by side (D1).
    case landscape
    /// Taller than wide: favorites, Nearby and Lines stacked (D2).
    case portrait
    /// Portrait under 900 pt wide, like an 11-inch iPad: smaller lines and times (D7).
    case compactPortrait
    /// iPhone Duo's inner screen held upright (669 × 951): favorites, Nearby and
    /// the line map stacked, like an 11-inch iPad in portrait.
    case phonePortrait
    /// iPhone Duo's inner screen turned sideways (951 × 669): favorites across the
    /// top, then Nearby left of the fold and the line map right of it.
    case phoneLandscape

    init(size: CGSize) {
        if !DashboardWidth.isPad {
            self = size.width > size.height ? .phoneLandscape : .phonePortrait
        } else if size.width > size.height {
            self = .landscape
        } else if size.width < 900 {
            self = .compactPortrait
        } else {
            self = .portrait
        }
    }

    var isCompact: Bool { self != .landscape && self != .portrait }
    var isPhone: Bool { self == .phonePortrait || self == .phoneLandscape }
    /// Favorite tiles in view at once beside the add tile; more scroll
    var tilesInView: CGFloat { self == .phonePortrait ? 2 : 3 }
    /// Whether the line map takes the column's leftover height
    var mapFills: Bool { self == .landscape || isPhone }
    var horizontalPadding: CGFloat {
        switch self {
        case .landscape: return 40
        case .portrait: return 36
        case .compactPortrait: return 28
        case .phonePortrait, .phoneLandscape: return 20
        }
    }
    var topPadding: CGFloat { 20 }
    var sectionSpacing: CGFloat { isPhone ? 18 : (isCompact ? 24 : 28) }
    /// The countdown on a favorite tile
    var heroTime: CGFloat { isPhone ? 40 : (isCompact ? 44 : 52) }
    var addTileWidth: CGFloat {
        switch self {
        case .landscape: return 132
        case .portrait: return 104
        case .compactPortrait: return 84
        case .phonePortrait, .phoneLandscape: return 64
        }
    }
}

// MARK: - Shared look

/// The dashboard's fixed type scale (12, 13, 15, 17, 22, 30, 44, with 52 and 64
/// for countdowns) and colors, from the canvas.
enum DashboardStyle {
    static let card = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let mapCard = Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
    static let secondary = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
    static let rule = Color.white.opacity(0.1)
    /// Gray fill behind round buttons
    static let fill = Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(0.32)
    static let alertYellow = Color(red: 250 / 255, green: 204 / 255, blue: 48 / 255)

    static func bold(_ size: CGFloat) -> Font { .custom("HelveticaNeue-Bold", size: size) }
    static func medium(_ size: CGFloat) -> Font { .custom("HelveticaNeue-Medium", size: size) }
    static func regular(_ size: CGFloat) -> Font { .custom("HelveticaNeue", size: size) }
}

/// "NEARBY", or "FAVORITES" while they're being reordered, with an optional note on the right such as
/// "Updated 5s ago".
struct DashboardSectionHeader: View {
    let title: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(DashboardStyle.medium(13))
                .tracking(0.6)
                .foregroundStyle(DashboardStyle.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let note {
                Text(note)
                    .font(DashboardStyle.regular(13))
                    .foregroundStyle(DashboardStyle.secondary)
                    .monospacedDigit()
            }
        }
    }
}

/// A line's colored circle, with the service-change sign on its corner when the
/// line has an active alert.
struct DashboardLineBullet: View {
    let line: SubwayLine
    let size: CGFloat
    var showsAlert: Bool = false

    var body: some View {
        Text(line.label)
            .font(DashboardStyle.bold(size * 0.67))
            .foregroundStyle(line.fg_color)
            .frame(width: size, height: size)
            .background(Circle().fill(line.bg_color))
            .overlay(alignment: .topTrailing) {
                if showsAlert {
                    ServiceAlertBadge()
                        .offset(x: 4, y: -4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(showsAlert ? "\(line.label) train, service change" : "\(line.label) train")
    }
}

/// The diamond before an express train's time.
struct ExpressDiamond: View {
    let color: Color
    var size: CGFloat = 10

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(45))
            .accessibilityLabel("Express")
    }
}

/// The dashed tile after the last favorite.
struct AddFavoriteTile: View {
    var title: String = "Add"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .regular))
                Text(title)
                    .font(DashboardStyle.medium(15))
            }
            .foregroundStyle(DashboardStyle.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 120)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a favorite")
    }
}

/// Fades the bottom of a column that scrolls on its own, so it's clear there's
/// more below.
struct ColumnBottomFade: View {
    var height: CGFloat = 70

    var body: some View {
        LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .allowsHitTesting(false)
    }
}

/// A ring that swells and fades from a station marker, again and again, to mark
/// where you are. Holds still with Reduce Motion on.
struct PulseRing: View {
    let color: Color
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        Circle()
            .fill(color.opacity(0.45))
            .frame(width: size, height: size)
            .scaleEffect(pulsing ? 2.6 : 1)
            .opacity(pulsing ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                    pulsing = true
                }
            }
    }
}

/// Every line in four columns of fixed cells, with the same gap across and down,
/// so each circle has equal room on all four sides wherever the grid appears:
/// the Lines card's picker, the welcome, and adding a favorite.
/// The beat the dashboard's sections refresh on, together, so a train that shows
/// in two of them reads the same in both.
enum DashboardRefresh {
    static let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
}

struct LineGrid<Cell: View>: View {
    var size: CGFloat = 48
    var spacing: CGFloat = 14
    @ViewBuilder let cell: (SubwayLine) -> Cell

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: spacing), count: 4), spacing: spacing) {
            ForEach(Array(LineGridSlots.all.enumerated()), id: \.offset) { _, id in
                if let id {
                    cell(SubwayLineFactory.line(for: id))
                } else {
                    Color.clear.frame(width: size, height: size)
                }
            }
        }
        .fixedSize()
    }
}

/// A line's bullet with a chevron, which opens the grid of lines to pick another.
/// On the dashboard's map card and at the top of the full-screen line map.
struct LinePickerButton: View {
    let line: SubwayLine
    /// iPhone Duo's inside has under 300 pt below the card's header, so the six
    /// rows are smaller there
    let isPhone: Bool
    let pick: (SubwayLine) -> Void

    @State private var showingLines = false

    private var bullet: CGFloat { isPhone ? 38 : 56 }

    var body: some View {
        Button {
            showingLines = true
        } label: {
            HStack(spacing: 6) {
                DashboardLineBullet(line: line, size: 44)
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DashboardStyle.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(line.label) line")
        .accessibilityHint("Choose another line")
        .popover(isPresented: $showingLines, arrowEdge: .top) {
            LineGrid(size: bullet, spacing: isPhone ? 8 : 16) { option in
                Button {
                    pick(option)
                    showingLines = false
                } label: {
                    DashboardLineBullet(line: option, size: bullet)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option.id == line.id ? .isSelected : [])
            }
            // The same room on every side of the grid
            .padding(isPhone ? 12 : 24)
            .presentationCompactAdaptation(.popover)
            .popoverCard()
        }
    }
}

extension View {
    /// How the app's popovers look: dark, on the card color. The system draws a
    /// popover's tail in its own see-through material whatever the content sets,
    /// so the card fades out toward the edge the tail is on, and the two meet
    /// without a line.
    func popoverCard(tailEdge: VerticalEdge = .top) -> some View {
        self
            .presentationBackground {
                let fade = LinearGradient(
                    colors: [DashboardStyle.card.opacity(0), DashboardStyle.card],
                    startPoint: tailEdge == .top ? .top : .bottom,
                    endPoint: tailEdge == .top ? .bottom : .top
                )
                .frame(height: 36)
                VStack(spacing: 0) {
                    if tailEdge == .top { fade }
                    DashboardStyle.card
                    if tailEdge == .bottom { fade }
                }
            }
            .preferredColorScheme(.dark)
    }
}

enum LineGridSlots {
    /// The canvas's order. In four columns the blanks keep each color group on its own row.
    static let all: [String?] = ["1", "2", "3", nil, "4", "5", "6", "7", "A", "C", "E", "G",
                                 "B", "D", "F", "M", "N", "Q", "R", "W", "J", "Z", "L", nil]
}
