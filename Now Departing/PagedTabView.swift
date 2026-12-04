//
//  PagedTabView.swift
//  Now Departing
//
//  A tab view whose pages can also be dragged between, with a bar that
//  stands in for the system tab bar (which can't be paged by swiping).
//

import SwiftUI

struct PagedTab: Identifiable {
    let id: Int
    let title: String
    let systemImage: String
}

struct PagedTabView<Page: View>: View {
    @Binding var selection: Int
    let tabs: [PagedTab]
    @ViewBuilder let page: (PagedTab) -> Page

    @State private var scrolledID: Int?
    @State private var progress: CGFloat        // continuous page position, for the bar's highlight
    @State private var coveredPages: Set<Int> = []
    @State private var reselectCounts: [Int: Int] = [:]
    @State private var leftCounts: [Int: Int] = [:]
    /// How far the bar reaches above the bottom safe area
    @State private var barInset: CGFloat = 0
    /// The width of a screen-side strip that holds the status bar, as on iPhone Duo's
    /// outer screen; the tabs move into it as a rail. Zero elsewhere.
    @State private var railWidth: CGFloat = 0
    /// What Back does for the pushed screen in front, when the tabs are in the rail
    @StateObject private var backs = PagedTabBacks()

    init(selection: Binding<Int>, tabs: [PagedTab], @ViewBuilder page: @escaping (PagedTab) -> Page) {
        _selection = selection
        self.tabs = tabs
        self.page = page
        _scrolledID = State(initialValue: selection.wrappedValue)
        _progress = State(initialValue: CGFloat(selection.wrappedValue))
    }

