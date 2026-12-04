//
//  LinesBrowseView.swift
//  Now Departing
//
//  Browse subway lines, stations, and departures (iOS version)
//

import SwiftUI
import ActivityKit
import MapKit

// MARK: - Main Browse View

struct LinesBrowseView: View {
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var favoritesManager: FavoritesManager
    @StateObject private var navigationState = NavigationState()

    // Use shared subway line factory
    let lines = SubwayLineFactory.allLines

    var body: some View {
        NavigationStack(path: $navigationState.path) {
            LineSelectionView(lines: lines)
                .environmentObject(navigationState)
                .pagedTabRoot()
                .navigationDestination(for: NavigationRoute.self) { route in
                    switch route {
                    case .stations(let line):
                        StationSelectionView(line: line)
                            .environmentObject(navigationState)
                    case .terminals(let line, let station):
                        TerminalSelectionView(line: line, station: station)
                            .environmentObject(navigationState)
                    case .times(let line, let station, let direction):
                        TimesView(line: line, station: station, direction: direction)
                    }
                }
        }
        // Back to the line grid on tapping Lines again, or after leaving the page
        .pagedTabPopsToRoot { navigationState.path = NavigationPath() }
    }
}

// MARK: - Navigation State
// NavigationState and NavigationRoute are imported from Shared/NavigationModels.swift

// MARK: - Line Selection View

struct LineSelectionView: View {
    let lines: [SubwayLine]
    @EnvironmentObject var navigationState: NavigationState
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var locationManager: LocationManager
    @State private var selectedLineId: String? = nil
    @State private var showAbout = false
    @Environment(\.pagedTabHasRail) private var hasRail
    /// Picked on the About page: shown once that sheet has closed.
    @State private var afterAbout: AboutDestination?
    @State private var aboutDestination: AboutDestination?

    enum AboutDestination: Identifiable {
        case onboarding, whatsNew(WhatsNew)

