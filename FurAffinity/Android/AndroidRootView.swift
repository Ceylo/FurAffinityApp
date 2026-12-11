//
//  AndroidRootView.swift
//  FurAffinityUI (Android)
//
//  Root of the Android app, mirroring iOS's `RootView`: the shared `HomeView` until
//  a session exists, then the ported tabs — which stand in for `LoggedInView` and
//  grow as screens are ported. The Submissions, Notes, Notifications and Profile tabs
//  are each a `NavigationStack` fed by the shared `NavigationStream`; pushed
//  destinations come from `view(for:)` in InAppNavigation+Android.swift.
//
//  HomeView owns the session on both platforms (it calls `model.setSession`), so
//  this view only reads `model.session` — including for logout, which SettingsView
//  performs by setting it back to nil.
//

import SwiftUI
import FAKit

struct AndroidRootView: View {
    @State private var model = Model()
    @State private var navigationStream = NavigationStream()
    @State private var challengeCoordinator = CloudflareChallengeCoordinator.shared
    @State private var submissionsPath = [FATarget]()
    @State private var notesPath = [FATarget]()
    @State private var notificationsPath = [FATarget]()
    @State private var userpagePath = [FATarget]()
    @State private var selectedTab: Tab = .submissions
    @State private var notificationCoordinator = NotificationCoordinator.shared

    enum Tab {
        case submissions
        case notes
        case notifications
        case userpage
        case settings
    }

    private func handleTarget(_ target: FATarget) {
        switch selectedTab {
        case .notifications:
            notificationsPath.append(target)
        case .submissions:
            submissionsPath.append(target)
        case .notes:
            notesPath.append(target)
        case .userpage:
            userpagePath.append(target)
        case .settings:
            // As iOS's `LoggedInView.Tab.forDeepLink`.
            selectedTab = .notifications
            notificationsPath.append(target)
        }
    }