    var body: some View {
        ZStack {
            // Reads the screen's safe area from a view that keeps to it
            Color.clear
                .onGeometryChange(for: CGFloat.self) { proxy in
                    let insets = proxy.safeAreaInsets
                    return insets.trailing >= 60 && insets.leading < 1 ? insets.trailing : 0
                } action: { railWidth = $0 }
            if railWidth > 0 {
                // A strip down one side (iPhone Duo's outer screen) takes the tabs, which
                // frees the bottom for more trains. The pages end where the strip starts,
                // so nothing inside them also keeps clear of it.
                HStack(spacing: 0) {
                    pager
                    PagedTabRail(tabs: tabs, progress: progress, onSelect: select)
                        .frame(width: railWidth)
                        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
                }
                .ignoresSafeArea(.container, edges: .trailing)
                .environment(\.pagedTabBacks, backs)

                // A pushed screen's own Back has nowhere to show: the system puts a
                // navigation bar's buttons in the strip, which the pages stop short
                // of. So a stack of its own sits in the top of the strip, over the
                // rail, only to carry Back for whichever screen is in front. The
                // system draws it there as it does About's close, under the camera
                // and the status items. The tabs below it stay in reach.
                if let back = backs.front {
                    NavigationStack {
                        Color.clear
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Back", systemImage: "chevron.backward", action: back)
                                        .tint(.primary)
                                }
                                // The screen's own button, such as a service change, for
                                // the same reason: left in its own bar it would stand in
                                // a column inside the page and squeeze it
                                if let extra = backs.frontExtra {
                                    ToolbarItem(placement: .topBarTrailing) {
                                        Button(extra.title, systemImage: extra.systemImage, action: extra.action)
                                            .tint(extra.tint)
                                    }
                                }
                            }
                            .toolbarBackground(.hidden, for: .navigationBar)
                            .modifier(ClearNavigationBackground())
                    }
                    .frame(width: railWidth, height: PagedTabBacks.stripHeight)
                    // The system sets the button a little right of the status items'
                    // middle in a stack this narrow; this lines them up
                    .padding(.trailing, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .ignoresSafeArea(.container, edges: [.top, .trailing])
                }
            } else {
                pager
            }
        }
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(tabs) { tab in
                    page(tab)
                        .ignoresSafeArea(.container, edges: railWidth > 0 ? .trailing : [])
                        .containerRelativeFrame(.horizontal)
                        .environment(\.pagedTabRootReporter, PagedTabRootReporter(page: tab.id) { visible in
                            if visible {
                                coveredPages.remove(tab.id)
                            } else if tab.id == selection {
                                coveredPages.insert(tab.id)   // pages scrolled away also disappear; that's no push
                            }
                        })
                        .environment(\.pagedTabReselectCount, reselectCounts[tab.id, default: 0])
                        .environment(\.pagedTabLeftCount, leftCounts[tab.id, default: 0])
                        .environment(\.pagedTabBarInset, railWidth > 0 ? 0 : barInset)
                        .environment(\.pagedTabHasRail, railWidth > 0)
                        .id(tab.id)
                }
            }
            .scrollTargetLayout()
            .background(PagerEdgeGate(keepsMarginsFromSideStrip: railWidth > 0))
            // scrollDisabled below flows down to every list inside; only the pager should stop
            .environment(\.isScrollEnabled, true)
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrolledID)
        .scrollIndicators(.hidden)
        // While a page has something pushed, leave horizontal drags to the back swipe
        .scrollDisabled(coveredPages.contains(selection))
        .trackingPageProgress($progress)
        // Rebuilt (the strip coming or going, or back from the dashboard), the pager
        // returns to the page it was on, not the first
        .onAppear {
            if selection != tabs.first?.id { restorePosition(to: selection) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if railWidth == 0 {
                PagedTabBar(tabs: tabs, progress: progress, onSelect: select)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barInset = $0 }
            }
        }

        .onChange(of: scrolledID) { _, id in
            guard let id else { return }
            selection = id
            if #unavailable(iOS 18.0) { progress = CGFloat(id) }
        }
        .onChange(of: selection) { oldID, id in
            if scrolledID != id { scrolledID = id }
            // Once the page just left has slid out of sight, take it back to its first screen,
            // so every page is arrived at from the top
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if selection != oldID { leftCounts[oldID, default: 0] += 1 }
            }
        }
    }

    /// The page actually in view, which can differ from `scrolledID` just after
    /// the pager is rebuilt
    private var shownID: Int {
        tabs[min(max(Int(progress.rounded()), 0), tabs.count - 1)].id
    }

    /// A tap on a tab: the page it's already on goes back to its top
    private func select(_ id: Int) {
        if id == scrolledID, id == shownID {
            reselectCounts[id, default: 0] += 1
        } else if id == scrolledID {
            // Believed to be there but showing another page: go there for real
            restorePosition(to: id, animated: true)
        } else {
            withAnimation(.smooth(duration: 0.35)) { scrolledID = id }
        }
    }

    /// Puts the pager on `id` when the scroll view has lost its place. A new scroll
    /// view, as after folding iPhone Duo shut again, starts on the first page
    /// whatever `scrolledID` says, and setting the same ID again does nothing; so
    /// clear it and set it.
    private func restorePosition(to id: Int, animated: Bool = false) {
        scrolledID = nil
        DispatchQueue.main.async {
            if animated {
                withAnimation(.smooth(duration: 0.35)) { scrolledID = id }
            } else {
                scrolledID = id
            }
        }
    }
}

// MARK: - Rail

/// The tabs stacked down a side strip, under the status bar, within reach of a thumb.
private struct PagedTabRail: View {
    let tabs: [PagedTab]
    let progress: CGFloat
    let onSelect: (Int) -> Void

    private var selectedID: Int {
        tabs[min(max(Int(progress.rounded()), 0), tabs.count - 1)].id
    }

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            ForEach(tabs) { tab in
                let isOn = tab.id == selectedID
                Button {
                    onSelect(tab.id)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 21, weight: .medium))
                            .frame(height: 26)
                        Text(tab.title)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(width: 64, height: 60)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(uiColor: .systemGray5))
                            .opacity(isOn ? 1 : 0)
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: selectedID)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Bar

private struct PagedTabBar: View {
    let tabs: [PagedTab]
    let progress: CGFloat
    let onSelect: (Int) -> Void

    private let itemWidth: CGFloat = 90
    private let itemHeight: CGFloat = 54
    private let barPadding: CGFloat = 4

    /// Where a finger holds the highlight while dragging along the bar, in tab units
    @State private var dragPosition: CGFloat?
    /// The tab just chosen on the bar; the highlight waits there while the pages catch up
    @State private var pendingID: Int?

    private var lastIndex: CGFloat { CGFloat(tabs.count - 1) }