        var id: String {
            switch self {
            case .onboarding: return "onboarding"
            case .whatsNew(let whatsNew): return whatsNew.id
            }
        }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible()),
                GridItem(.flexible()),
                GridItem(.flexible())
            ], spacing: 16) {
                ForEach(lines) { line in
                    Button(action: {
                        // Haptic feedback
                        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                        impactFeedback.impactOccurred()

                        selectedLineId = line.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            selectedLineId = nil
                            navigationState.path.append(NavigationRoute.stations(line))
                        }
                    }) {
                        Text(line.label)
                            .font(.custom("HelveticaNeue-Bold", size: 56))
                            .foregroundColor(line.fg_color)
                            .frame(width: 80, height: 80)
                            .background(Circle().fill(line.bg_color))
                            .scaleEffect(selectedLineId == line.id ? 1.05 : 1.0)
                            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: selectedLineId == line.id)
                    }
                    .buttonStyle(PlainButtonStyle())
                    // "X" holds the empty slot after 1 2 3 that shapes the grid
                    .disabled(line.id == "X")
                    .accessibilityHidden(line.id == "X")
                    .peekMenu(isEnabled: line.id != "X") {
                        peekActions(for: line)
                    } preview: {
                        LinePeekView(line: line)
                            .environmentObject(stationDataManager)
                            .environmentObject(locationManager)
                    } onPreviewTap: { target in
                        // Tapping a direction in the preview opens its times
                        if let route = target?.base as? NavigationRoute {
                            navigationState.path.append(route)
                        }
                    }
                }
            }
            .padding()

            SignatureButton { showAbout = true }
                .padding(.top, 24)
                .padding(.bottom, 32)
                // iPhone Duo folded: the whole screen. The system puts a toolbar's buttons
                // in the side strip, under the camera and status items, and keeps them clear
                // of those as they change
                .fullScreenCover(isPresented: aboutBinding(inStrip: true), onDismiss: openAfterAbout) {
                    NavigationStack {
                        aboutPage
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Group {
                                        if #available(iOS 26.0, *) {
                                            Button(role: .close) { showAbout = false }
                                        } else {
                                            Button("Close", systemImage: "xmark") { showAbout = false }
                                        }
                                    }
                                    .tint(.primary)
                                }
                            }
                    }
                    // One color edge to edge, strip included
                    .presentationBackground {
                        ZStack {
                            Color.black
                            Rectangle().fill(.regularMaterial)
                        }
                        .ignoresSafeArea()
                    }
                }
        }
        .clearsPagedTabBar()
        .navigationTitle("Lines")   // the back button's label on the pages after
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: aboutBinding(inStrip: false), onDismiss: openAfterAbout) {
            aboutPage
                .presentationDetents([.large])
                .presentationCornerRadius(22)
                .presentationBackground(.regularMaterial)
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $aboutDestination) { destination in
            switch destination {
            case .onboarding:
                OnboardingView { aboutDestination = nil }
            case .whatsNew(let whatsNew):
                WhatsNewView(whatsNew: whatsNew) { aboutDestination = nil }
            }
        }
    }

    /// About as a sheet, or on iPhone Duo folded as a full-screen page
    private func aboutBinding(inStrip: Bool) -> Binding<Bool> {
        Binding(
            get: { showAbout && hasRail == inStrip },
            set: { showAbout = $0 }
        )
    }

    private func openAfterAbout() {
        aboutDestination = afterAbout
        afterAbout = nil
    }

    private var aboutPage: some View {
        AboutView(app: .nowDeparting) {
            AboutRow(title: "How it works", systemImage: "questionmark.circle") {
                afterAbout = .onboarding
                showAbout = false
            }
            if let latest = WhatsNew.latest {
                AboutRow(title: "What's new in \(latest.version)", systemImage: "sparkles") {
                    afterAbout = .whatsNew(latest)
                    showAbout = false
                }
            }
        }
    }

    // Actions under the long-press preview: walking directions to the closest
    // station, or the full station list. Each direction is tapped in the preview.
    private func peekActions(for line: SubwayLine) -> [UIMenuElement] {
        var actions: [UIMenuElement] = []
        if let location = locationManager.location,
           let closest = ClosestStation.find(for: line, near: location, in: stationDataManager),
           let coordinate = closest.station.coordinate {
            actions.append(UIAction(title: "Directions", image: UIImage(systemName: "figure.walk")) { _ in
                let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                mapItem.name = closest.station.display
                mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            })
        }
        actions.append(UIAction(title: "All Stations", image: UIImage(systemName: "list.bullet")) { _ in
            navigationState.path.append(NavigationRoute.stations(line))
        })
        return actions
    }
}

// MARK: - Station Selection View

struct StationSelectionView: View {
    let line: SubwayLine
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var navigationState: NavigationState
    @EnvironmentObject var locationManager: LocationManager
    @ObservedObject private var walkTimes = WalkTimes.shared  // the closest station's cutoff depends on it

    private var closestWithinDistance: (station: Station, meters: Double)? {
        ClosestStation.findWithinStationListDistance(for: line, near: locationManager.location, in: stationDataManager)
    }

    private var closestWalkRequestID: String {
        WalkTimes.requestID(to: closestWithinDistance?.station.coordinate, from: locationManager.location)
    }

    var body: some View {
        Group {
            switch stationDataManager.loadingState {
            case .loading:
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
            case .error(let message):
                Text(message)
                    .foregroundColor(.red)
            case .loaded:
                if let stations = stationDataManager.stationsInService(for: line.id) {
                    List {
                        ClosestStationSection(line: line)

                        Section {
                            ForEach(stations) { station in
                                Button(action: {
                                    // Haptic feedback
                                    let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                                    impactFeedback.impactOccurred()

                                    navigationState.path.append(NavigationRoute.terminals(line, station))
                                }) {
                                    HStack {
                                        if station.hasAvailableTimes == false {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .foregroundColor(Color(red: 0.6, green: 0.6, blue: 0.6))
                                            Text(station.display)
                                                .font(.custom("HelveticaNeue-Bold", size: 18))
                                                .foregroundColor(Color(red: 0.6, green: 0.6, blue: 0.6))
                                        } else {
                                            Text(station.display)
                                                .font(.custom("HelveticaNeue-Bold", size: 18))
                                                .foregroundColor(.primary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundColor(.secondary)
                                            .font(.system(size: 14))
                                    }
                                }
                            }
                        } header: {
                            // Only needed to set the full list apart from the closest station
                            if ClosestStation.findForStationList(for: line, near: locationManager.location, in: stationDataManager) != nil {
                                StationListCaption(text: "All Stations")
                            }
                        }
                    }
                    .listStyle(.plain)
                    .clearsPagedTabBar()
                    // Ask for the walk here rather than in the Closest section's header,
                    // so a section hidden for a long walk can come back as you get closer
                    .task(id: closestWalkRequestID) {
                        if let coordinate = closestWithinDistance?.station.coordinate,
                           let origin = locationManager.location {
                            walkTimes.request(to: coordinate, from: origin)
                        }
                    }
                }
            case .idle:
                Color.clear.onAppear {
                    stationDataManager.loadStationsForLine(line.id)
                }
            }
        }
        .navigationTitle("Select Station")
        .navigationBarTitleDisplayMode(.large)
        .pagedTabBackButton()
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Text(line.label)
                        .font(.custom("HelveticaNeue-Bold", size: 28))
                        .foregroundColor(line.fg_color)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(line.bg_color))
                }
            }
        }
        .onAppear {
            stationDataManager.loadStationsForLine(line.id)
        }
    }
}

