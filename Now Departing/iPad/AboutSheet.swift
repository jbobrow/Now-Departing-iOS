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

    /// The tallest the sheet can be: the window less a margin, and never more than
    /// fits comfortably on the smallest iPad
    private static var maxHeight: CGFloat {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        return min(940, (window?.bounds.height ?? 1000) - 60)
    }

    private var page: some View {
        // A way out besides the swipe, needed once an iPhone Duo folds with the
        // sheet still up
        aboutPage.sheetCloseButton()
    }

    private var aboutPage: some View {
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
                    // Never taller than the window has room for (iPhone Duo sideways is
                    // 669 pt tall); past that, the page scrolls
                    contentHeight = min(max(height, 400), Self.maxHeight)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 540, height: contentHeight)
                .presentationSizing(.fitted)
        } else {
            page
        }
    }
}

/// An × that closes the sheet or page it's in
struct SheetCloseButton: View {
    var size: CGFloat = 32

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(.thinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

extension View {
    /// Puts an × in the top trailing corner, when shown, that closes the sheet this is in
    func sheetCloseButton(_ shown: Bool = true) -> some View {
        overlay(alignment: .topTrailing) {
            if shown { SheetCloseButton().padding(16) }
        }
    }
}

/// A page over the whole of iPhone Duo's outside, one color edge to edge: the
/// content beside the side strip, and its × in the strip, in line under the
/// battery and just as big
struct SideStripPage<Content: View>: View {
    @ViewBuilder let content: Content

    /// Where the strip's status icon is: its ring is this wide, and ends this far down
    private static let statusIconSize: CGFloat = 40
    private static let statusIconBottom: CGFloat = 138

    var body: some View {
        GeometryReader { proxy in
            let strip = proxy.safeAreaInsets.trailing
            HStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Color.clear
                    .frame(width: strip)
                    .overlay(alignment: .top) {
                        SheetCloseButton(size: Self.statusIconSize)
                            .padding(.top, Self.statusIconBottom + 10)
                    }
            }
            .ignoresSafeArea(.container, edges: .trailing)
        }
        .background {
            ZStack {
                Color.black
                Rectangle().fill(.regularMaterial)
            }
            .ignoresSafeArea()
        }
    }
}
