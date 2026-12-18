import Foundation

/// One hook ShibaNotch needs: which event, which matcher group, which `notch-hook.sh` mode.
public struct HookSlot: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let event: String
    public let matcher: String
    public let mode: String
    public let timeout: Int

    public init(event: String, matcher: String = "", mode: String, timeout: Int) {
        self.event = event
        self.matcher = matcher
        self.mode = mode
        self.timeout = timeout
    }

    public var description: String {
        matcher.isEmpty ? event : "\(event) (\(matcher))"
    }

    /// The hooks Claude Code needs for every view the app has: the README's install block.
    public static let claudeCode: [HookSlot] = [
        HookSlot(event: "PermissionRequest", mode: "approval", timeout: 130),
        HookSlot(event: "UserPromptSubmit", mode: "event", timeout: 5),
        HookSlot(event: "PreToolUse", mode: "event", timeout: 5),
        HookSlot(event: "PreToolUse", matcher: "AskUserQuestion", mode: "question", timeout: 130),
        HookSlot(event: "Notification", mode: "event", timeout: 5),
        HookSlot(event: "Stop", mode: "event", timeout: 5),
        HookSlot(event: "SessionEnd", mode: "event", timeout: 5),
    ]

    /// The events codex-cli 0.141 runs hooks for that the notch reads. It has no Notification,
    /// SessionEnd or AskUserQuestion, so a Codex row leaves when it goes quiet.
    public static let codex: [HookSlot] = [
        HookSlot(event: "SessionStart", mode: "event", timeout: 5),
        HookSlot(event: "PermissionRequest", mode: "approval", timeout: 130),
        HookSlot(event: "UserPromptSubmit", mode: "event", timeout: 5),
        HookSlot(event: "PreToolUse", mode: "event", timeout: 5),
        HookSlot(event: "Stop", mode: "event", timeout: 5),
    ]
}

public enum HookStatus: Equatable, Sendable {
    case notConnected
    case connected
    case partial(missing: [HookSlot])
    /// Some ShibaNotch hooks run a `notch-hook.sh` other than this app's copy.
    case outdated(paths: [String])
    case unreadable(String)

    /// True when at least one ShibaNotch hook is in the file, so Disconnect has work to do.
    public var hasOurHooks: Bool {
        switch self {
        case .connected, .partial, .outdated: true
        case .notConnected, .unreadable: false
        }
    }
}

public enum HookWriteResult: Equatable, Sendable {
    case unchanged
    case written(backup: URL?)
}

public enum HookInstallerError: Error, Equatable, LocalizedError {
    case invalidJSON(path: String, detail: String)
    case unexpectedShape(path: String, detail: String)
    case changedWhileWriting(path: String)
    case io(path: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case let .invalidJSON(path, detail):
            "\(path) is not valid JSON (\(detail)). Fix it by hand; ShibaNotch left it alone."
        case let .unexpectedShape(path, detail):
            "\(path): \(detail). ShibaNotch left the file alone."
        case let .changedWhileWriting(path):
            "\(path) changed while ShibaNotch was editing it. Try again."
        case let .io(path, detail):
            "Could not write \(path): \(detail)"
        }
    }
}

/// Adds and removes ShibaNotch's entries in an agent's hook settings file. Its own entries are
/// the commands whose program is named `notch-hook.sh`; everything else is left as it was.
/// Every write first copies the file to a timestamped backup beside it, keeps the newest
/// `maxBackups`, and replaces the file atomically. A symlinked settings file stays a symlink:
/// the new contents go to the file it points at, the backups beside the link.
public struct HookInstaller: Sendable {
    public let settingsURL: URL
    public let scriptPath: String
    public let slots: [HookSlot]
    /// Names the agent after the mode, as in `notch-hook.sh event codex`; nil for Claude Code.
    public let agent: ChatAgent?
    public let maxBackups: Int
    private let now: @Sendable () -> Date

    static let scriptName = "notch-hook.sh"

    public init(
        settingsURL: URL, scriptPath: String, slots: [HookSlot] = HookSlot.claudeCode,
        agent: ChatAgent? = nil, maxBackups: Int = 5,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.settingsURL = settingsURL
        self.scriptPath = scriptPath
        self.slots = slots
        self.agent = agent
        self.maxBackups = maxBackups
        self.now = now
    }