// MARK: - Terminal Selection View

struct TerminalSelectionView: View {
    let line: SubwayLine
    let station: Station
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var navigationState: NavigationState

    var terminals: [(direction: String, description: String)] {
        [
            (direction: "N", description: DirectionHelper.getToDestination(for: line.id, direction: "N")),
            (direction: "S", description: DirectionHelper.getToDestination(for: line.id, direction: "S"))
        ]
    }

    var body: some View {
        List(terminals, id: \.direction) { terminal in
            Button(action: {
                // Haptic feedback
                let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                impactFeedback.impactOccurred()

                navigationState.path.append(NavigationRoute.times(line, station, terminal.direction))
            }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocationBasedDirectionHelper.getContextualDestination(
                        for: line.id,
                        direction: terminal.direction,
                        currentLocation: nil,
                    ))
                        .font(.custom("HelveticaNeue-Bold", size: 20))
                        .foregroundColor(.primary)

                    Text(DirectionHelper.getToTerminalStation(
                        for: line.id,
                        direction: terminal.direction,
                        stationDataManager: stationDataManager
                    ))
                    .font(.custom("HelveticaNeue", size: 16))
                    .foregroundColor(.secondary)
                }
                .padding(.vertical, 8)
            }
        }
        .listStyle(.plain)
        .clearsPagedTabBar()
        .navigationTitle("Select Direction")
        .navigationBarTitleDisplayMode(.large)
        .pagedTabBackButton()
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Text(line.label)
                        .font(.custom("HelveticaNeue-Bold", size: 28))
                        .foregroundColor(line.fg_color)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(line.bg_color))
                }
            }
        }
    }
}

// MARK: - Times View Model (iOS)

class TimesViewModeliOS: ObservableObject {
    @Published var nextTrains: [(minutes: Int, seconds: Int, isExpress: Bool)] = []
    /// Upcoming trains, for the Live Activity.
    @Published var departures: [MTAArrival] = []
    @Published var loading: Bool = false
    @Published var errorMessage: String = ""
    /// When the times on screen were fetched; it may be older than the last attempt.
    @Published var lastUpdated: Date?
    /// True when the last refresh failed and the times on screen are from an earlier one.
    @Published var isOffline: Bool = false

    private var apiTimer: Timer?
    private var displayTimer: Timer?
    private var arrivalTimes: [MTAArrival] = [] {
        didSet { departures = arrivalTimes }
    }
    private var fetchGeneration: Int = 0

    func startFetchingTimes(for line: SubwayLine, station: Station, direction: String) {
        stopFetchingTimes()
        loading = true

        // Show the last times seen here until the fetch lands, or for as long as
        // there's no service to fetch with.
        if arrivalTimes.isEmpty,
           let snapshot = ArrivalSnapshotStore.load(routeId: line.id, stopId: station.gtfsStopId, direction: direction) {
            arrivalTimes = snapshot.arrivals
            lastUpdated = snapshot.fetchedAt
            updateDisplayTimes()
        }

        fetchArrivalTimes(for: line, station: station, direction: direction)

        // Refresh every 30 seconds
        apiTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.fetchArrivalTimes(for: line, station: station, direction: direction)
        }

