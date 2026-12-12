//
//  LoggedInView.swift
//  FurAffinity
//
//  Created by Ceylo on 13/11/2021.
//

#if !FA_SKIP_MODULE

import SwiftUI
import FAKit

struct LoggedInView: View {
    @Environment(Model.self) private var model
    @Environment(NotificationCoordinator.self) private var notificationCoordinator
    @State private var selectedTab: AppTab = .submissions
    @State private var navigationStream = NavigationStream()
    @State private var submissionsNavigationStack = NavigationPath()
    @State private var notesNavigationStack = NavigationPath()
    @State private var notificationsNavigationStack = NavigationPath()
    @State private var userpageNavigationStack = NavigationPath()

    private func append(_ target: FATarget, to tab: AppTab) {
        switch tab {
        case .submissions:
            submissionsNavigationStack.append(target)
        case .notes:
            notesNavigationStack.append(target)
        case .notifications:
            notificationsNavigationStack.append(target)
        case .userpage:
            userpageNavigationStack.append(target)
        case .settings:
            fatalError("Internal inconsistency")
        }
    }

    func handleTarget(_ target: FATarget) {
        append(target, to: selectedTab)
    }

    /// Navigates to a target coming from a notification tap. Unlike
    /// `handleTarget`, this works from any tab (including Settings) because
    /// `AppTab.forDeepLink(current:)` never yields `.settings`.
    private func navigate(to target: FATarget) {
        let tab = AppTab.forDeepLink(current: selectedTab)
        selectedTab = tab
        append(target, to: tab)
    }

    private func drainPendingDeepLink() {
        guard let target = notificationCoordinator.pendingDeepLink else {
            return
        }
        notificationCoordinator.pendingDeepLink = nil
        navigate(to: target)
    }

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                if model.session != nil {
                    NavigationStack(path: $submissionsNavigationStack) {
                        SubmissionsTabView()
                            .navigationDestination(for: FATarget.self) { nav in
                                view(for: nav)
                            }
                    }
                    .tabItem {
                        Label("Submissions", systemImage: "rectangle.grid.2x2")
                    }
                    .tag(AppTab.submissions)
                    
                    NavigationStack(path: $notesNavigationStack) {
                        RemoteNotesView()
                            .navigationDestination(for: FATarget.self) { nav in
                                view(for: nav)
                            }
                    }
                    .badge(model.displayedUnreadNoteCount)
                    .tabItem {
                        Label("Notes", systemImage: "message")
                    }
                    .tag(AppTab.notes)
                    
                    NavigationStack(path: $notificationsNavigationStack) {
                        RemoteNotificationsView()
                            .navigationDestination(for: FATarget.self) { nav in
                                view(for: nav)
                            }
                    }
                    .badge(model.displayedNotificationCount)
                    .tabItem {
                        Label("Notifications", systemImage: "bell")
                    }
                    .tag(AppTab.notifications)
                    
                    NavigationStack(path: $userpageNavigationStack) {
                        CurrentUserView()
                            .navigationDestination(for: FATarget.self) { nav in
                                view(for: nav)
                            }
                    }
                    .tabItem {
                        Label("Profile", systemImage: "person.crop.circle")
                    }
                    .tag(AppTab.userpage)
                }
                
                SettingsView()
                    .badge(model.appInfo.isUpToDate == false ? " " : nil)
                    .tabItem {
                        Label("Settings", systemImage: "slider.horizontal.3")
                    }
                    .tag(AppTab.settings)
            }
            ErrorDisplay()
        }
        .overlay(alignment: .bottom) {
            FAPlusInvitationOverlay(
                overlay: model.displayedFAPlusOverlay,
                bottomInset: 64,
                onLearnMore: { model.learnAboutFAPlus() },
                onDismiss: { model.dismissFAPlusOverlay() }
            )
        }
        .onOpenURL { url in
            FATarget(with: url).map(handleTarget)
        }
        .environment(\.navigationStream, navigationStream)
        .onChange(of: navigationStream.latest) { _, event in
            guard let event else { return }
            handleTarget(event.target)
        }
        // Drain a notification deep link. `initial: true` covers a tap that
        // cold-launched the app (value already set when this view mounts); the
        // change handler covers taps while the app is already running.
        .onChange(of: notificationCoordinator.pendingDeepLink, initial: true) { _, _ in
            drainPendingDeepLink()
        }
        .onAppear {
            let tabBarAppearance = UITabBarAppearance()
            tabBarAppearance.configureWithDefaultBackground()
            UITabBar.appearance().scrollEdgeAppearance = tabBarAppearance
        }
        .autorefreshingOnForeground {
            await model.autorefreshIfNeeded()
        }
        .backgroundRefreshLifecycle()
    }
}

#Preview {
    withAsync({ try await Model.demo }) {
        LoggedInView()
            .environment($0)
            .environment($0.errorStorage)
            .environment(NotificationCoordinator.shared)
    }
}

#endif