    /// The highlight's position in tab units
    private var highlightPosition: CGFloat {
        if let dragPosition { return dragPosition }
        if let pendingID { return CGFloat(pendingID) }
        return min(max(progress, 0), lastIndex)
    }

    private var selectedID: Int { tabs[Int(highlightPosition.rounded())].id }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                floatingBar
            } else {
                classicBar
            }
        }
        .onChange(of: progress) { _, newProgress in
            if let pendingID, abs(newProgress - CGFloat(pendingID)) < 0.01 {
                self.pendingID = nil
            }
        }
    }

    // A floating Liquid Glass bar. Its highlight follows the pages as they're dragged, and can
    // itself be dragged along the bar to switch tabs.
    @available(iOS 26.0, *)
    private var floatingBar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                itemLabel(tab, tinted: tab.id == selectedID)
                    .frame(width: itemWidth, height: itemHeight)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(tab.id == selectedID ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { select(tab.id) }
            }
        }
        .background(alignment: .leading) {
            Capsule()
                .fill(Color(uiColor: .systemGray5))
                .frame(width: itemWidth, height: itemHeight)
                .offset(x: highlightPosition * itemWidth)
        }
        .padding(barPadding)
        .contentShape(.capsule)
        .gesture(barDrag)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.bottom, -8)   // sits partway into the home indicator's area, like the system bar
    }

    private var barDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // Center the highlight under the finger, kept within the bar
                let position = (value.location.x - barPadding) / itemWidth - 0.5
                let clamped = min(max(position, 0), lastIndex)
                withAnimation(dragPosition == nil ? .spring(response: 0.3, dampingFraction: 0.7)
                                                  : .interactiveSpring(response: 0.2, dampingFraction: 0.85)) {
                    dragPosition = clamped
                }
            }
            .onEnded { value in
                let isTap = hypot(value.translation.width, value.translation.height) < 10
                select(selectedID, isTap: isTap)
            }
    }

    /// A slide that comes back to the current tab just settles; only a tap there counts as tapping it again
    private func select(_ id: Int, isTap: Bool = true) {
        let isCurrent = abs(progress - CGFloat(id)) <= 0.01
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            dragPosition = nil
            if !isCurrent { pendingID = id }
        }
        if isCurrent && !isTap { return }
        onSelect(id)
        // In case the pages never settle on it (another drag, say), stop holding the highlight
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if pendingID == id {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { pendingID = nil }
            }
        }
    }

    private var classicBar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                Button {
                    select(tab.id)
                } label: {
                    itemLabel(tab, tinted: tab.id == selectedID)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(tab.id == selectedID ? .isSelected : [])
            }
        }
        // The labels stretch to any height; left unbounded, the bar takes the whole screen
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 7)
        .padding(.bottom, 2)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private func itemLabel(_ tab: PagedTab, tinted: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: tab.systemImage)
                .font(.system(size: 21, weight: .medium))
                .frame(height: 26)
            Text(tab.title)
                .font(.system(size: 10, weight: .semibold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(tinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .contentShape(.rect)
    }
}

// MARK: - Edge Gate

/// Keeps the pager from claiming drags that head past its first or last page, so they reach
/// the rows instead: Nearby's swipe-right to favorite and Favorites' swipe-left to delete.
private struct PagerEdgeGate: UIViewRepresentable {
    /// With the tabs in a side strip, the pager reaches under it, and UIKit would pass
    /// that strip on to every list as an extra margin; the pages end before it anyway.
    var keepsMarginsFromSideStrip = false

    func makeUIView(context: Context) -> GateInstallerView {
        let view = GateInstallerView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: GateInstallerView, context: Context) {
        uiView.ignoresSideSafeArea = keepsMarginsFromSideStrip
    }

    final class GateInstallerView: UIView {
        private let gate = UIPanGestureRecognizer()
        private let gateDelegate = GateDelegate()
        var ignoresSideSafeArea = false {
            didSet { applySafeArea() }
        }

        /// The pager's own settings, put back when the strip goes (unfolding, say)
        private var original: (margins: Bool, adjustment: UIScrollView.ContentInsetAdjustmentBehavior)?

        private func applySafeArea() {
            guard let pager = gateDelegate.pager else { return }
            if ignoresSideSafeArea {
                if original == nil {
                    original = (pager.insetsLayoutMarginsFromSafeArea, pager.contentInsetAdjustmentBehavior)
                }
                pager.insetsLayoutMarginsFromSafeArea = false
                pager.contentInsetAdjustmentBehavior = .never
            } else if let original {
                pager.insetsLayoutMarginsFromSafeArea = original.margins
                pager.contentInsetAdjustmentBehavior = original.adjustment
                self.original = nil
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard gateDelegate.pager == nil, window != nil else { return }

            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            guard let scrollView = ancestor as? UIScrollView else { return }

            gateDelegate.pager = scrollView
            gate.delegate = gateDelegate
            gate.cancelsTouchesInView = false
            scrollView.addGestureRecognizer(gate)
            // The pager's pan waits on the gate's call about which way the drag is heading
            scrollView.panGestureRecognizer.require(toFail: gate)
            applySafeArea()
        }
    }

    final class GateDelegate: NSObject, UIGestureRecognizerDelegate {
        weak var pager: UIScrollView?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pager, let gate = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = gate.velocity(in: pager)
            guard abs(velocity.x) > abs(velocity.y) else { return false }

            let offset = pager.contentOffset.x
            let maxOffset = pager.contentSize.width - pager.bounds.width
            let atFirstPage = offset <= 1
            let atLastPage = offset >= maxOffset - 1
            if (velocity.x > 0 && atFirstPage) || (velocity.x < 0 && atLastPage) {
                // Sit this touch out. Recognizing instead would also hold off the row's swipe.
                let pan = pager.panGestureRecognizer
                pan.isEnabled = false
                DispatchQueue.main.async { pan.isEnabled = true }
            }
            // Never claims the drag itself
            return false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

// MARK: - Root Tracking

/// Set by PagedTabView on each page; that page's navigation root reports when it shows and hides.
struct PagedTabRootReporter: Equatable {
    let page: Int
    let report: (Bool) -> Void

    // The closure only writes the pager's state, so the page identifies it
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.page == rhs.page }
}

extension EnvironmentValues {
    @Entry var pagedTabRootReporter: PagedTabRootReporter?
    /// Goes up each time the page's tab is tapped while it's already showing, e.g. to pop to root.
    @Entry var pagedTabReselectCount = 0
    /// Goes up each time the pager has moved off the page and it's out of sight.
    @Entry var pagedTabLeftCount = 0
    /// How far the bar reaches above the bottom safe area. The bar floats over the pages and
    /// their safe area doesn't make room for it, so their lists add this at the bottom.
    @Entry var pagedTabBarInset: CGFloat = 0
    /// Whether the tabs are in a side rail, as on the outside of iPhone Duo
    @Entry var pagedTabHasRail = false
    /// Where pushed screens leave their Back while the tabs are in a side rail
    @Entry var pagedTabBacks: PagedTabBacks?
}

/// The Back actions of the screens pushed on the pages, the one in front last.
final class PagedTabBacks: ObservableObject {
    @Published private var actions: [(id: UUID, action: () -> Void)] = []

    /// The top of the strip given over to Back: past the status items, short of the tabs
    static let stripHeight: CGFloat = 300

    var front: (() -> Void)? { actions.last?.action }

    func add(_ id: UUID, _ action: @escaping () -> Void) {
        actions.removeAll { $0.id == id }
        actions.append((id, action))
    }

    func remove(_ id: UUID) {
        actions.removeAll { $0.id == id }
    }

    /// A button a pushed screen wants beside Back, the one in front last
    @Published private var extras: [(id: UUID, item: PagedTabStripItem)] = []

    var frontExtra: PagedTabStripItem? { extras.last?.item }

    func setExtra(_ id: UUID, _ item: PagedTabStripItem?) {
        extras.removeAll { $0.id == id }
        if let item { extras.append((id, item)) }
    }
}

/// A screen's own button for the side strip.
struct PagedTabStripItem {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void
}

/// Puts a pushed screen's button in the side strip under Back (iPhone Duo folded).
/// Does nothing where there's no strip: the screen keeps it in its own bar there.
private struct PagedTabStripButton: ViewModifier {
    let isShown: Bool
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void
    @Environment(\.pagedTabBacks) private var backs
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear(perform: update)
            .onChange(of: isShown) { update() }
            .onChange(of: tint) { update() }
            .onDisappear { backs?.setExtra(id, nil) }
    }

    private func update() {
        backs?.setExtra(id, isShown ? PagedTabStripItem(title: title, systemImage: systemImage, tint: tint, action: action) : nil)
    }
}

/// Nothing behind a stack that's there only for its bar
private struct ClearNavigationBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.containerBackground(.clear, for: .navigation)
        } else {
            content
        }
    }
}

