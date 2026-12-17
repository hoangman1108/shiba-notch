/// The menu bar icon: the shiba with its white markings cut out, or its plain silhouette, each
/// alone or knocked out of a filled tile. Stored in UserDefaults under `defaultsKey`, so
/// `defaults write dev.shiba.notch menuBarIcon silhouetteTile` switches it too.
public enum MenuBarIcon: String, Sendable, CaseIterable {
    case shiba
    case silhouette
    case shibaTile
    case silhouetteTile

    public static let defaultsKey = "menuBarIcon"

    public var showsMarkings: Bool { self == .shiba || self == .shibaTile }
    public var isTile: Bool { self == .shibaTile || self == .silhouetteTile }
}
