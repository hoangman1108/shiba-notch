import Darwin
import Foundation

/// Reads facts about other processes of the same user from the kernel.
public enum ProcessInspector {
    public enum Presence: Sendable, Equatable {
        case gone
        /// `startedAt` is nil when the kernel would not say.
        case running(startedAt: Date?)
    }

    public static func presence(of pid: Int32) -> Presence {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size {
            return .running(
                startedAt: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec)))
        }
        return errno == ESRCH ? .gone : .running(startedAt: nil)
    }

    /// Only the variables in `names`: the rest can hold secrets, so they are never decoded.
    public static func environment(of pid: Int32, names: Set<String>) -> [String: String] {
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &buffer, &size, nil, 0) == 0 else { return [:] }
        return environment(inArguments: buffer.prefix(size), names: names)
    }

    /// KERN_PROCARGS2 holds argc, the executable's path, zero padding, argc arguments, then the
    /// environment up to an empty string, each string ending in a zero.
    static func environment(
        inArguments bytes: ArraySlice<UInt8>, names: Set<String>
    ) -> [String: String] {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return [:] }
        let argumentCount = bytes.prefix(countSize).withUnsafeBytes {
            $0.loadUnaligned(as: Int32.self)
        }
        var rest = bytes.dropFirst(countSize).drop { $0 != 0 }.drop { $0 == 0 }
        func next() -> ArraySlice<UInt8> {
            let string = rest.prefix { $0 != 0 }
            rest = rest.dropFirst(string.count + 1)
            return string
        }
        for _ in 0..<max(0, argumentCount) { _ = next() }
        let wanted = names.map { (name: $0, prefix: Array("\($0)=".utf8)) }
        var found: [String: String] = [:]
        while !rest.isEmpty {
            let entry = next()
            if entry.isEmpty { break }
            guard let match = wanted.first(where: { entry.starts(with: $0.prefix) }) else {
                continue
            }
            found[match.name] = String(decoding: entry.dropFirst(match.prefix.count), as: UTF8.self)
        }
        return found
    }
}
