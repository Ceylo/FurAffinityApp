//
//  BackgroundRefreshHistoryView.swift
//  FurAffinity
//
//  Created by Ceylo on 14/11/2026.
//

import Defaults
import SwiftUI

struct BackgroundRefreshHistoryView: View {
    // Not private: skipstone can't bridge a private @State/@Environment.
    @State var records = Defaults[.backgroundRefreshHistory]
    @State var now = Date()

    var body: some View {
        BackgroundRefreshHistoryList(records: records, now: now)
            .navigationTitle("Background refreshes")
            .task {
                for await _ in Defaults.updates([.backgroundRefreshHistory]) {
                    records = Defaults[.backgroundRefreshHistory]
                    now = Date()
                }
            }
    }
}

struct BackgroundRefreshHistoryList: View {
    var records: [BackgroundRefreshRecord]
    var now: Date

    private var days: [(day: Date, records: [BackgroundRefreshRecord])] {
        let recent = BackgroundRefreshHistory.recent(records, now: now).sorted { $0.start > $1.start }
        let calendar = Calendar.current
        var days: [(day: Date, records: [BackgroundRefreshRecord])] = []
        for record in recent {
            let day = calendar.startOfDay(for: record.start)
            if days.last?.day == day {
                days[days.count - 1].records.append(record)
            } else {
                days.append((day, [record]))
            }
        }
        return days
    }

    var body: some View {
        let days = days
        if days.isEmpty {
            ContentUnavailableView(
                "No background refresh",
                systemImage: "arrow.clockwise",
                description: Text("None ran in the last 7 days. The system decides when the app may refresh in the background.")
            )
        } else {
            List {
                ForEach(days, id: \.day) { day in
                    Section(Self.dayFormatter.string(from: day.day)) {
                        ForEach(day.records) { record in
                            BackgroundRefreshRow(record: record)
                        }
                    }
                }
            }
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}

struct BackgroundRefreshRow: View {
    var record: BackgroundRefreshRecord

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        let time = Self.timeFormatter.string(from: record.start)
        let seconds = Int(record.end.timeIntervalSince(record.start).rounded())
        let summary = "\(time) · \(seconds) s"
        return detail.map { "\(summary) · \($0)" } ?? summary
    }

    private var title: String {
        switch record.outcome {
        case .fetched(let content):
            content.total == 0 ? "No new content" : "\(content.total) new: \(Self.describe(content))"
        case .cloudflareChallenge: "CloudFlare check not passed"
        case .unreachable: "FurAffinity unreachable"
        case .network: "Network problem"
        case .serverError: "FurAffinity server error"
        case .stoppedBySystem: "Stopped by the system"
        case .interruptedByAppOpen: "Interrupted: the app was opened"
        case .notDue(let next): "Skipped: next refresh due \(Self.describe(next, after: record.start))"
        case .skipped(let reason):
            switch reason {
            case .notificationsOff: "Skipped: notifications are off"
            case .loggedOut: "Skipped: logged out"
            case .appInForeground: "Skipped: the app was open"
            case .alreadyRunning: "Skipped: another refresh was running"
            }
        case .failed: "Failed"
        }
    }

    private var detail: String? {
        switch record.outcome {
        case .unreachable(let message), .network(let message), .serverError(let message), .failed(let message): message
        default: nil
        }
    }

    private var color: Color {
        switch record.outcome {
        case .fetched(let content): content.total == 0 ? .gray : .green
        case .skipped, .notDue: .gray
        case .cloudflareChallenge, .stoppedBySystem, .interruptedByAppOpen: .orange
        case .unreachable, .network, .serverError, .failed: .red
        }
    }

    private static func describe(_ content: BackgroundRefreshOutcome.NewContent) -> String {
        content.counts
            .filter { $0.count > 0 }
            .map { "\($0.count) \($0.count == 1 ? $0.one : $0.many)" }
            .joined(separator: ", ")
    }

    private static func describe(_ next: Date, after start: Date) -> String {
        let time = timeFormatter.string(from: next)
        if Calendar.current.isDate(next, inSameDayAs: start) {
            return "at \(time)"
        }
        return "\(dayFormatter.string(from: next)) at \(time)"
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
}

#Preview {
    let now = Date()
    NavigationStack {
        BackgroundRefreshHistoryList(records: [
            BackgroundRefreshRecord(start: now - 600, end: now - 594, outcome: .fetched(.init(submissions: 2, notes: 1))),
            BackgroundRefreshRecord(start: now - 4_000, end: now - 3_996, outcome: .fetched(.init())),
            BackgroundRefreshRecord(start: now - 9_000, end: now - 8_979, outcome: .cloudflareChallenge),
            BackgroundRefreshRecord(start: now - 20_000, end: now - 19_998, outcome: .unreachable("The Internet connection appears to be offline.")),
            BackgroundRefreshRecord(start: now - 30_000, end: now - 29_940, outcome: .network("The request timed out.")),
            BackgroundRefreshRecord(start: now - 90_000, end: now - 90_000, outcome: .notDue(next: now - 86_000)),
            BackgroundRefreshRecord(start: now - 100_000, end: now - 99_970, outcome: .stoppedBySystem),
        ], now: now)
        .navigationTitle("Background refreshes")
    }
}

#Preview("Empty") {
    NavigationStack {
        BackgroundRefreshHistoryList(records: [], now: Date())
    }
}