    /// Codex's `~/.codex/hooks.json`, which has the same shape as Claude Code's `hooks` object.
    public static func codex(hooksURL: URL, scriptPath: String) -> HookInstaller {
        HookInstaller(settingsURL: hooksURL, scriptPath: scriptPath, slots: HookSlot.codex,
                      agent: .codex)
    }

    /// The `command` string Connect writes for a mode, quoted for the shell the agent uses.
    public func command(mode: String) -> String {
        let words = [ShellWords.quote(scriptPath), mode] + (agent.map { [$0.rawValue] } ?? [])
        return words.joined(separator: " ")
    }

    public func status() -> HookStatus {
        let settings: OrderedJSON
        do {
            settings = try read().json
            var hooks = try hooksObject(in: settings)
            try rewriteOurHooks(in: &hooks) { _, _, _, hook in hook }
        } catch {
            return .unreadable(error.localizedDescription)
        }
        let found = Self.ourHooks(in: settings)
        guard !found.isEmpty else { return .notConnected }
        let oldPaths = Set(found.map(\.path)).subtracting([scriptPath])
        if !oldPaths.isEmpty { return .outdated(paths: oldPaths.sorted()) }
        let missing = slots.filter { slot in
            !found.contains { $0.event == slot.event && $0.matcher == slot.matcher
                && $0.mode == slot.mode }
        }
        return missing.isEmpty ? .connected : .partial(missing: missing)
    }

    /// Whether a ShibaNotch hook answers permission requests, whatever copy of the script it
    /// runs: every copy reaches the same socket, so an outdated or partial setup still asks
    /// the notch. A Code chat needs this, or each edit is refused with no one asked.
    public func asksTheNotchForPermission() -> Bool {
        guard let settings = try? read().json else { return false }
        return Self.ourHooks(in: settings).contains {
            $0.event == "PermissionRequest" && $0.mode == "approval"
        }
    }

    @discardableResult
    public func connect() throws(HookInstallerError) -> HookWriteResult {
        let original = try read()
        var settings = original.json
        var hooks = try hooksObject(in: settings)
        var placed = Set<HookSlot>()
        try rewriteOurHooks(in: &hooks) { event, matcher, mode, hook in
            let slot = slots.first {
                $0.event == event && $0.matcher == matcher && $0.mode == mode
            }
            guard let slot, !placed.contains(slot) else { return nil }
            placed.insert(slot)
            var updated = hook
            updated["command"] = .string(command(mode: mode))
            if updated["timeout"] != .number(String(slot.timeout)) {
                updated["timeout"] = .number(String(slot.timeout))
            }
            return updated
        }
        for slot in slots where !placed.contains(slot) {
            try append(slot, to: &hooks)
        }
        settings["hooks"] = hooks
        return try write(settings, replacing: original)
    }

    @discardableResult
    public func disconnect() throws(HookInstallerError) -> HookWriteResult {
        let original = try read()
        var settings = original.json
        guard let existing = settings["hooks"] else { return .unchanged }
        var hooks = try hooksObject(in: settings)
        try rewriteOurHooks(in: &hooks) { _, _, _, _ in nil }
        if case .object(let members) = hooks, members.isEmpty, existing != hooks {
            settings["hooks"] = nil
        } else {
            settings["hooks"] = hooks
        }
        return try write(settings, replacing: original)
    }

    /// Backups of the settings file, oldest first.
    public func backups() -> [URL] {
        let folder = settingsURL.deletingLastPathComponent()
        let prefix = backupPrefix
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) }.sorted()
            .map { folder.appendingPathComponent($0) }
    }

    private var backupPrefix: String { settingsURL.lastPathComponent + ".shibanotch-backup-" }

    private var targetURL: URL { settingsURL.resolvingSymlinksInPath() }

    private var displayPath: String {
        settingsURL.path.replacingOccurrences(
            of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }
}

private struct Snapshot {
    let data: Data?
    let json: OrderedJSON
}

private struct FoundHook {
    let event: String
    let matcher: String
    let mode: String
    let path: String
}

