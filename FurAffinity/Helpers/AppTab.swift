//
//  AppTab.swift
//  FurAffinity
//

/// The logged-in tabs, shared by iOS's `LoggedInView` and Android's `AndroidRootView`.
enum AppTab {
    case submissions
    case notes
    case notifications
    case userpage
    case settings

    /// `.settings` has no navigation stack, so a deep link from it opens in `.notifications`.
    static func forDeepLink(current: AppTab) -> AppTab {
        current == .settings ? .notifications : current
    }
}