        // Update display every second
        displayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateDisplayTimes()
        }
    }

    func stopFetchingTimes() {
        apiTimer?.invalidate()
        apiTimer = nil
        displayTimer?.invalidate()
        displayTimer = nil
    }

    func clearTimes() {
        fetchGeneration += 1  // invalidate any in-flight fetch
        arrivalTimes = []
        nextTrains = []
        departures = []
        errorMessage = ""
        lastUpdated = nil
        isOffline = false
        loading = true
    }

    private func updateDisplayTimes() {
        let now = Date()
        nextTrains = arrivalTimes.compactMap { arrival in
            let interval = arrival.time.timeIntervalSince(now)
            if interval < 0 { return nil }

            let totalSeconds = Int(interval)
            let minutes = totalSeconds / 60
            let seconds = totalSeconds % 60

            return (minutes: minutes, seconds: seconds, isExpress: arrival.isExpress)
        }.sorted { $0.minutes * 60 + $0.seconds < $1.minutes * 60 + $1.seconds }

        // Clean up past arrival times
        arrivalTimes = arrivalTimes.filter { $0.time > now }
    }

    private func fetchArrivalTimes(for line: SubwayLine, station: Station, direction: String) {
        let generation = fetchGeneration
        MTAFeedService.shared.fetchTrainArrivals(
            routeId: line.id,
            station: station,
            direction: direction
        ) { [weak self] result in
            guard let self = self, self.fetchGeneration == generation else { return }
            switch result {
            case .success(let arrivals):
                self.arrivalTimes = arrivals
                self.lastUpdated = Date()
                self.isOffline = false
                self.errorMessage = arrivals.isEmpty ? "No trains scheduled" : ""
                self.updateDisplayTimes()
            case .failure(let error):
                // Keep the times we have; they still count down correctly.
                self.isOffline = true
                self.updateDisplayTimes()
                self.errorMessage = self.arrivalTimes.isEmpty ? error.localizedDescription : ""
            }
            self.loading = false
        }
    }
}

// MARK: - Times View

struct TimesView: View {
    let line: SubwayLine
    let station: Station
    let initialDirection: String

    @EnvironmentObject var favoritesManager: FavoritesManager
    @EnvironmentObject var stationDataManager: StationDataManager
    @EnvironmentObject var serviceAlertsManager: ServiceAlertsManager
    @StateObject private var viewModel = TimesViewModeliOS()
    @State private var direction: String
    @State private var showingServiceAlerts = false
    @State private var arrowsVisible: Bool = false
    /// Whether this visit has counted toward asking for a review
    @State private var countedForReview = false

    @Environment(\.dismiss) private var dismiss
    /// Whether the tabs are in a side strip, which then also takes the service change button
    @Environment(\.pagedTabHasRail) private var hasRail

    init(line: SubwayLine, station: Station, direction: String) {
        self.line = line
        self.station = station
        self.initialDirection = direction
        self._direction = State(initialValue: direction)
    }

    private var oppositeDirection: String {
        direction == "N" ? "S" : "N"
    }

    // True once the user has toggled away from the original direction
    private var isReversed: Bool {
        direction != initialDirection
    }

    /// How fresh the times are, ticking along with them
    @ViewBuilder
    private var updatedNote: some View {
        if let note = TimeFormatter.updatedNote(lastUpdated: viewModel.lastUpdated, isOffline: viewModel.isOffline) {
            Text(note)
                .font(.custom("HelveticaNeue-Medium", size: 14))
                .foregroundColor(.secondary)
        }
    }

