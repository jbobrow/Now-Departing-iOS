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
        case .station(let station):
            StationDetailView(station: station)
        }
    }
}
