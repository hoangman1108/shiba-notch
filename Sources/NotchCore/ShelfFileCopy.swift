import Foundation

/// Copies files for the shelf so that cancelling stops in the middle of a large one.
enum ShelfFileCopy {
    /// Copies a file or a whole folder; on the same APFS disk that takes no space. Cancelling
    /// the task throws `CancellationError`. Whatever was written by then is left for the caller.
    static func copy(_ source: URL, to target: URL) throws {
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        let stopWhenCancelled: copyfile_callback_t = { _, _, _, _, _, _ in
            Task.isCancelled ? COPYFILE_QUIT : COPYFILE_CONTINUE
        }
        copyfile_state_set(
            state, UInt32(COPYFILE_STATE_STATUS_CB),
            unsafeBitCast(stopWhenCancelled, to: UnsafeRawPointer.self))
        let flags = copyfile_flags_t(COPYFILE_CLONE | COPYFILE_RECURSIVE)
        guard copyfile(source.path, target.path, state, flags) != 0 else { return }
        let code = errno
        try Task.checkCancellation()
        throw ShelfFileFailure(
            name: source.lastPathComponent, reason: String(cString: strerror(code)))
    }

    /// Renames a finished copy. A copy of a file locked in Finder is locked too, which would
    /// refuse the rename, so the lock is taken off for it.
    static func rename(_ copy: URL, to target: URL) throws {
        let flags = flags(of: copy)
        unlock(copy)
        try FileManager.default.moveItem(at: copy, to: target)
        if flags & lock != 0 { lchflags(target.path, flags) }
    }

    /// Removes a copy the app made, locked files in it included.
    static func remove(_ copy: URL) throws {
        unlock(copy)
        for path in FileManager.default.subpaths(atPath: copy.path) ?? [] {
            unlock(copy.appendingPathComponent(path))
        }
        try FileManager.default.removeItem(at: copy)
    }

    private static let lock = UInt32(UF_IMMUTABLE)

    private static func unlock(_ url: URL) {
        let flags = flags(of: url)
        if flags & lock != 0 { lchflags(url.path, flags & ~lock) }
    }

    private static func flags(of url: URL) -> UInt32 {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info.st_flags : 0
    }
}