/// Gives a pushed screen a Back button in the side strip (iPhone Duo folded),
/// where its navigation bar's own can't show.
private struct PagedTabBackButton: ViewModifier {
    @Environment(\.pagedTabBacks) private var backs
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { backs?.add(id) { dismiss() } }
            .onDisappear { backs?.remove(id) }
    }
}

extension View {
    /// For a screen pushed on a page: Back in the side strip when the tabs are there.
    func pagedTabBackButton() -> some View {
        modifier(PagedTabBackButton())
    }

    /// For a screen pushed on a page: its own button under Back in the side strip,
    /// when the tabs are there. The screen leaves it out of its own bar then
    /// (see `pagedTabHasRail`).
    func pagedTabStripButton(_ title: String, systemImage: String, tint: Color, isShown: Bool,
                             action: @escaping () -> Void) -> some View {
        modifier(PagedTabStripButton(isShown: isShown, title: title, systemImage: systemImage, tint: tint, action: action))
    }

    /// Marks the root of a page's NavigationStack. Paging pauses while the root is covered by a pushed view.
    func pagedTabRoot() -> some View {
        modifier(PagedTabRootModifier())
    }

    /// Room at the end of a list for the bar, so its last rows can scroll out from under it
    func clearsPagedTabBar() -> some View {
        modifier(PagedTabBarClearance())
    }

