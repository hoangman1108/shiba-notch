import Foundation
import Testing
@testable import NotchCore

@Suite struct PatchPreviewTests {
    private let modified = """
        diff --git a/Sources/App.swift b/Sources/App.swift
        index 1111111..2222222 100644
        --- a/Sources/App.swift
        +++ b/Sources/App.swift
        @@ -1,3 +1,3 @@ struct App {
         let a = 1
        -let b = 2
        +let b = 3
        --- not a header inside a hunk
        \\ No newline at end of file

        """

    @Test func dropsFileHeaderAndClassifiesHunkLines() {
        let preview = PatchPreview.parse(modified, limit: 100)
        #expect(preview.lines.map(\.kind) == [.hunk, .context, .removed, .added, .removed, .note])
        #expect(preview.lines.first?.text == "@@ -1,3 +1,3 @@ struct App {")
        #expect(preview.lines.map(\.id) == Array(0..<6))
        #expect(preview.hiddenLineCount == 0)
    }

    @Test func patchWithoutHunksKeepsHeaderAsNotes() {
        let binary = """
            diff --git a/logo.png b/logo.png
            index 1111111..2222222 100644
            Binary files a/logo.png and b/logo.png differ

            """
        let preview = PatchPreview.parse(binary, limit: 100)
        #expect(preview.lines.count == 3)
        #expect(preview.lines.allSatisfy { $0.kind == .note })
    }

    @Test func capsLinesAndCountsTheRest() {
        let hunk = "@@ -0,0 +1,10 @@\n" + (1...10).map { "+line \($0)" }.joined(separator: "\n")
        let preview = PatchPreview.parse(hunk, limit: 4)
        #expect(preview.lines.count == 4)
        #expect(preview.hiddenLineCount == 7)
        #expect(preview.lines.last?.text == "+line 3")
    }

    @Test func emptyPatchHasNoLines() {
        let preview = PatchPreview.parse("", limit: 100)
        #expect(preview.lines.isEmpty)
        #expect(preview.hiddenLineCount == 0)
    }

    @Test(arguments: [
        ("Sources/NotchCore/TurnDiff.swift", "Sources/NotchCore/", "TurnDiff.swift"),
        ("README.md", "", "README.md"),
        ("a/b/", "a/b/", ""),
        ("/root.txt", "/", "root.txt"),
    ])
    func splitsFolderFromName(path: String, folder: String, name: String) {
        let split = ChangedPath(path)
        #expect(split.folder == folder)
        #expect(split.name == name)
        #expect(split.folder + split.name == path)
    }
}
