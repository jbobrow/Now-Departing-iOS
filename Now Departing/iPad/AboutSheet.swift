//
//  AboutSheet.swift
//  Now Departing
//
//  The About page as an iPad sheet sized to what's on it, signature included,
//  rather than the standard sheet height that cut it off.
//

import SwiftUI

struct AboutSheet: View {
    /// Closes the sheet and opens one of the About page's own pages
    let open: (AboutDestination) -> Void

    /// Measured from the page itself once it's laid out
    @State private var contentHeight: CGFloat = 640

    enum AboutDestination: Identifiable {
        case welcome, whatsNew(WhatsNew)

        var id: String {
            switch self {
            case .welcome: return "welcome"
            case .whatsNew(let whatsNew): return "whatsNew-\(whatsNew.version)"
            }
        }
    }

    private var page: some View {
        AboutView(app: .nowDeparting) {
            AboutRow(title: "How it works", systemImage: "questionmark.circle") {
                open(.welcome)
            }
            if let latest = WhatsNew.latest {
                AboutRow(title: "What's new in \(latest.version)", systemImage: "sparkles") {
                    open(.whatsNew(latest))
                }
            }
        }
    }

    var body: some View {
        if #available(iOS 18.0, *) {
            page
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                } action: { _, height in
                    // Never taller than fits comfortably on the smallest iPad
                    contentHeight = min(max(height, 400), 940)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 540, height: contentHeight)
                .presentationSizing(.fitted)
        } else {
            page
        }
    }
}
