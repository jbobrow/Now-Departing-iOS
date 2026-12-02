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
        }
    }
}
