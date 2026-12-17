import Testing
@testable import NotchCore

struct ChangedFileOpenerTests {
    private func file(_ path: String, _ status: TurnFileStatus = .added, binary: Bool = false)
        -> TurnFileChange
    {
        TurnFileChange(
            path: path, status: status, insertions: binary ? nil : 3,
            deletions: binary ? nil : 0)
    }

    @Test(arguments: ["deploy.command", "Run.terminal", "tool", "build.sh", "Flow.workflow/x"])
    func executableTextFilesStillOpenInTheEditor(_ path: String) {
        #expect(ChangedFileOpener.availability(of: file(path), existsOnDisk: true) == .available)
    }

    @Test func deletedOrMissingFileCannotOpen() {
        let missing = ChangedFileOpener.availability(of: file("a.txt"), existsOnDisk: false)
        let deleted = ChangedFileOpener.availability(
            of: file("a.txt", .deleted), existsOnDisk: true)
        #expect(missing == .unavailable(reason: "The file is no longer on disk"))
        #expect(deleted == missing)
    }

    @Test func binaryFileCannotOpen() {
        let binary = ChangedFileOpener.availability(
            of: file("Tool.app/Contents/MacOS/Tool", binary: true), existsOnDisk: true)
        #expect(binary == .unavailable(reason: "Binary file: use Reveal in Finder"))
    }

    @Test func plainTextDefaultIsUsed() {
        #expect(ChangedFileOpener.editorBundleID(plainTextDefault: "com.microsoft.VSCode")
            == "com.microsoft.VSCode")
    }

    @Test(arguments: [nil, "com.apple.Terminal", "com.googlecode.iterm2", "com.apple.Automator"])
    func missingOrRunningDefaultFallsBackToTextEdit(_ handler: String?) {
        #expect(ChangedFileOpener.editorBundleID(plainTextDefault: handler) == "com.apple.TextEdit")
    }
}
