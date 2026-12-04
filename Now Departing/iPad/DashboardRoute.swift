//
//  DashboardRoute.swift
//  Now Departing
//
//  Screens only iPad opens. Kept apart from the shared NavigationRoute, which the
//  watch app also compiles.
//

import SwiftUI

enum DashboardRoute: Hashable {
    /// A line's map, full screen (D4)
    case lineMap(SubwayLine)
    /// A station with every line that stops there (E2)
    case station(Station)

    static func == (lhs: DashboardRoute, rhs: DashboardRoute) -> Bool {
        switch (lhs, rhs) {
        case (.lineMap(let a), .lineMap(let b)):
            return a.id == b.id
        case (.station(let a), .station(let b)):
            return LineMapCanvas.key(a) == LineMapCanvas.key(b)
        default:
            return false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .lineMap(let line):
            hasher.combine("lineMap")
            hasher.combine(line.id)
        case .station(let station):
            hasher.combine("station")
            hasher.combine(LineMapCanvas.key(station))
        }
    }
}

/// Shows a dashboard route. Registered on the dashboard's stack and on the tabs',
/// since an open screen moves to the tabs when a window gets narrow.
struct DashboardDestination: View {
    let route: DashboardRoute
    @Environment(\.dashboardZoomNamespace) private var zoomNamespace

    var body: some View {
        switch route {
        case .lineMap(let line):
            LineMapView(line: line)
                .zoomDestination(id: LineMapView.zoomID(line), in: zoomNamespace)
                .phoneFullScreen()
        case .station(let station):
            StationDetailView(station: station)
                .phoneFullScreen()
        }
    }
}

extension View {
    /// On iPhone Duo's inner screen the status bar is hidden, so a screen opened from
    /// the dashboard runs into its top and side too, as the dashboard does. iPad
    /// keeps its safe area, and so does a screen the fold moved to the tabs, where
    /// the outer screen's side strip holds the status bar.
    func phoneFullScreen() -> some View {
        modifier(PhoneFullScreen())
    }
}

private struct PhoneFullScreen: ViewModifier {
    /// Only the dashboard sets this, so it tells the dashboard's stack from the tabs'
    @Environment(\.dashboardHome) private var home

    func body(content: Content) -> some View {
        content.ignoresSafeArea(
            .container,
            edges: DashboardWidth.isPad || home == nil ? [] : [.top, .horizontal]
        )
    }
}

// MARK: - Back to the dashboard

/// How deep the dashboard's stack is, and a way straight back to it. Only the
/// dashboard sets these; in the tabs they stay empty.
struct DashboardHome {
    let depth: Int
    let popToDashboard: () -> Void
}

private struct DashboardHomeKey: EnvironmentKey {
    static let defaultValue: DashboardHome? = nil
}

extension EnvironmentValues {
    var dashboardHome: DashboardHome? {
        get { self[DashboardHomeKey.self] }
        set { self[DashboardHomeKey.self] = newValue }
    }
}

/// Back, and once a few screens deep, a way straight home: the stack of screens
/// opened from one another gets long fast.
struct BackButtons: View {
    /// Back as just its arrow, where there's no room for the word
    var arrowOnly = false
    let back: () -> Void

    @Environment(\.dashboardHome) private var home

    var body: some View {
        HStack(spacing: 8) {
            BackPill(arrowOnly: arrowOnly, action: back)
            if let home, home.depth > 1 {
                Button(action: home.popToDashboard) {
                    Label("Dashboard", systemImage: "square.grid.2x2")
                        .font(DashboardStyle.medium(15))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(Capsule().fill(DashboardStyle.fill))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Closes every screen open over the dashboard")
            }
        }
    }
}
