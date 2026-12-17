import Foundation

public enum ShortAge {
    /// Compact elapsed time for a row corner: "now", "4m", "3h", "2d".
    public static func format(since start: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(seconds / 60)m"
        case ..<86400: return "\(seconds / 3600)h"
        default: return "\(seconds / 86400)d"
        }
    }
}

public enum TimeUntil {
    /// Compact countdown: "in 45m", "in 3h 20m", "in 2d 4h"; "now" once `end` has passed.
    public static func format(from now: Date, to end: Date) -> String {
        let minutes = Int((end.timeIntervalSince(now) / 60).rounded(.up))
        switch minutes {
        case ...0: return "now"
        case ..<60: return "in \(minutes)m"
        case ..<1440:
            let rest = minutes % 60
            return rest == 0 ? "in \(minutes / 60)h" : "in \(minutes / 60)h \(rest)m"
        default:
            let hours = minutes / 60 % 24
            return hours == 0 ? "in \(minutes / 1440)d" : "in \(minutes / 1440)d \(hours)h"
        }
    }
}
