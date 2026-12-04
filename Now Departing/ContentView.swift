//
//  ContentView.swift
//  Now Departing
//
//  Created by Jonathan Bobrow on 6/8/25.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var locationManager: LocationManager
    @StateObject private var deepLinkManager = DeepLinkManager()
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var favoritesManager: FavoritesManager
    @State private var isReady = false
    @State private var selectedTab = 0
    @State private var nearbyPath = NavigationPath()
    /// Here rather than in the page, so a widget link can open a train before the page exists
    @State private var favoritesPath = NavigationPath()
    /// iPad's dashboard, shown instead of the tabs in wide windows, and the screens
    /// opened from it
    @State private var usesDashboard = false
    /// Goes up when the tabs take over a screen from the dashboard, so they open on its page
    @State private var tabsStart = 0
    @State private var dashboardPath = NavigationPath()
    /// What the dashboard was handed when it took over from the tabs, and the tab it
    /// came from, so it goes back there if it's still what's open
    @State private var handedToDashboard: (path: NavigationPath, tab: Int)?
    @AppStorage(Onboarding.completedKey) private var hasCompletedOnboarding = false
    @State private var showOnboarding = false
    /// The last version whose What's New was shown, or skipped because
    /// onboarding came first.
    @AppStorage("lastWhatsNewVersion") private var lastWhatsNewVersion = ""
    @State private var whatsNew: WhatsNew?

    private static let tabs = [
        PagedTab(id: 0, title: "Nearby", systemImage: "location.circle.fill"),
        PagedTab(id: 1, title: "Lines", systemImage: "tram.fill"),
        PagedTab(id: 2, title: "Favorites", systemImage: "heart.fill")
    ]

    var body: some View {
        Group {
            if isReady {
                // The dashboard on iPad, and on iPhone Duo's inner screen; the tabs
                // everywhere else
                GeometryReader { proxy in
                    let showsDashboard = DashboardWidth.usesDashboard(size: proxy.size, current: usesDashboard)
                    Group {
                        if showsDashboard {
                            DashboardView(path: $dashboardPath)
                        } else {
                            tabsView
                        }
                    }
                    .onChange(of: showsDashboard, initial: true) { _, wide in
                        guard wide != usesDashboard else { return }
                        moveOpenScreens(toDashboard: wide)
                        usesDashboard = wide
                    }
                }
                // The keyboard coming up isn't a change of screen
                .ignoresSafeArea(.keyboard)
            } else {
                ProgressView("Initializing...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            // Smart loading - if user previously enabled location, start immediately
                            if locationManager.hasUserEnabledLocation && locationManager.isLocationEnabled {
                                print("DEBUG: User previously enabled location, starting immediately for instant results")
                                locationManager.startLocationUpdates()
                            } else {
                                print("DEBUG: App ready - location will be requested when needed")
                            }
                            isReady = true
                            if hasCompletedOnboarding {
                                showWhatsNewIfNeeded()
                            } else {
                                // The dashboard welcomes people itself (FirstLaunchView); the
                                // tabs get the walkthrough. Decided a moment later, once the
                                // window's layout is known.
                                DispatchQueue.main.async {
                                    if !usesDashboard && !hasCompletedOnboarding {
                                        showOnboarding = true
                                    }
                                }
                            }
                        }
                    }
            }
        }
        // Outside the isReady check: a widget tap that launches the app can deliver
        // its URL while the spinner is still up
        .onOpenURL { url in
            deepLinkManager.handleURL(url)
            guard let link = deepLinkManager.activeLink else { return }
            deepLinkManager.clearLink()
            // A widget's train opens on Favorites, so Back returns to the list
            let route = NavigationRoute.times(
                SubwayLineFactory.line(for: link.lineId),
                stationDataManager.findStation(lineId: link.lineId, name: link.stationName, gtfsStopId: link.stationGtfsStopId)
                    ?? Station(display: link.stationDisplay, name: link.stationName, gtfsStopId: link.stationGtfsStopId),
                link.direction
            )
            if usesDashboard {
                dashboardPath = NavigationPath([route])
            } else {
                favoritesPath = NavigationPath([route])
                selectedTab = 2
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                hasCompletedOnboarding = true
                // A new install learns it all from onboarding
                lastWhatsNewVersion = WhatsNew.current?.version ?? ""
                showOnboarding = false
            }
        }
        .fullScreenCover(item: $whatsNew) { whatsNew in
            WhatsNewView(whatsNew: whatsNew) { self.whatsNew = nil }
        }
    }

    /// iPhone, and iPad windows too narrow for the dashboard
    private var tabsView: some View {
        PagedTabView(selection: $selectedTab, tabs: Self.tabs) { tab in
            switch tab.id {
            case 0:
                PagedTabNavigationStack(path: $nearbyPath) {
                    NearbyView(
                        onLocationRequested: {
                            locationManager.enableForNearby()
                        }
                    )
                }

            case 1:
                LinesBrowseView()

            default:
                PagedTabNavigationStack(path: $favoritesPath) {
                    FavoritesView()
                }
            }
        }
        .tint(.blue)
        .id(tabsStart)
    }

    /// Keeps the screen someone has open when the window crosses the width where
    /// the dashboard and the tabs trade places.
    private func moveOpenScreens(toDashboard: Bool) {
        if toDashboard {
            // Lines keeps its own stack of station lists, which the dashboard doesn't show
            let open = selectedTab == 0 ? nearbyPath : favoritesPath
            if !open.isEmpty { dashboardPath = open }
            handedToDashboard = open.isEmpty ? nil : (open, selectedTab == 0 ? 0 : 2)
            nearbyPath = NavigationPath()
            favoritesPath = NavigationPath()
        } else if !dashboardPath.isEmpty {
            // Back on the tab it was opened from, when nothing else was opened since.
            // iPhone Duo going Home folded makes this round trip on its own, in the
            // background. Anything opened on the dashboard goes to Favorites.
            if let handed = handedToDashboard, handed.path == dashboardPath, handed.tab == 0 {
                nearbyPath = dashboardPath
                selectedTab = 0
            } else {
                favoritesPath = dashboardPath
                selectedTab = 2
            }
            handedToDashboard = nil
            dashboardPath = NavigationPath()
            // The tabs were built a moment ago, on their first page; start them on this one
            tabsStart += 1
        }
    }

    /// Shows what's new, once, to someone who updated to a version that has
    /// something to show. Marked as seen as soon as it's up, so it never
    /// comes back, however it's closed.
    private func showWhatsNewIfNeeded() {
        guard let current = WhatsNew.current, current.version != lastWhatsNewVersion else { return }
        lastWhatsNewVersion = current.version
        whatsNew = current
    }
}

