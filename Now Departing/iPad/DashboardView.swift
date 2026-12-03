//
//  DashboardView.swift
//  Now Departing
//
//  iPad's one screen: favorites, the stations nearby, and the lines with a route
//  map, all at once. ContentView shows it instead of the tabs in windows at least
//  700 pt wide.
//

import SwiftUI

struct DashboardView: View {
    /// Screens opened from the dashboard. Owned by ContentView, so they move to a
    /// tab and back when the window crosses the width where the layout changes.
    @Binding var path: NavigationPath

    /// Ticks every second so every countdown on the dashboard stays live.
    @State private var currentTime = Date()
    /// Until someone takes a first step, iPad shows its welcome (D3) here
    @AppStorage(Onboarding.completedKey) private var hasCompletedOnboarding = false
    @AppStorage("lastWhatsNewVersion") private var lastWhatsNewVersion = ""
    @Namespace private var zoomNamespace
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if hasCompletedOnboarding {
                    GeometryReader { proxy in
                        let layout = DashboardLayout(size: proxy.size)
                        arrangement(layout, width: proxy.size.width)
                            .padding(.horizontal, layout.horizontalPadding)
                            .padding(.top, 20)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    }
                    // Columns run to the bottom of the screen, so their fades sit at its edge;
                    // each column pads its own content clear of the home indicator
                    .ignoresSafeArea(.container, edges: .bottom)
                    // The dashboard settles in as the welcome lifts away
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    FirstLaunchView(onStarted: finishFirstLaunch)
                        .transition(.opacity.combined(with: .scale(scale: 1.02)))
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Now Departing")   // the back button's label on the pages after
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: NavigationRoute.self) { route in
                switch route {
                case .times(let line, let station, let direction):
                    TrainDetailView(line: line, station: station, direction: direction)
                case .stations, .terminals:
                    // The dashboard doesn't open the iPhone's station lists
                    EmptyView()
                }
            }
            .navigationDestination(for: DashboardRoute.self) { route in
                DashboardDestination(route: route)
            }
        }
        .environment(\.dashboardZoomNamespace, zoomNamespace)
        .environment(\.dashboardHome, DashboardHome(depth: path.count) {
            path = NavigationPath()
        })
        .onReceive(timer) { currentTime = $0 }
    }

    /// The welcome has done its job; a new install learns the rest as it goes,
    /// so What's New is skipped too.
    private func finishFirstLaunch() {
        guard !hasCompletedOnboarding else { return }
        withAnimation(.easeInOut(duration: 0.5)) {
            hasCompletedOnboarding = true
        }
        lastWhatsNewVersion = WhatsNew.current?.version ?? ""
    }

    @ViewBuilder
    private func arrangement(_ layout: DashboardLayout, width: CGFloat) -> some View {
        switch layout {
        case .landscape:
            // D1: favorites across the top, then Nearby beside Lines
            let inner = width - 2 * layout.horizontalPadding
            VStack(alignment: .leading, spacing: layout.sectionSpacing) {
                DashboardFavoritesRow(layout: layout, currentTime: currentTime)
                HStack(alignment: .top, spacing: 40) {
                    DashboardNearbySection(columns: 1, currentTime: currentTime)
                        .frame(width: min(540, inner * 0.42))
                    DashboardLinesSection(layout: layout)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        case .portrait, .compactPortrait:
            // D2 and D7: favorites, Nearby as a column per station (two in view), then Lines
            VStack(alignment: .leading, spacing: layout.sectionSpacing) {
                DashboardFavoritesRow(layout: layout, currentTime: currentTime)
                DashboardNearbySection(columns: 2, currentTime: currentTime)
                    .frame(height: layout.isCompact ? 300 : 340)
                DashboardLinesSection(layout: layout)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}
