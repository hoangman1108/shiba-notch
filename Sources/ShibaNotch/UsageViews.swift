import NotchCore
import SwiftUI

/// The Usage tab. Plan meters come from the desktop app's last sample; token figures from the
/// transcripts. Groups are set apart by space, matching the 24pt between Now's sections.
struct UsageSection: View {
    let report: UsageReport?

    var body: some View {
        if let report {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                UsageGroups(summary: report.summary, now: context.date)
            }
            ForEach(report.problems, id: \.self) { ErrorBanner(text: $0) }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeader(title: "Usage")
                Text("Reading transcripts…")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
            }
        }
    }
}

private struct UsageGroups: View {
    let summary: UsageSummary
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            group("Plan limits", trailing: summary.plan.map {
                "as of \(UsageTime.clock($0.sampledAt, now: now))"
            }) {
                VStack(alignment: .leading, spacing: 12) {
                    LimitMeter(title: "5-hour", percent: percent(.fiveHour),
                               reset: limit(.fiveHour), now: now)
                    LimitMeter(title: "Week", percent: percent(.sevenDay),
                               reset: limit(.sevenDay), now: now)
                }
            }
            group("Tokens", trailing: nil) { figures }
            if !summary.week.byModel.isEmpty {
                group("By model", trailing: "last 7 days") { modelRows }
            }
        }
    }

    private func group(
        _ title: String, trailing: String?, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: title)
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 8)
                }
            }
            content()
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CardBackground())
        }
    }

    /// The summary is only as fresh as the last refresh; a panel left open past a reset must
    /// not keep showing it.
    private func limit(_ window: LimitWindow) -> Date? {
        summary.limits[window].flatMap { $0 > now ? $0 : nil }
    }

    private var openBlock: UsageBlock? {
        summary.block.flatMap { $0.end > now ? $0 : nil }
    }

    /// A limit in force reads 100 whatever the last sample said; a sample older than its own
    /// window says nothing about the window open now.
    private func percent(_ window: LimitWindow) -> Int? {
        if limit(window) != nil { return 100 }
        guard let plan = summary.plan else { return nil }
        let age = now.timeIntervalSince(plan.sampledAt)
        switch window {
        case .fiveHour:
            return age < UsageSummary.blockLength ? plan.fiveHourPercent : nil
        case .sevenDay:
            return age < UsageSummary.weekLength ? plan.sevenDayPercent : nil
        }
    }

    private var figures: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            TokenFigure(label: "Today", tokens: summary.today.total)
            TokenFigure(
                label: openBlock.map { "Since \(UsageTime.clock($0.start, now: now))" }
                    ?? "This window",
                tokens: openBlock?.tokens.total)
            TokenFigure(label: "7 days", tokens: summary.week.total)
        }
    }

    private var modelRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(summary.week.byModel, id: \.model) { row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ModelName.short(row.model))
                        .font(.caption)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(TokenCount.short(row.tokens))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                    Text(share(row.tokens))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                        .frame(minWidth: 32, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func share(_ tokens: Int) -> String {
        guard summary.week.total > 0 else { return "" }
        let percent = Double(tokens) * 100 / Double(summary.week.total)
        return percent < 1 ? "<1%" : "\(Int(percent.rounded()))%"
    }
}

private struct LimitMeter: View {
    let title: String
    let percent: Int?
    let reset: Date?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                Text(percent.map { "\($0)%" } ?? "Not reported")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(percent == nil ? Theme.textTertiary : Theme.textPrimary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.progressTrack)
                    Capsule()
                        .fill(fill)
                        .frame(width: proxy.size.width * CGFloat(min(percent ?? 0, 100)) / 100)
                }
            }
            .frame(height: 6)
            if let resetText {
                Label(resetText, systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.statusDangerText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) limit")
        .accessibilityValue([percent.map { "\($0) percent used" } ?? "not reported", resetText]
            .compactMap(\.self).joined(separator: ", "))
    }

    private var resetText: String? {
        reset.map {
            "Limit reached · resets \(UsageTime.clock($0, now: now)), "
                + TimeUntil.format(from: now, to: $0)
        }
    }

    private var fill: Color {
        switch percent ?? 0 {
        case 100...: Theme.meterFull
        case 80...: Theme.meterHigh
        default: Theme.meterNormal
        }
    }
}

private struct TokenFigure: View {
    let label: String
    let tokens: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tokens.map(TokenCount.short) ?? "—")
                .font(.system(size: 20, weight: .semibold).monospacedDigit())
                .foregroundStyle(tokens == nil ? Theme.textTertiary : Theme.textPrimary)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(tokens.map { "\($0) tokens" } ?? "no open window")")
    }
}

enum UsageTime {
    /// "00:00" within the next or last 24 hours, "Mon 20:00" further out, so a reset three
    /// hours away never reads like tomorrow's date.
    static func clock(_ date: Date, now: Date) -> String {
        abs(date.timeIntervalSince(now)) < 86400
            ? date.formatted(.dateTime.hour().minute())
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
