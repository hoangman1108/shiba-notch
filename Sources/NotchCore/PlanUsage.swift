import Foundation

/// The plan percentages the Claude desktop app last recorded.
public struct PlanUsage: Sendable, Equatable {
    public let sampledAt: Date
    /// Nil when the app recorded no 5-hour window, which it does when none is open.
    public let fiveHourPercent: Int?
    public let sevenDayPercent: Int?

    public init(sampledAt: Date, fiveHourPercent: Int?, sevenDayPercent: Int?) {
        self.sampledAt = sampledAt
        self.fiveHourPercent = fiveHourPercent
        self.sevenDayPercent = sevenDayPercent
    }
}

/// Reads `plan-usage-history.json`, an undocumented file the Claude desktop app writes while it
/// runs: `{version, samples: [{t: epoch ms, org, u: {fh?, sd?}}]}`. `fh` and `sd` were matched
/// against the transcripts' five_hour and seven_day rejections, which land on 100.
public enum PlanUsageFile {
    public static let supportedVersion = 2

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
    }

    public enum ReadError: Error, Equatable, CustomStringConvertible {
        case unsupportedVersion(Int?)
        case malformed

        public var description: String {
            switch self {
            case let .unsupportedVersion(version):
                "plan usage file version \(version.map(String.init) ?? "missing") is not supported"
            case .malformed: "plan usage file could not be read"
            }
        }
    }

    /// The newest sample. Samples of other orgs (an earlier account) are ignored by taking the
    /// newest sample whole, never mixing its fields with an older one.
    public static func latest(from data: Data) throws(ReadError) -> PlanUsage? {
        let file: RawFile
        do {
            file = try JSONDecoder().decode(RawFile.self, from: data)
        } catch {
            throw .malformed
        }
        guard file.version == supportedVersion else { throw .unsupportedVersion(file.version) }
        guard let newest = file.samples?.max(by: { $0.t < $1.t }) else { return nil }
        return PlanUsage(
            sampledAt: Date(timeIntervalSince1970: newest.t / 1000),
            fiveHourPercent: newest.u?.fh,
            sevenDayPercent: newest.u?.sd)
    }
}

private struct RawFile: Decodable {
    let version: Int?
    let samples: [RawSample]?
}

private struct RawSample: Decodable {
    let t: Double
    let u: RawPercents?
}

private struct RawPercents: Decodable {
    let fh: Int?
    let sd: Int?
}
