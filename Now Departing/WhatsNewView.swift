//
//  WhatsNewView.swift
//  Now Departing
//
//  What a version brings, shown once over the whole app to people who updated
//  to it, and again from the About page. Most updates arrive on their own, so
//  this is the only way they'd hear about them.
//

import SwiftUI
import UIKit

struct WhatsNew: Identifiable {
    struct Item: Identifiable {
        let icon: String
        let title: String
        let detail: String
        /// Only worth telling iPad people about
        var onlyOnPad = false
        /// Only for iPhone, such as news of the iPad app
        var onlyOnPhone = false
        /// Only for iPhone Duo itself
        var onlyOnDuo = false
        /// For every other iPhone, which gets the short version
        var notOnDuo = false

        var id: String { title }
    }

    /// A picture of the headline feature, above the list.
    enum Art { case linePeek }

    /// Major and minor only, so a 1.8.1 still shows what 1.8 brought.
    let version: String
    var art: Art? = nil
    let items: [Item]

    var id: String { version }

    /// Every version with something to show, newest first. A version without
    /// an entry shows nothing.
    static let releases: [WhatsNew] = [
        // iPhone Duo and the watch, so iPad keeps showing 1.9's. An iPhone Duo hears
        // about itself at length; other iPhones get the watch first, then Duo in a line.
        WhatsNew(version: "2.0", items: [
            Item(icon: "rectangle.split.2x1", title: "Made for iPhone Duo",
                 detail: "Unfold for your favorites, the stations around you and a map of every line, all on one screen. Folded, the familiar pages are on the front.",
                 onlyOnDuo: true),
            Item(icon: "map", title: "Line maps",
                 detail: "Every branch and stop of a line on iPhone Duo's inside screen, with the next trains coming to your station. Pinch to zoom, or tap a stop for its trains.",
                 onlyOnDuo: true),
            Item(icon: "arrow.left.arrow.right", title: "Fold without losing your place",
                 detail: "A train, station or line you have open stays open when you fold or unfold.",
                 onlyOnDuo: true),
            Item(icon: "applewatch.watchface", title: "On your watch face",
                 detail: "New Apple Watch complications in every size show a favorite's next trains. Tap one for all its times.",
                 onlyOnPhone: true),
            Item(icon: "rectangle.split.2x1", title: "Ready for iPhone Duo",
                 detail: "On iPhone Duo, unfold for your favorites, the stations around you and a map of every line, all on one screen.",
                 onlyOnPhone: true, notOnDuo: true),
        ]),
        WhatsNew(version: "1.9", items: [
            Item(icon: "ipad.landscape", title: "Now on iPad",
                 detail: "Open Now Departing on your iPad for your favorites, the stations around you and a map of every line, all on one screen.",
                 onlyOnPhone: true),
            Item(icon: "ipad.landscape", title: "Made for iPad",
                 detail: "Your favorites, the stations around you and every line, all on one screen. Narrow windows keep the familiar pages.",
                 onlyOnPad: true),
            Item(icon: "map", title: "Line maps",
                 detail: "Every branch and stop of a line, with the next trains coming to your station. Pinch to zoom, or tap a stop for its trains.",
                 onlyOnPad: true),
            Item(icon: "tram.fill", title: "Trains and stations",
                 detail: "A big countdown with the trains on their way, and every line at a station side by side.",
                 onlyOnPad: true),
            Item(icon: "rectangle.3.group", title: "An extra-large widget",
                 detail: "Three favorites and the closest station's trains on your Home Screen.",
                 onlyOnPad: true),
            Item(icon: "paintbrush", title: "Widgets in every style",
                 detail: "Line colors now read clearly on tinted and clear Home Screens, and each widget size offers just the stations it has room for."),
        ]),
        WhatsNew(version: "1.8", art: .linePeek, items: [
            Item(icon: "hand.tap", title: "The closest station on any line",
                 detail: "Press and hold a line on the Lines page to see its closest station, the walk there, and the next trains. Tap a direction for all its times."),
            Item(icon: "list.bullet", title: "Closest at the top",
                 detail: "Open a line and the station nearest you leads the list, when it's within walking distance."),
            Item(icon: "figure.walk", title: "Walking times",
                 detail: "Every station on Nearby shows how long it takes to walk there."),
            Item(icon: "hand.draw", title: "Swipe between pages",
                 detail: "Swipe left and right to move between Nearby, Lines and Favorites."),
        ]),
    ]

    static var currentVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// This version's entry, if it has one for this device.
    static var current: WhatsNew? {
        guard let currentVersion else { return nil }
        return releases
            .first { currentVersion == $0.version || currentVersion.hasPrefix($0.version + ".") }
            .flatMap { $0.forThisDevice }
    }

    /// The newest entry with something for this device, for the About page.
    static var latest: WhatsNew? { releases.lazy.compactMap(\.forThisDevice).first }

    /// Whether this is an iPhone Duo, folded or not: both its screens are far
    /// squarer (about 1.4 to 1) than any other iPhone's (1.78 to 1 and up).
    static var isDuo: Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let size = scenes.first?.screen.bounds.size, size.width > 0, size.height > 0 else { return false }
        return max(size.width, size.height) / min(size.width, size.height) < 1.6
    }

    /// This entry with only the items for this device; nil if none are.
    var forThisDevice: WhatsNew? {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let isDuo = Self.isDuo
        let shown = items.filter { item in
            if item.onlyOnDuo { return isDuo }
            if item.notOnDuo && isDuo { return false }
            return isPad ? !item.onlyOnPhone : !item.onlyOnPad
        }
        return shown.isEmpty ? nil : WhatsNew(version: version, art: art, items: shown)
    }
}

/// The version's highlights, in the look of the first-launch walkthrough.
struct WhatsNewView: View {
    let whatsNew: WhatsNew
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    SubwayGlobeArt(height: 110)
                        .accessibilityHidden(true)
                        .padding(.top, 32)

                    Text("What's New")
                        .font(.custom("HelveticaNeue-Bold", size: 34))
                        .padding(.top, 12)
                    Text("in Now Departing \(whatsNew.version)")
                        .font(.custom("HelveticaNeue", size: 18))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    if let art = whatsNew.art {
                        Group {
                            switch art {
                            case .linePeek: LinePeekArt()
                            }
                        }
                        .frame(maxWidth: 340)
                        .accessibilityHidden(true)
                        .padding(.top, 32)
                    }

                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(whatsNew.items) { item in
                            row(item)
                        }
                    }
                    .padding(.top, 36)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 420)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            OnboardingButton(title: "Continue", action: onContinue)
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func row(_ item: WhatsNew.Item) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: item.icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.blue)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.custom("HelveticaNeue-Bold", size: 18))
                Text(item.detail)
                    .font(.custom("HelveticaNeue", size: 16))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    WhatsNewView(whatsNew: WhatsNew.releases[0]) { }
        .preferredColorScheme(.dark)
}
