import Foundation

public enum TokenCount {
    /// "950", "12K", "3.4M", "1.2B": one decimal below 10 of a unit, none above.
    public static func short(_ count: Int) -> String {
        let units: [(Double, String)] = [(1e9, "B"), (1e6, "M"), (1e3, "K")]
        let value = Double(max(0, count))
        // The 0.9995 threshold sends 999,700 to "1M" rather than "1000K".
        for (size, suffix) in units where value >= size * 0.9995 {
            let scaled = value / size
            let text = scaled < 9.95
                ? String(format: "%.1f", scaled).replacingOccurrences(of: ".0", with: "")
                : String(Int(scaled.rounded()))
            return text + suffix
        }
        return String(Int(value))
    }

    /// A part's share of a total: "<1%" and ">99%" so a rounded 0 or 100 never hides the rest.
    public static func share(_ part: Int, of total: Int) -> String {
        guard total > 0, part > 0 else { return "0%" }
        guard part < total else { return "100%" }
        let percent = Double(part) * 100 / Double(total)
        if percent < 1 { return "<1%" }
        if percent > 99 { return ">99%" }
        return "\(Int(percent.rounded()))%"
    }
}