    var body: some View {
        ZStack {
            // The app's long-lived WebView, mirroring RootView's hidden
            // FAChallengeView on iOS: it holds the User-Agent `cf_clearance` is
            // bound to and serves FAHTTPDataSource's challenge fallback, so it has
            // to stay mounted for the whole session — see FAWebSession.
            //
            // It sits at the *bottom* of the stack at full size, hidden by the
            // opaque background above rather than by being shrunk or faded: it has
            // to keep rendering to clear a Cloudflare challenge (see
            // FAWebSessionView).
            FAWebSessionView()

            // Stable host for the passive challenge layer. Keeping the conditional
            // inside this sibling prevents challenge state changes from changing
            // the root ZStack's child structure and recreating its navigation host.
            ZStack {
                // Stage 1 of the two-stage flow: a challenge view for the passive
                // resolution most managed challenges do without a human. Kept below
                // the opaque background for the same reason as FAWebSessionView — it
                // has to lay out and render at full size to solve anything — and it
                // escalates to the sheet only when Cloudflare says the challenge is
                // interactive, or when the coordinator's safety timeout expires.
                if challengeCoordinator.backgroundResolutionPending {
                    FAChallengeView(
                        // Push the fresh clearance into the image layer *before* the
                        // parked callers are released. Nothing else pushes it, so
                        // without this every image replays a dead clearance until some
                        // later page fetch happens to refresh it.
                        onResolved: { refreshCredentialsThenRelease() },
                        onInteractionRequired: { challengeCoordinator.markInteractionRequired() }
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }

            Color(.systemBackground)
                .ignoresSafeArea()

            if model.session == nil {
                HomeView()
                    // Entry point for driving ported screens on the emulator without
                    // solving a Cloudflare challenge, which needs a real click in the
                    // emulator window. Gated on `android:debuggable` rather than
                    // `#if DEBUG`: skipstone skips those blocks when it generates the
                    // view bridge, so a compile-time fence here would be inert. FA
                    // image URLs still need the WebView's clearance, so images other
                    // than the demo user's avatar and banner show placeholders.
                    .overlay(alignment: .top) {
                        if AndroidAppInfo.isDebuggable {
                            VStack(spacing: 4) {
                                Button("Continue offline (debug)") {
                                    signIn(offlineWith: OfflineFASession.default)
                                }
                                // The empty feed is otherwise unreachable: the
                                // default offline session always has submissions.
                                Button("Continue offline, empty (debug)") {
                                    signIn(offlineWith: OfflineFASession.empty)
                                }
                            }
                            .font(.footnote)
                        }
                    }
            } else {
                TabView(selection: $selectedTab) {
                    NavigationStack(path: $submissionsPath) {
                        SubmissionsTabView()
                            .navigationDestination(for: FATarget.self) { target in
                                view(for: target)
                            }
                    }
                    .tabItem {
                        tabLabel("Submissions", systemImage: "rectangle.grid.2x2")
                    }
                    .tag(Tab.submissions)

                    NavigationStack(path: $notesPath) {
                        RemoteNotesView()
                            .navigationDestination(for: FATarget.self) { target in
                                view(for: target)
                            }
                    }
                    .badge(model.displayedUnreadNoteCount)
                    .tabItem {
                        tabLabel("Notes", systemImage: "message")
                    }
                    .tag(Tab.notes)

                    NavigationStack(path: $notificationsPath) {
                        RemoteNotificationsView()
                            .navigationDestination(for: FATarget.self) { target in
                                view(for: target)
                            }
                    }
                    .badge(model.displayedNotificationCount)
                    .tabItem {
                        tabLabel("Notifications", systemImage: "bell")
                    }
                    .tag(Tab.notifications)

                    NavigationStack(path: $userpagePath) {
                        CurrentUserView()
                            .navigationDestination(for: FATarget.self) { target in
                                view(for: target)
                            }
                    }
                    .tabItem {
                        tabLabel("Profile", systemImage: "person.crop.circle")
                    }
                    .tag(Tab.userpage)

                    // SettingsView brings its own NavigationStack, same as on iOS,
                    // and has no FATarget destinations.
                    SettingsView()
                        // Same "an update is available" dot as LoggedInView's.
                        .badge(model.appInfo.isUpToDate == false ? " " : nil)
                        .tabItem {
                            tabLabel("Settings", systemImage: "slider.horizontal.3")
                        }
                        .tag(Tab.settings)
                }
                // As on LoggedInView: asks for the permission, advances the watermarks,
                // and schedules the background refresh.
                .backgroundRefreshLifecycle()
            }
        }
        .overlay(alignment: .bottom) {
            FAPlusInvitationOverlay(
                overlay: model.displayedFAPlusOverlay,
                bottomInset: 88,
                onLearnMore: { model.learnAboutFAPlus() },
                onDismiss: { model.dismissFAPlusOverlay() }
            )
        }
        // Above the TabView so they also cover pushed screens.
        .overlay(alignment: .top) {
            errorBanner
        }
        .onChange(of: challengeCoordinator.backgroundResolutionPending) { _, started in
            if started { FAWebSession.shared.noteSolveStarted() }
        }
        // Says why the app is waiting during stage 1, and is the only way to reach
        // stage 2 on demand — the coordinator otherwise escalates on its own timeout.
        .overlay(alignment: .top) {
            if challengeCoordinator.backgroundResolutionPending {
                CloudflareResolutionOverlay()
                    .padding(.top, 8)
            }
        }
        // Stage 2: the challenge needs a human. Dismissing without solving it
        // fails the parked request rather than leaving it hanging.
        .sheet(
            isPresented: Binding(
                get: { challengeCoordinator.pending },
                set: { isPresented in
                    if !isPresented && challengeCoordinator.pending {
                        challengeCoordinator.markFailed()
                    }
                }
            )
        ) {
            FAChallengeView(
                onResolved: { refreshCredentialsThenRelease() }
            )
        }
        .whatsNewSheet(model: model)
        .task {
            // FAKit's defaults can't reach either of these on Android: there is
            // no UIApplication, and the cookies live in the WebView's own jar.
            CloudflareChallengeCoordinator.shared.configure(
                isInBackground: { false },
                cookieProvider: { FAWebSession.shared.lastKnownAuthCookies },
                // Generous next to iOS's 8 s: a managed challenge on the emulator
                // takes 15-20 s to clear itself, and escalating sooner would put a
                // sheet in front of the user that was about to go away by itself.
                safetyTimeout: .seconds(25)
            )
        }
        .environment(model)
        .environment(model.errorStorage)
        .environment(\.navigationStream, navigationStream)
        .onChange(of: navigationStream.latest) { _, event in
            guard let event else { return }
            handleTarget(event.target)
        }
        // The tabs outlive the session here, unlike LoggedInView on iOS.
        .onChange(of: model.session == nil) { _, loggedOut in
            guard loggedOut else { return }
            submissionsPath = []
            notesPath = []
            notificationsPath = []
            userpagePath = []
            selectedTab = .submissions
        }
        // A conversation's launcher shortcut.
        .onOpenURL { url in
            notificationCoordinator.setPendingDeepLink(fromURLString: url.absoluteString)
        }
        // A notification tap, a shortcut or `faOpenURL`, held until there is a session to open it in.
        .task(id: "\(model.session != nil) \(notificationCoordinator.pendingDeepLink != nil)") {
            guard model.session != nil, let target = notificationCoordinator.pendingDeepLink else { return }
            notificationCoordinator.pendingDeepLink = nil
            navigationStream.send(target)
        }
        .autorefreshingOnForeground {
            await model.autorefreshIfNeeded()
        }
    }

    private func signIn(offlineWith session: OfflineFASession) {
        Task {
            await session.seedDemoImages()
            await storeLocalizedError(in: model.errorStorage, action: "Sign In", webBrowserURL: nil) {
                try await model.setSession(session)
            }
        }
    }

    /// Hand the freshly minted clearance to the image layer, then release whoever
    /// was parked on the challenge.
    ///
    /// Ordinary page traffic refreshes the image layer on its own (`FAWebSession`
    /// wires `liveCookieHeader` through `refreshedCookieHeader()`), but a re-solve
    /// isn't always followed by a page fetch — and images alone would then keep
    /// replaying the clearance the WebView no longer has.
    ///
    /// **The order of these two lines is load-bearing.** `FAHTTPDataSource`'s repair
    /// evicts the connection pool the moment `awaitResolution()` returns and then
    /// redials on the *live* cookie header; releasing before the refresh would send
    /// that redial out with the dead clearance. See `repairAndResolve`, which
    /// carries the matching comment.
    private func refreshCredentialsThenRelease() {
        Task { @MainActor in
            let (clearance, rotated) = await FAWebSession.shared.refreshCredentialsAfterSolve()
            if rotated {
                await FAImageStore.shared.endChallengeCooldown()
                CloudflareChallengeCoordinator.shared.markResolved()
            } else {
                logger.warning("[CFREPAIR] solve kept cf_clearance \(clearance.map { "\($0.prefix(8))…" } ?? "<none>"), no repair")
                CloudflareChallengeCoordinator.shared.markResolvedWithoutNewClearance()
            }
            await persistCookies()
        }
    }

    private func tabLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label {
            Text(title)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        } icon: {
            Image(systemName: systemImage)
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let error = model.errorStorage.error {
            VStack(spacing: 4) {
                Text(error.relatedAction ?? "Error")
                    .font(.headline)
                Text(error.errorDescription ?? "Something went wrong.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                Button("Dismiss") { model.errorStorage.error = nil }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(.thinMaterial)
        }
    }
}
