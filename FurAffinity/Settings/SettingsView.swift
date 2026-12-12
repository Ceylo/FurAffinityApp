//
//  SettingsView.swift
//  FurAffinity
//
//  Created by Ceylo on 17/11/2021.
//

import SwiftUI
import FAKit
import FALogging
import Defaults

struct SettingsView: View {
    // Not private: skipstone can't bridge a private @State/@Environment.
    @Environment(Model.self) var model
    @Environment(\.openURL) var openURL
    @State var dumpingLogs = false

    @Default(.animateAvatars) private var animateAvatars: Bool
    @Default(.addMessageToSharedItems) private var addMessageToSharedItems: Bool
    @Default(.crashReportingEnabled) private var crashReportingEnabled: Bool

    @State var cachedFileSize = "unknown"

    @State var cleaningCache = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Settings")
        }
    }

    private var content: some View {
        Form {
            Section("App information") {
                Link("Website", destination: URL(string: "https://furaffinity.app")!)
                Link("Privacy policy", destination: URL(string: "https://github.com/Ceylo/FurAffinityApp/blob/main/Privacy%20Policy.md")!)
                Link("Feature request & bug report", destination: URL(string: "https://github.com/Ceylo/FurAffinityApp/issues")!)
                LabeledContent("Current version", value: model.appInfo.currentVersion?.shortDescription ?? "Unknown")

                LabeledContent("Latest available version", value:  (model.appInfo.latestRelease?.version.shortDescription ?? "…"))

                if let latestRelease = model.appInfo.latestRelease,
                   let isUpToDate = model.appInfo.isUpToDate,
                   !isUpToDate {
                    NavigationLink("What's New in \(latestRelease.version.shortDescription)") {
                        ReleaseNotesPage(release: latestRelease)
                    }
                    ReleaseDownloadLink(release: latestRelease)
                        .padding(.bottom, 5)
                }
            }
            
            Section {
                LabeledContent("FA+ subscription") {
                    HStack(spacing: 12) {
                        Text(faPlusStatusText)
                        Button {
                            Task { await model.refreshFAPlusStatus(force: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .disabled(model.faPlusStatusFetch == .fetching)
                        .accessibilityLabel("Refresh FA+ status")
                    }
                }
                if model.faPlusLastStatus == .active {
                    Text("Thanks for supporting Fur Affinity! ❤️")
                } else {
                    Button("Subscribe to FA+") {
                        model.learnAboutFAPlus()
                        openURL(FAURLs.plusUrl)
                    }
                }
            } header: {
                Text("Support Fur Affinity")
            } footer: {
                Text("This app doesn't display furaffinity.net's ads. An FA+ subscription is the direct way to keep the site running.")
            }

            Section("Display") {
                NavigationLink("Notifications & Badges") {
                    NotificationSettingsView()
                }
                Toggle("Animate avatars", isOn: $animateAvatars)
            }
            
            Section {
                Toggle("Advertise the app", isOn: $addMessageToSharedItems)
            } header: {
                Text("Sharing")
            } footer: {
                Text("When enabled, sharing a link adds a message in order to let the recipient know about this app.")
            }
            
            if let session = model.session {
                Section("Account") {
                    Button("Disconnect from \(session.displayUsername)", role: .destructive) {
                        logout()
                    }
                }
            }
            
            Section {
                Toggle("Send crash reports", isOn: $crashReportingEnabled)
                    .onChange(of: crashReportingEnabled) { _, enabled in
                        CrashReporting.settingChanged(enabled: enabled)
                    }
            } header: {
                Text("Advanced")
            } footer: {
                Text("Sends the app's call stack, device model, system and app version when it crashes, with no account information. Turning it back on applies from the next launch.")
            }

            Section {
                Menu {
                    Button("Last hour") { exportLogs(range: .lastHour) }
                    Button("Last 24 hours") { exportLogs(range: .last24Hours) }
                    Button("All") { exportLogs(range: .all) }
                } label: {
                    HStack {
                        Text("Export Application Logs")
                        Spacer()
                        if dumpingLogs {
                            ProgressView()
                        }
                    }
                }
                .disabled(dumpingLogs)

                Button("Clear Application Logs", role: .destructive) {
                    PersistentLogStore.shared.clear()
                }
                
                NavigationLink("Background refresh history") {
                    BackgroundRefreshHistoryView()
                }

                Button("Delete cached files (\(cachedFileSize))") {
                    cleaningCache = true
                    
                    Task {
                        await ImageCacheControl.clear()
                        updateCachedFileSize()
                        cleaningCache = false
                    }
                }
                .disabled(cleaningCache)
            } footer: {
                Text("This cache allows faster contents display. Clearing it will cause images to be downloaded again from furaffinity.net when needed.")
            }

            if buildConfiguration == .debug {
                Section("Debug") {
                    Button("Show FA+ invitation card") {
                        model.showFAPlusOverlay(.invitation)
                    }
                    Button("Show FA+ thanks card") {
                        model.showFAPlusOverlay(.thanks)
                    }
                }
            }
        }
        .onAppear {
            updateCachedFileSize()
        }
        .task {
            await model.refreshFAPlusStatus()
        }
    }
    
    private var faPlusStatusText: String {
        switch (model.faPlusStatusFetch, model.faPlusLastStatus) {
        case (.fetching, _): "Checking…"
        case (.failed, _): "Couldn't check"
        case (.idle, .active): "Active"
        case (.idle, .inactive): "Inactive"
        case (.idle, nil): "Unknown"
        }
    }

    private func exportLogs(range: LogExportRange) {
        dumpingLogs = true
        Task.detached {
            defer {
                Task { @MainActor in
                    dumpingLogs = false
                }
            }
            do {
                let fileUrl = try generateLogFile(range: range)
                await share([fileUrl])
            } catch {
                logger.error("Could not export logs: \(error)")
            }
        }
    }

    func updateCachedFileSize() {
        if let size = ImageCacheControl.formattedDiskSize() {
            cachedFileSize = size
        }
    }
    
    func logout() {
        Task { @MainActor in
            await withTaskCancellationHandler {
                do {
                    await clearLoginCookies()
                    try await Task.sleep(for: .milliseconds(100))
                    try await model.setSession(nil)
                } catch {
                    logger.error("Caught error while logging out: \(error)")
                }
            } onCancel: {
                logger.warning("logout was cancelled")
            }
        }
    }
}

struct ReleaseNotesPage: View {
    let release: Release

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ReleaseNotesView(blocks: ReleaseNotes.blocks(
                    from: release.body ?? "", for: .current, includingPreamble: true
                ))
                ReleaseDownloadLink(release: release)
            }
            .padding()
        }
        .navigationTitle(release.name)
    }
}

struct ReleaseDownloadLink: View {
    let release: Release

    var body: some View {
        if let url = URL(string: release.html_url) {
            Link(destination: url) {
                Label("Get " + release.name, systemImage: "square.and.arrow.down")
            }
        }
    }
}

#Preview {
    withAsync({ try await Model.demo }) {
        SettingsView()
            .environment($0)
    }
}