    private var isFavorited: Bool {
        favoritesManager.isFavorite(
            lineId: line.id,
            stationName: station.name,
            direction: direction
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    // Header: line badge + station name + inline direction button
                    HStack(alignment: .top, spacing: 12) {
                        Text(line.label)
                            .font(.custom("HelveticaNeue-Bold", size: 50))
                            .foregroundColor(line.fg_color)
                            .frame(width: 72, height: 72)
                            .background(Circle().fill(line.bg_color))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(station.display)
                                .font(.custom("HelveticaNeue-Bold", size: 28))
                                .foregroundColor(.white)

                            // Terminal station + direction arrows — entire row is tappable
                            Button(action: toggleDirection) {
                                HStack(spacing: 6) {
                                    Text(DirectionHelper.getToTerminalStation(for: line.id, direction: direction, stationDataManager: stationDataManager))
                                        .font(.custom("HelveticaNeue", size: 16))
                                        .foregroundColor(.secondary)
                                        .id("terminal-\(direction)")
                                        .transition(.asymmetric(
                                            insertion: .opacity.combined(with: .offset(x: 0, y: 8)),
                                            removal: .opacity.combined(with: .offset(x: 0, y: -8))
                                        ))
                                    // ← → arrows: the active direction's arrow is white, the other dimmed
                                    HStack(spacing: 1) {
                                        Image(systemName: "arrow.left")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(isReversed ? .white : Color(white: 1, opacity: 0.25))
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(isReversed ? Color(white: 1, opacity: 0.25) : .white)
                                    }
                                    .opacity(arrowsVisible ? 1 : 0)
                                    .scaleEffect(arrowsVisible ? 1 : 0.5, anchor: .leading)
                                    .onAppear {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.65).delay(0.2)) {
                                            arrowsVisible = true
                                        }
                                    }
                                }
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 48)

                    // Train times — re-keyed on direction so the whole block transitions on toggle
                    VStack(spacing: 12) {
                        if viewModel.loading && viewModel.nextTrains.isEmpty {
                            ProgressView()
                                .scaleEffect(1.5)
                                .padding(.vertical, 48)
                        } else if !viewModel.errorMessage.isEmpty {
                            VStack(spacing: 12) {
                                Text("--")
                                    .font(.custom("HelveticaNeue-Bold", size: 80))
                                    .foregroundColor(.white)
                                Text("No trains")
                                    .font(.custom("HelveticaNeue-Bold", size: 20))
                                    .foregroundColor(.secondary)
                                updatedNote
                            }
                            .padding(.vertical, 48)
                        } else if !viewModel.nextTrains.isEmpty {
                            VStack(spacing: 12) {
                                ExpressMark.label(
                                    getTimeText(for: viewModel.nextTrains[0]),
                                    isExpress: viewModel.nextTrains[0].isExpress,
                                    color: line.bg_color,
                                    fontSize: 80
                                )
                                .font(.custom("HelveticaNeue-Bold", size: 80))
                                .foregroundColor(.white)

                                if viewModel.nextTrains.count > 1 {
                                    ExpressMark.list(
                                        viewModel.nextTrains.dropFirst().prefix(5).map { train in
                                            (text: getAdditionalTimeText(for: train), isExpress: train.isExpress)
                                        },
                                        color: line.bg_color,
                                        fontSize: 20
                                    )
                                    .font(.custom("HelveticaNeue", size: 20))
                                    .foregroundColor(.secondary)
                                }

                                // Explain the diamond whenever one is on screen
                                if viewModel.nextTrains.prefix(6).contains(where: \.isExpress) {
                                    ExpressMark.label("Express", isExpress: true, color: line.bg_color, fontSize: 14)
                                        .font(.custom("HelveticaNeue-Medium", size: 14))
                                        .foregroundColor(.secondary)
                                }

                                updatedNote
                            }
                        }
                    }
                    .id("times-\(direction)")
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: 0, y: 20)),
                        removal: .opacity.combined(with: .offset(x: 0, y: -20))
                    ))
                    .padding(.horizontal, 24)

                    Spacer(minLength: 40)

                    // Action buttons
                    VStack(spacing: 12) {
                        Button(action: { openDirectionsToStation() }) {
                            HStack(spacing: 8) {
                                Image(systemName: "map.fill")
                                Text("Get Directions")
                            }
                            .font(.custom("HelveticaNeue-Bold", size: 18))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(.ultraThinMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.white.opacity(0.2), lineWidth: 1)
                            )
                            .cornerRadius(14)
                        }

                        Button(action: {
                            if isFavorited { removeFavorite() } else { addToFavorites() }
                        }) {
                            HStack(spacing: 8) {
                                Image(systemName: isFavorited ? "heart.fill" : "heart")
                                Text(isFavorited ? "Remove from Favorites" : "Add to Favorites")
                            }
                            .font(.custom("HelveticaNeue-Bold", size: 18))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(.ultraThinMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(isFavorited ? Color.red.opacity(0.5) : Color.white.opacity(0.2), lineWidth: 1)
                            )
                            .cornerRadius(14)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 40)
                }
            }
            .clearsPagedTabBar()
        }
        .navigationBarTitleDisplayMode(.inline)
        .pagedTabBackButton()
        .toolbarBackground(Color.black, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        // In the side strip under Back where the tabs are there (iPhone Duo folded)
        .pagedTabStripButton(
            "Service Change", systemImage: "exclamationmark.triangle.fill",
            tint: serviceAlertsManager.hasActiveAlerts(for: line.id) ? .yellow : .secondary,
            isShown: serviceAlertsManager.hasAlerts(for: line.id)
        ) { showingServiceAlerts = true }
        .toolbar {
            if serviceAlertsManager.hasAlerts(for: line.id), !hasRail {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showingServiceAlerts = true }) {
                        if serviceAlertsManager.hasActiveAlerts(for: line.id) {
                            // Active disruption: icon + label
                            HStack(spacing: 5) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Service Change")
                                    .font(.custom("HelveticaNeue-Bold", size: 13))
                            }
                        } else {
                            // Upcoming only: bare icon
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                    .tint(.yellow)
                }
            }
        }
        .onAppear {
            // Opening a train means they're checking a departure: don't ask now
            ReviewPrompter.shared.cancelPendingRequest()
            viewModel.startFetchingTimes(for: line, station: station, direction: direction)
            serviceAlertsManager.fetchAlerts()
            if #available(iOS 16.2, *), LiveActivityManager.isSupported() {
                startLiveActivity() // ends any other first: one activity at a time
            }
        }
        .onChange(of: direction) { newDirection in
            viewModel.stopFetchingTimes()
            viewModel.startFetchingTimes(for: line, station: station, direction: newDirection)
            if #available(iOS 16.2, *), LiveActivityManager.isSupported() {
                startLiveActivity()
            }
        }
        .sheet(isPresented: $showingServiceAlerts) {
            ServiceAlertsSheet(alerts: serviceAlertsManager.alerts(for: line.id), line: line)
        }
        .onDisappear {
            ReviewPrompter.shared.cancelPendingRequest()
            viewModel.stopFetchingTimes()
            // Only when someone closed the screen. It also "goes away" while the app
            // is in the background and the system lays it out again (iPhone Duo does
            // this going Home folded), which is just when the activity is wanted.
            if #available(iOS 16.2, *), UIApplication.shared.applicationState == .active {
                LiveActivityManager.shared.endActivity()
            }
        }
        .onReceive(viewModel.$departures) { departures in
            if !departures.isEmpty {
                // Live times for the train they wanted: what the app is for
                if !countedForReview && !viewModel.isOffline {
                    countedForReview = true
                    ReviewPrompter.shared.recordSignificantEvent()
                }
                if #available(iOS 16.2, *), LiveActivityManager.isSupported() {
                    LiveActivityManager.shared.updateActivity(nextTrains: departures)
                }
            }
        }
    }

    private func toggleDirection() {
        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        impactFeedback.impactOccurred()
        withAnimation(.easeInOut(duration: 0.3)) {
            viewModel.clearTimes()
            direction = oppositeDirection
        }
    }

    private func openDirectionsToStation() {
        guard let lat = station.latitude, let lon = station.longitude else { return }
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        let placemark = MKPlacemark(coordinate: coordinate)
        let mapItem = MKMapItem(placemark: placemark)
        mapItem.name = station.display
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    @available(iOS 16.2, *)
    private func startLiveActivity() {
        let destinationStation = DirectionHelper.getToTerminalStation(
            for: line.id,
            direction: direction,
            stationDataManager: stationDataManager
        )

        LiveActivityManager.shared.startActivity(
            lineId: line.id,
            lineLabel: line.label,
            lineBgColor: line.bg_color,
            lineFgColor: line.fg_color,
            stationName: station.name,
            stationDisplay: station.display,
            direction: direction,
            destinationStation: destinationStation,
            nextTrains: viewModel.departures
        )
    }

    private func getTimeText(for train: (minutes: Int, seconds: Int, isExpress: Bool)) -> String {
        return TimeFormatter.formatArrivalTime(minutes: train.minutes, seconds: train.seconds, fullText: true)
    }

    private func getAdditionalTimeText(for train: (minutes: Int, seconds: Int, isExpress: Bool)) -> String {
        return TimeFormatter.formatAdditionalTime(minutes: train.minutes, seconds: train.seconds)
    }

    private func addToFavorites() {
        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        impactFeedback.impactOccurred()

        favoritesManager.addFavorite(
            lineId: line.id,
            stationName: station.name,
            stationDisplay: station.display,
            direction: direction,
            gtfsStopId: station.gtfsStopId
        )
        // Saving a trip is a calm, deliberate moment, so it's when we ask
        ReviewPrompter.shared.recordSignificantEvent(promptIfAppropriate: true)
    }

    private func removeFavorite() {
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.impactOccurred()

        if let favorite = favoritesManager.favorites.first(where: {
            $0.lineId == line.id &&
            $0.stationName == station.name &&
            $0.direction == direction
        }) {
            favoritesManager.removeFavorite(favorite: favorite)
        }
    }
}

