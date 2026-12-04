//
//  FavoriteItem.swift
//  Now Departing
//
//  Created by Jonathan Bobrow on 1/31/25.
//


import Foundation
import SwiftUI
import Combine
import WidgetKit

// Defines the structure for a favorite item
struct FavoriteItem: Codable, Identifiable, Equatable {
    let id: String
    let lineId: String
    let stationName: String
    let stationDisplay: String
    let direction: String
    /// GTFS parent stop ID (e.g. "127" for Times Square on the 1/2/3 platforms).
    /// Stored here so the widget can query the MTA GTFS-RT feed without needing
    /// access to the full stations dictionary.
    let stationGtfsStopId: String?

    init(lineId: String, stationName: String, stationDisplay: String, direction: String, stationGtfsStopId: String? = nil) {
        self.id = UUID().uuidString
        self.lineId = lineId
        self.stationName = stationName
        self.stationDisplay = stationDisplay
        self.direction = direction
        self.stationGtfsStopId = stationGtfsStopId
    }
}

extension FavoriteItem {
    /// Opens this favorite's times in the app: on the Favorites page on iPhone,
    /// straight to the train on the watch.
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

/// The train last opened on the watch. Its complications follow this one unless
/// a favorite is picked for them.
enum LastViewedTrain {
    private static let key = "lastViewedTrain"
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: "group.com.move38.Now-Departing") ?? .standard
    }

    static func save(lineId: String, station: Station, direction: String) {
        let current = load()
        guard current?.lineId != lineId || current?.stationName != station.name || current?.direction != direction else { return }
        let train = FavoriteItem(lineId: lineId, stationName: station.name, stationDisplay: station.display,
                                 direction: direction, stationGtfsStopId: station.gtfsStopId)
        if let data = try? JSONEncoder().encode(train) {
            defaults.set(data, forKey: key)
        }
    }

    static func load() -> FavoriteItem? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(FavoriteItem.self, from: data)
    }
}

// Manages favorite stations storage and operations
class FavoritesManager: ObservableObject {
    @Published private(set) var favorites: [FavoriteItem] = []
    private let favoritesKey = "savedFavorites"
    private let appGroupId = "group.com.move38.Now-Departing"

    init() {
        loadFavorites()
        #if canImport(WatchConnectivity)
        WatchSyncManager.shared.onFavoritesReceived = { [weak self] remoteFavorites in
            self?.applyRemoteFavorites(remoteFavorites)
        }
        #endif
    }

    // Load favorites from UserDefaults (with App Group support for widgets)
    private func loadFavorites() {
        // Try to load from App Group first (for widget support)
        if let sharedDefaults = UserDefaults(suiteName: appGroupId),
           let data = sharedDefaults.data(forKey: favoritesKey),
           let decodedFavorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            favorites = decodedFavorites
            return
        }

        // Fallback to standard UserDefaults and migrate if found
        if let data = UserDefaults.standard.data(forKey: favoritesKey),
           let decodedFavorites = try? JSONDecoder().decode([FavoriteItem].self, from: data) {
            favorites = decodedFavorites
            // Migrate to App Group
            saveFavorites()
        }
    }

    // Save favorites to UserDefaults (with App Group support for widgets)
    private func saveFavorites() {
        if let encoded = try? JSONEncoder().encode(favorites) {
            if let sharedDefaults = UserDefaults(suiteName: appGroupId) {
                sharedDefaults.set(encoded, forKey: favoritesKey)
            }
            UserDefaults.standard.set(encoded, forKey: favoritesKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
        #if canImport(WatchConnectivity)
        WatchSyncManager.shared.send(favorites: favorites)
        #endif
    }

    // Apply favorites received from the other device without triggering
    // another sync push (avoids a ping-pong loop).
    private func applyRemoteFavorites(_ remoteFavorites: [FavoriteItem]) {
        guard remoteFavorites != favorites else { return }
        favorites = remoteFavorites
        if let encoded = try? JSONEncoder().encode(favorites) {
            if let sharedDefaults = UserDefaults(suiteName: appGroupId) {
                sharedDefaults.set(encoded, forKey: favoritesKey)
            }
            UserDefaults.standard.set(encoded, forKey: favoritesKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    
    // Add a new favorite
    func addFavorite(lineId: String, stationName: String, stationDisplay: String, direction: String, gtfsStopId: String? = nil) {
        let favorite = FavoriteItem(lineId: lineId, stationName: stationName, stationDisplay: stationDisplay, direction: direction, stationGtfsStopId: gtfsStopId)
        if !favorites.contains(where: { $0.stationName == stationName && $0.lineId == lineId && $0.direction == direction }) {
            favorites.append(favorite)
            saveFavorites()
        }
    }
    
    // Remove a favorite
    func removeFavorite(favorite: FavoriteItem) {
        favorites.removeAll(where: { $0.id == favorite.id })
        saveFavorites()
    }
    
    // Check if a station is already favorited
    func isFavorite(lineId: String, stationName: String, direction: String) -> Bool {
        return favorites.contains(where: { $0.stationName == stationName && $0.lineId == lineId && $0.direction == direction })
    }

    // Reorder favorites
    func reorderFavorites(from source: IndexSet, to destination: Int) {
        favorites.move(fromOffsets: source, toOffset: destination)
        saveFavorites()
    }
}
