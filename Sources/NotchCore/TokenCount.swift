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
}