// MARK: - Service Alerts Sheet

struct ServiceAlertsSheet: View {
    let alerts: [ServiceAlert]
    let line: SubwayLine
    @Environment(\.dismiss) private var dismiss
    @State private var upcomingExpanded = false
    @State private var visibleUpcomingCount = 0

    private var activeAlerts: [ServiceAlert]   { alerts.filter { $0.isCurrentlyActive } }
    private var upcomingAlerts: [ServiceAlert] { alerts.filter { !$0.isCurrentlyActive } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Active alerts
                    ForEach(activeAlerts) { alert in
                        alertCard(alert)
                    }

                    // Upcoming alerts — collapsible with staggered reveal
                    if !upcomingAlerts.isEmpty {
                        Button(action: toggleUpcoming) {
                            HStack(spacing: 6) {
                                Text(upcomingExpanded
                                     ? "Hide upcoming (\(upcomingAlerts.count))"
                                     : "Show upcoming (\(upcomingAlerts.count))")
                                    .font(.custom("HelveticaNeue-Bold", size: 14))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Image(systemName: upcomingExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 4)
                        }

                        if upcomingExpanded {
                            ForEach(Array(upcomingAlerts.enumerated()), id: \.element.id) { index, alert in
                                alertCard(alert)
                                    .opacity(index < visibleUpcomingCount ? 1 : 0)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Service Changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Text(line.label)
                            .font(.custom("HelveticaNeue-Bold", size: 24))
                            .foregroundColor(line.fg_color)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(line.bg_color))
                        Text("Service Changes")
                            .font(.custom("HelveticaNeue-Bold", size: 17))
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.custom("HelveticaNeue-Bold", size: 17))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func toggleUpcoming() {
        if upcomingExpanded {
            withAnimation(.easeIn(duration: 0.15)) {
                upcomingExpanded = false
                visibleUpcomingCount = 0
            }
        } else {
            upcomingExpanded = true
            for i in 0..<upcomingAlerts.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.07) {
                    withAnimation(.easeOut(duration: 0.22)) {
                        visibleUpcomingCount = i + 1
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func alertCard(_ alert: ServiceAlert) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top row: effect badge left, timing right
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.yellow)
                Text(alert.effect.displayText)
                    .font(.custom("HelveticaNeue-Bold", size: 13))
                    .foregroundColor(.yellow)
                Spacer()
                if let timing = alert.activePeriodSummary {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Text(timing)
                            .font(.custom("HelveticaNeue", size: 13))
                            .foregroundColor(.secondary)
                    }
                }
            }
            alertInlineText(alert.headerText, fontSize: 17)
                .font(.custom("HelveticaNeue-Bold", size: 17))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if !alert.descriptionText.isEmpty {
                alertInlineText(alert.descriptionText, fontSize: 15)
                    .font(.custom("HelveticaNeue", size: 15))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.yellow.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.yellow.opacity(0.3), lineWidth: 1)
        )
        .cornerRadius(12)
    }
}