// MARK: - Page Navigation

/// Navigation for Nearby and Favorites. Rows push NavigationRoute values onto `path`, so
/// tapping the page's tab again, or leaving the page, can pop it back to the root.
struct PagedTabNavigationStack<Root: View>: View {
    @Binding var path: NavigationPath
    let root: Root

    init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) {
        _path = path
        self.root = root()
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .pagedTabRoot()
                .navigationDestination(for: NavigationRoute.self) { route in
                    // Outside Lines, rows only push departures
                    if case let .times(line, station, direction) = route {
                        TimesView(line: line, station: station, direction: direction)
                    }
                }
                // iPad screens, when a window narrows with one open
                .navigationDestination(for: DashboardRoute.self) { route in
                    DashboardDestination(route: route)
                }
        }
        .pagedTabPopsToRoot { path = NavigationPath() }
    }
}

// MARK: - Placeholder Views

struct LinesView: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            
            // Icon
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.1))
                    .frame(width: 120, height: 120)
                
                Image(systemName: "tram.fill")
                    .font(.system(size: 80))
                    .foregroundColor(.blue)
                    .symbolRenderingMode(.hierarchical)
            }
            
            VStack(spacing: 16) {
                Text("Browse by Line")
                    .font(.custom("HelveticaNeue-Bold", size: 32))
                    .multilineTextAlignment(.center)
                
                Text("Select a subway line to see all stations and real-time departures")
                    .font(.custom("HelveticaNeue", size: 18))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 8)
            }
            
            Spacer()
            
            Text("Coming Soon")
                .font(.custom("HelveticaNeue", size: 16))
                .foregroundColor(.secondary)
                .padding(.horizontal, 24)
            
            Spacer()
                .frame(height: 40)
        }
        .padding()
    }
}
