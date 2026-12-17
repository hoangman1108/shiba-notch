import NotchCore
import SwiftUI

/// Plan bars come from the desktop app's last sample; token figures from the transcripts.
struct UsageSection: View {
    let report: UsageReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "Usage")
                Spacer(minLength: 8)
                if let plan = report?.summary.plan {
                    Text("Plan as of \(UsageTime.text(plan.sampledAt))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 8)
                }
            }
            if let report {
                UsageCard(summary: report.summary)
                ForEach(report.problems, id: \.self) { ErrorBanner(text: $0) }
            } else {
                Text("Reading transcripts…")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
            }
        }
    }
}

private struct UsageCard: View {
    let summary: UsageSummary

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 10) {
                LimitBar(
                    title: "5-hour",
                    percent: percent(.fiveHour, now: now),
                    detail: fiveHourDetail(now: now))
                LimitBar(
                    title: "Week",
                    percent: percent(.sevenDay, now: now),
                    detail: limit(.sevenDay, now: now).map { "Limit reached · resets "
                        + UsageTime.text($0) })
                Theme.separator.frame(height: 1)
                figures(now: now)
                if !summary.week.byModel.isEmpty { modelLine }
            }
            .padding(8)
            .background(CardBackground())
        }
    }

    /// A limit in force reads 100 whatever the last sample said; a sample older than its own
    /// window says nothing about the window open now.
    private func percent(_ window: LimitWindow, now: Date) -> Int? {
        if limit(window, now: now) != nil { return 100 }
        guard let plan = summary.plan else { return nil }
        let age = now.timeIntervalSince(plan.sampledAt)
        switch window {
        case .fiveHour:
            return age < UsageSummary.blockLength ? plan.fiveHourPercent : nil
        case .sevenDay:
            return age < UsageSummary.weekLength ? plan.sevenDayPercent : nil
        }
    }

    /// The summary is only as fresh as the last refresh; a panel left open past a reset must
    /// not keep showing it.
    private func limit(_ window: LimitWindow, now: Date) -> Date? {
        summary.limits[window].flatMap { $0 > now ? $0 : nil }
    }

    private func openBlock(now: Date) -> UsageBlock? {
        summary.block.flatMap { $0.end > now ? $0 : nil }
    }

    private func fiveHourDetail(now: Date) -> String? {
        if let reset = limit(.fiveHour, now: now) {
            return "Limit reached · resets \(UsageTime.text(reset))"
        }
        return openBlock(now: now).map { "Window ends about \(UsageTime.text($0.end))" }
    }

    private func figures(now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            TokenFigure(label: "Today", tokens: summary.today.total)
            TokenFigure(label: "This window", tokens: openBlock(now: now)?.tokens.total)
            TokenFigure(label: "7 days", tokens: summary.week.total)
        }
    }

    private var modelLine: some View {
        Text(summary.week.byModel
            .map { "\(ModelName.short($0.model)) \(TokenCount.short($0.tokens))" }
            .joined(separator: " · "))
            .font(.system(size: 11))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .accessibilityLabel("Last 7 days by model: "
                + summary.week.byModel.map { ModelName.short($0.model) }.joined(separator: ", "))
    }
}

private struct LimitBar: View {
    let title: String
    let percent: Int?
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                Text(percent.map { "\($0)%" } ?? "—")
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
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(percent == 100 ? Theme.statusDangerText : Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([percent.map { "\($0) percent used" } ?? "not reported", detail]
            .compactMap(\.self).joined(separator: ", "))
    }

    private var fill: Color {
        switch percent ?? 0 {
        case 100...: Theme.statusDanger
        case 80...: Theme.statusWarning
        default: Theme.statusWorking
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(tokens.map { "\($0) tokens" } ?? "no open window")")
    }
}

enum UsageTime {
    /// "15:40" today, "Mon 20:00" on any other day.
    static func text(_ date: Date, now: Date = .now) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(.dateTime.hour().minute())
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
