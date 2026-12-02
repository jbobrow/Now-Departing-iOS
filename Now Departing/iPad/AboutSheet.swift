//
//  AboutSheet.swift
//  Now Departing
//
//  The About page as an iPad sheet sized to what's on it, signature included,
//  rather than the standard sheet height that cut it off.
//

import SwiftUI

struct AboutSheet: View {
    /// Measured from the page itself once it's laid out
    @State private var contentHeight: CGFloat = 640

    var body: some View {
        if #available(iOS 18.0, *) {
            AboutView(app: .nowDeparting) { EmptyView() }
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
            AboutView(app: .nowDeparting) { EmptyView() }
        }
    }
}