extension HookInstaller {
    private func read() throws(HookInstallerError) -> Snapshot {
        let url = targetURL
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(
            atPath: settingsURL.path)) != nil
        if isLink, !FileManager.default.fileExists(atPath: url.path) {
            throw .unexpectedShape(
                path: displayPath, detail: "it is a symlink to a file that does not exist")
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return Snapshot(data: nil, json: .object([]))
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw .io(path: displayPath, detail: error.localizedDescription)
        }
        if String(decoding: data, as: UTF8.self).allSatisfy(\.isWhitespace) {
            return Snapshot(data: data, json: .object([]))
        }
        let json: OrderedJSON
        do {
            json = try OrderedJSON.parse(data)
        } catch {
            throw .invalidJSON(path: displayPath, detail: error.description)
        }
        guard case .object(let members) = json else {
            throw .unexpectedShape(path: displayPath, detail: "the top level is not an object")
        }
        guard members.count(where: { $0.key == "hooks" }) <= 1 else {
            throw .unexpectedShape(path: displayPath, detail: "\"hooks\" appears more than once")
        }
        return Snapshot(data: data, json: json)
    }

    private func hooksObject(in settings: OrderedJSON) throws(HookInstallerError) -> OrderedJSON {
        let hooks = settings["hooks"] ?? .object([])
        guard hooks.isObject else {
            throw .unexpectedShape(path: displayPath, detail: "\"hooks\" is not an object")
        }
        return hooks
    }

    /// Calls `transform` for each of our hooks; it returns the hook to keep or nil to drop it.
    /// A matcher group or event emptied by a drop goes too; ones that were empty already stay.
    private func rewriteOurHooks(
        in hooks: inout OrderedJSON,
        transform: (_ event: String, _ matcher: String, _ mode: String, OrderedJSON) -> OrderedJSON?
    ) throws(HookInstallerError) {
        guard case .object(let events) = hooks else { return }
        var kept: [OrderedJSON.Member] = []
        for var member in events {
            guard case .array(let groups) = member.value else {
                if Self.ourHooks(inEvent: member).isEmpty && !slots.contains(where: {
                    $0.event == member.key
                }) {
                    kept.append(member)
                    continue
                }
                throw .unexpectedShape(
                    path: displayPath, detail: "hooks.\(member.key) is not an array")
            }
            let newGroups = groups.compactMap { group in
                Self.rewriteGroup(group, event: member.key, transform: transform)
            }
            if newGroups.isEmpty, !groups.isEmpty { continue }
            member.value = .array(newGroups)
            kept.append(member)
        }
        hooks = .object(kept)
    }

    private static func rewriteGroup(
        _ group: OrderedJSON, event: String,
        transform: (String, String, String, OrderedJSON) -> OrderedJSON?
    ) -> OrderedJSON? {
        guard let inner = group["hooks"]?.arrayValue else { return group }
        let matcher = group["matcher"]?.stringValue ?? ""
        var dropped = false
        var newInner: [OrderedJSON] = []
        for hook in inner {
            guard let mode = ourMode(of: hook) else {
                newInner.append(hook)
                continue
            }
            if let kept = transform(event, matcher, mode, hook) {
                newInner.append(kept)
            } else {
                dropped = true
            }
        }
        if dropped, newInner.isEmpty { return nil }
        var updated = group
        updated["hooks"] = .array(newInner)
        return updated
    }

    private func append(_ slot: HookSlot, to hooks: inout OrderedJSON) throws(HookInstallerError) {
        let group = OrderedJSON.object([
            .init("matcher", .string(slot.matcher)),
            .init("hooks", .array([.object([
                .init("type", .string("command")),
                .init("command", .string(command(mode: slot.mode))),
                .init("timeout", .number(String(slot.timeout))),
            ])])),
        ])
        guard let existing = hooks[slot.event] else {
            hooks[slot.event] = .array([group])
            return
        }
        guard var groups = existing.arrayValue else {
            throw .unexpectedShape(path: displayPath, detail: "hooks.\(slot.event) is not an array")
        }
        groups.append(group)
        hooks[slot.event] = .array(groups)
    }

    /// The mode argument when `hook` runs a `notch-hook.sh`, from any folder.
    static func ourMode(of hook: OrderedJSON) -> String? {
        guard let command = hook["command"]?.stringValue else { return nil }
        let words = ShellWords.split(command)
        guard let program = words.first,
              (program as NSString).lastPathComponent == scriptName
        else { return nil }
        return words.count > 1 ? words[1] : ""
    }

    private static func ourHooks(in settings: OrderedJSON) -> [FoundHook] {
        guard case .object(let events) = settings["hooks"] else { return [] }
        return events.flatMap(ourHooks(inEvent:))
    }

    private static func ourHooks(inEvent member: OrderedJSON.Member) -> [FoundHook] {
        var found: [FoundHook] = []
        for group in member.value.arrayValue ?? [] {
            let matcher = group["matcher"]?.stringValue ?? ""
            for hook in group["hooks"]?.arrayValue ?? [] {
                guard let mode = ourMode(of: hook),
                      let command = hook["command"]?.stringValue,
                      let path = ShellWords.split(command).first
                else { continue }
                found.append(FoundHook(event: member.key, matcher: matcher, mode: mode, path: path))
            }
        }
        return found
    }
}