    /// Calls `popToRoot` when the page's tab is tapped again while it's showing, and, without
    /// animation, once the pager has left the page.
    func pagedTabPopsToRoot(_ popToRoot: @escaping () -> Void) -> some View {
        modifier(PagedTabPopModifier(popToRoot: popToRoot))
    }
}

private struct PagedTabBarClearance: ViewModifier {
    @Environment(\.pagedTabBarInset) private var barInset

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: barInset)
        }
    }
}

private struct PagedTabPopModifier: ViewModifier {
    let popToRoot: () -> Void
    @Environment(\.pagedTabReselectCount) private var reselectCount
    @Environment(\.pagedTabLeftCount) private var leftCount

    func body(content: Content) -> some View {
        content
            .onChange(of: reselectCount) { popToRoot() }
            .onChange(of: leftCount) {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction, popToRoot)
            }
    }
}

private struct PagedTabRootModifier: ViewModifier {
    @Environment(\.pagedTabRootReporter) private var reporter

    func body(content: Content) -> some View {
        content
            .background(NavigationBarMarginFix())
            .onAppear { reporter?.report(true) }
            .onDisappear { reporter?.report(false) }
    }
}

/// Inside the pager's scroll view, UIKit gives each page's navigation controller no minimum side
/// margins, which runs large titles into the screen edge. This restores the usual margins.
private struct NavigationBarMarginFix: UIViewRepresentable {
    func makeUIView(context: Context) -> FixView {
        let view = FixView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: FixView, context: Context) {}

    final class FixView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }

            var responder: UIResponder? = self
            while let current = responder, !(current is UINavigationController) { responder = current.next }
            guard let navigationController = responder as? UINavigationController,
                  let host = navigationController.parent else { return }

            let minimum = host.systemMinimumLayoutMargins
            navigationController.navigationBar.directionalLayoutMargins.leading = minimum.leading
            navigationController.navigationBar.directionalLayoutMargins.trailing = minimum.trailing
        }
    }
}

private extension View {
    @ViewBuilder
    func trackingPageProgress(_ progress: Binding<CGFloat>) -> some View {
        if #available(iOS 18.0, *) {
            onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.containerSize.width > 0 ? geometry.contentOffset.x / geometry.containerSize.width : 0
            } action: { _, newValue in
                progress.wrappedValue = newValue
            }
        } else {
            self
        }
    }
}
