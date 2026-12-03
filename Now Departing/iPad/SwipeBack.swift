//
//  SwipeBack.swift
//  Now Departing
//
//  iPad's screens draw their own header with Back, which hides the navigation
//  bar, and a hidden bar turns off swiping in from the left edge to go back.
//  This turns it back on for the stack a screen is in.
//

import SwiftUI
import UIKit

extension View {
    /// Swipe from the left edge to go back, even with the navigation bar hidden.
    func swipeBackEnabled() -> some View {
        background(SwipeBackInstaller().frame(width: 0, height: 0))
    }
}

private struct SwipeBackInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> InstallerView { InstallerView() }
    func updateUIView(_ uiView: InstallerView, context: Context) {}

    final class InstallerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            // The hosting view controller is in place by the next turn of the run loop
            DispatchQueue.main.async { [weak self] in
                guard let navigation = self?.navigationController,
                      let gesture = navigation.interactivePopGestureRecognizer else { return }
                gesture.delegate = SwipeBackDelegate.shared
                gesture.isEnabled = true
            }
        }

        private var navigationController: UINavigationController? {
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController, let navigation = controller.navigationController {
                    return navigation
                }
                responder = current.next
            }
            return nil
        }
    }
}

/// Lets the swipe start only when there's a screen to go back to.
private final class SwipeBackDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = SwipeBackDelegate()

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let navigation = gestureRecognizer.view?.next as? UINavigationController else { return false }
        return navigation.viewControllers.count > 1
    }
}
