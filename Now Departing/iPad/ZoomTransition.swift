//
//  ZoomTransition.swift
//  Now Departing
//
//  The dashboard's map card growing into the full-screen map. The zoom
//  transition is new in iOS 18; earlier, screens push as usual.
//

import SwiftUI

private struct DashboardZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Shared by the dashboard and the screens it opens, so one can zoom into another
    var dashboardZoomNamespace: Namespace.ID? {
        get { self[DashboardZoomNamespaceKey.self] }
        set { self[DashboardZoomNamespaceKey.self] = newValue }
    }
}

extension View {
    /// Marks what a screen zooms out of.
    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Makes a pushed screen zoom out of its source.
    @ViewBuilder
    func zoomDestination(id: String, in namespace: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
