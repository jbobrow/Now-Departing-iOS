//
//  DashboardView.swift
//  Now Departing
//
//  iPad's one screen: favorites, the stations nearby, and the lines with a route
//  map, all at once. ContentView shows it instead of the tabs in windows at least
//  700 pt wide.
//

import SwiftUI
import Combine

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
                        let insets = proxy.safeAreaInsets
                        // Where the screen folds, on iPhone Duo: its middle, measured in
                        // this space (the status bar's strip or top doesn't move it).
                        // Sideways, the columns part there.
                        let fold = CGPoint(
                            x: (proxy.size.width + insets.leading + insets.trailing) / 2 - insets.leading,
                            y: (proxy.size.height + insets.top + insets.bottom) / 2 - insets.top
                        )
                        arrangement(layout, width: proxy.size.width, fold: fold)
                            .padding(.horizontal, layout.horizontalPadding)
                            .padding(.top, layout.topPadding)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    }
                    // Columns run to the bottom of the screen, so their fades sit at its edge;
                    // each column pads its own content clear of the home indicator
                    // On iPhone Duo, with the status bar hidden, every edge: the screen is all theirs
                    .ignoresSafeArea(.container, edges: DashboardWidth.isPad ? .bottom : .all)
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
                        .phoneFullScreen()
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
        // Unfolded, iPhone Duo uses the whole screen; iPad keeps its status bar
        .statusBarHidden(!DashboardWidth.isPad)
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
    private func arrangement(_ layout: DashboardLayout, width: CGFloat, fold: CGPoint) -> some View {
        switch layout {
        case .phoneLandscape:
            // iPhone Duo sideways: favorites across the top, then Nearby and Lines parted
            // at the fold, so neither runs across it
            let gap: CGFloat = 32
            VStack(alignment: .leading, spacing: layout.sectionSpacing) {
                DashboardFavoritesRow(layout: layout, currentTime: currentTime)
                HStack(alignment: .top, spacing: gap) {
                    DashboardNearbySection(columns: 1, currentTime: currentTime)
                        .frame(width: max(300, fold.x - layout.horizontalPadding - gap / 2))
                    DashboardLinesSection(layout: layout)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        case .phonePortrait:
            // iPhone Duo upright: favorites, Nearby as two station columns, then the map.
            // Nearby gets the room it needs over keeping the map below the fold.
            VStack(alignment: .leading, spacing: layout.sectionSpacing) {
                DashboardFavoritesRow(layout: layout, currentTime: currentTime)
                DashboardNearbySection(columns: 2, currentTime: currentTime)
                    .frame(height: 290)
                DashboardLinesSection(layout: layout)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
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
