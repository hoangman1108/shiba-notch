import Foundation

/// What can be done with the files on a shelf besides dragging them out.
public enum ShelfAction: CaseIterable, Sendable {
    case share
    case airDrop
    case zip
    case moveToFolder
    case copyToFolder

    public var title: String {
        switch self {
        case .share: "Share…"
        case .airDrop: "AirDrop"
        case .zip: "Zip"
        case .moveToFolder: "Move to Folder…"
        case .copyToFolder: "Copy to Folder…"
        }
    }

    public var symbol: String {
        switch self {
        case .share: "square.and.arrow.up"
        case .airDrop: "dot.radiowaves.left.and.right"
        case .zip: "zipper.page"
        case .moveToFolder: "arrow.forward.folder"
        case .copyToFolder: "plus.square.on.square"
        }
    }
}

/// One file an action could not handle, and why.
public struct ShelfFileFailure: Error, Equatable, Sendable {
    public let name: String
    public let reason: String

    public init(name: String, reason: String) {
        self.name = name
        self.reason = reason
    }

    init(_ file: URL, _ error: any Error) {
        self.init(name: file.lastPathComponent, reason: error.localizedDescription)
    }
}

/// Finds a name for a file when the one it has is taken.
public enum ShelfFileName {
    /// Two digits at most count as a number to raise, so "Photo 2024.png" becomes
    /// "Photo 2024 2.png" rather than "Photo 2025.png".
    private static let highestCounter = 99

    /// `name` itself, or the first of "a 2.png", "a 3.png" and so on that is free.
    public static func free(_ name: String, isTaken: (String) -> Bool) -> String {
        var candidate = name
        while isTaken(candidate) { candidate = next(after: candidate) }
        return candidate
    }

    static func next(after name: String) -> String {
        let (stem, suffix) = split(name)
        if let space = stem.lastIndex(of: " "), space != stem.startIndex,
           let number = Int(stem[stem.index(after: space)...]),
           (2...highestCounter).contains(number) {
            return "\(stem[..<space]) \(number + 1)\(suffix)"
        }
        return "\(stem) 2\(suffix)"
    }

    /// Cuts `name` where its number goes: "a.png" into "a" and ".png". Put back together, the
    /// two parts are always `name`. An extension has a letter in it, so "v1.2" has none, and
    /// "a.tar.gz" keeps both of its own.
    static func split(_ name: String) -> (stem: String, suffix: String) {
        let last = (name as NSString).pathExtension
        guard last.contains(where: \.isLetter) else { return (name, "") }
        let stem = String(name.dropLast(last.count + 1))
        let isTar = stem.lowercased().hasSuffix(".tar") && stem.count > ".tar".count
        let cut = isTar ? stem.count - ".tar".count : stem.count
        return (String(name.prefix(cut)), String(name.dropFirst(cut)))
    }
}