extension HookInstaller {
    private func write(
        _ settings: OrderedJSON, replacing original: Snapshot
    ) throws(HookInstallerError) -> HookWriteResult {
        let indent = original.data.map(OrderedJSON.detectIndent(in:)) ?? "  "
        var text = settings.formatted(indent: indent)
        if original.data.map({ $0.last == 0x0A }) ?? true { text += "\n" }
        let data = Data(text.utf8)
        if data == original.data || (original.data == nil && settings == .object([])) {
            return .unchanged
        }
        do {
            let backup = try original.data.map(makeBackup(of:))
            try replaceAtomically(with: data, expecting: original.data)
            if let backup { try pruneBackups(keeping: backup) }
            return .written(backup: backup)
        } catch let error as HookInstallerError {
            throw error
        } catch {
            throw .io(path: displayPath, detail: error.localizedDescription)
        }
    }

    /// Saves exactly the bytes that were parsed, so the backup is what Connect changed.
    private func makeBackup(of data: Data) throws -> URL {
        let folder = settingsURL.deletingLastPathComponent()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let stamp = formatter.string(from: now())
        var url = folder.appendingPathComponent(backupPrefix + stamp)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(backupPrefix)\(stamp)-\(counter)")
            counter += 1
        }
        let permissions = (try? FileManager.default.attributesOfItem(atPath: targetURL.path))?[
            .posixPermissions] ?? 0o600
        guard FileManager.default.createFile(
            atPath: url.path, contents: data, attributes: [.posixPermissions: permissions])
        else {
            throw HookInstallerError.io(path: displayPath, detail: "could not write \(url.path)")
        }
        return url
    }

    /// Runs after the write lands, so failed attempts never push out older backups, and never
    /// removes `newest` even if a clock change sorted it first.
    private func pruneBackups(keeping newest: URL) throws {
        let others = backups().filter { $0.lastPathComponent != newest.lastPathComponent }
        for old in others.dropLast(maxBackups - 1) {
            try FileManager.default.removeItem(at: old)
        }
    }

    /// Writes a temp file beside the real one and renames it over, so a reader never sees half
    /// a file. Bails out if the file changed since it was read; a write landing between that
    /// check and the rename can still be lost, as nothing both programs honor locks the file.
    private func replaceAtomically(with data: Data, expecting original: Data?) throws {
        let target = targetURL
        let folder = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temp = folder.appendingPathComponent(
            ".\(target.lastPathComponent).\(UUID().uuidString)")
        let permissions = (try? FileManager.default.attributesOfItem(atPath: target.path))?[
            .posixPermissions] ?? 0o600
        guard FileManager.default.createFile(
            atPath: temp.path, contents: data, attributes: [.posixPermissions: permissions])
        else {
            throw HookInstallerError.io(path: displayPath, detail: "could not create a temp file")
        }
        do {
            let current = FileManager.default.contents(atPath: target.path)
            guard current == original else {
                throw HookInstallerError.changedWhileWriting(path: displayPath)
            }
            guard rename(temp.path, target.path) == 0 else {
                throw HookInstallerError.io(
                    path: displayPath, detail: String(cString: strerror(errno)))
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }
}

/// Splits and quotes command lines the way `sh` reads them, enough for hook commands.
enum ShellWords {
    static func quote(_ word: String) -> String {
        let safe = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+@%:,")
        if !word.isEmpty, word.unicodeScalars.allSatisfy(safe.contains) { return word }
        return "'" + word.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    static func split(_ line: String) -> [String] {
        var words: [String] = []
        var current: String?
        var quote: Character?
        var escaped = false
        for character in line {
            if escaped {
                current = (current ?? "") + String(character)
                escaped = false
            } else if character == "\\", quote != "'" {
                escaped = true
            } else if let open = quote {
                if character == open {
                    quote = nil
                } else {
                    current = (current ?? "") + String(character)
                }
            } else if character == "'" || character == "\"" {
                quote = character
                current = current ?? ""
            } else if character == " " || character == "\t" {
                if let word = current { words.append(word) }
                current = nil
            } else {
                current = (current ?? "") + String(character)
            }
        }
        if let word = current { words.append(word) }
        return words
    }
}
