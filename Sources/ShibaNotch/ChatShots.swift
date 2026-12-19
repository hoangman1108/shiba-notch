#if DEBUG
    import AppKit
    import NotchCore
    import SwiftUI

    /// Renders the Chat tab's states from made-up chats into `<dir>`, for review. Chats are saved
    /// to `<dir>/store-<scene>` and no CLI is launched, so the user's real chats are never read
    /// into a shot or written.
    @MainActor
    enum ChatShots {
        static let flag = "--chat-shots"

        static func run(outputDirectory: URL) {
            do {
                try FileManager.default.createDirectory(
                    at: outputDirectory, withIntermediateDirectories: true)
                for scene in ChatShotScene.allCases {
                    let url = outputDirectory.appendingPathComponent("chat-\(scene.rawValue).png")
                    let view = try scene.view(storeIn: outputDirectory)
                    try ReadmeShots.capture(view, size: scene.canvasSize).write(to: url)
                    print("wrote \(url.path)")
                }
            } catch {
                FileHandle.standardError.write(Data("chat-shots failed: \(error)\n".utf8))
                exit(1)
            }
        }
    }

    @MainActor
    enum ChatShotScene: String, CaseIterable {
        case empty
        case list
        case streaming
        case finished
        case error
        case attached
        case ask
        case code
        case desktop

        var canvasSize: CGSize {
            switch self {
            case .empty: CGSize(width: 960, height: 400)
            case .list: CGSize(width: 960, height: 430)
            case .streaming, .finished, .error: CGSize(width: 960, height: 470)
            case .attached: CGSize(width: 960, height: 520)
            case .ask: CGSize(width: 960, height: 520)
            case .code: CGSize(width: 960, height: 520)
            case .desktop: CGSize(width: 960, height: 520)
            }
        }

        func view(storeIn folder: URL, size: CGSize? = nil) throws -> some View {
            let now = Date()
            let store = ChatStore(directory: folder.appendingPathComponent("store-\(rawValue)"))
            let fixtures = ChatShotFixtures(now: now)
            let chats: [Chat] =
                switch self {
                case .empty: []
                case .list: [fixtures.finished, fixtures.codexFailed, fixtures.older]
                case .streaming: [fixtures.streaming]
                case .finished: [fixtures.finished]
                case .error: [fixtures.codexFailed]
                case .attached: [fixtures.attached]
                case .ask: [fixtures.asked, fixtures.finished, fixtures.older]
                case .code: [fixtures.coding]
                case .desktop: [fixtures.movedToDesktop]
                }
            for chat in chats { try store.save(chat) }

            let model = AppModel()
            model.chat = ChatRunner(
                configuration: ChatRunner.Configuration(
                    store: store, workspace: folder.appendingPathComponent("workspace-\(rawValue)"),
                    environment: [:], resolveExecutable: { _ in nil }))
            model.panelTab = .chat
            let showsList: Set<ChatShotScene> = [.empty, .list, .ask]
            model.selectedChatID = showsList.contains(self) ? nil : chats.first?.id
            if self == .ask {
                model.chatMode = .ask
                model.chatProjects = ChatShotFixtures.projects.map {
                    ChatProject(path: $0, lastUsed: now)
                }
                model.chatProject = model.chatProjects.first?.url
            }
            if self == .code, let chat = chats.first {
                model.stagedChatActivities[chat.id] = ChatActivity(
                    text: "The retry delay doubles after each failure. I'll cap it at 30 s "
                        + "and add a test for the cap.",
                    tool: "Edit", awaitingApproval: "Edit")
                model.chatDrafts[chat.id] = ""
                model.stage(
                    StagedState(approvals: [fixtures.edit(sessionID: chat.sessionID ?? "")]),
                    now: now)
            }
            if self == .streaming, let id = chats.first?.id {
                model.stagedChatActivities[id] = fixtures.streamingActivity
                model.chatDrafts[id] = ""
            }
            if self == .attached, let id = chats.first?.id {
                let draft = [
                    fixtures.file(.image, "test-run.png", 52_000),
                    fixtures.file(.text, "Package.swift", 1_204),
                ]
                try ShotImages.write(
                    for: draft + (chats.first?.messages.flatMap { $0.attachments ?? [] } ?? []),
                    into: model.chat.attachmentStore)
                model.chatDraftAttachments[id] = draft
                model.chatDrafts[id] = "And this one?"
            }
            let layout = NotchLayout()
            layout.mode = .expanded
            return ShotBackdrop(size: size ?? canvasSize) {
                NotchRootView(
                    model: model, layout: layout, onCollapse: {},
                    onOpenApprovals: {}, onOpenSessions: {},
                    onShowChanges: { _ in }
                )
                .frame(
                    width: layout.geometry.panelFrame().width,
                    height: layout.geometry.panelFrame().height)
            }
        }
    }

    /// Made-up pictures for the image attachments of a scene: a terminal-like panel with a few
    /// lines, so a thumbnail reads as a screenshot. Text files get placeholder text.
    @MainActor private enum ShotImages {
        static func write(
            for attachments: [ChatAttachment], into store: ChatAttachmentStore
        ) throws {
            try FileManager.default.createDirectory(
                at: store.directory, withIntermediateDirectories: true)
            for (index, attachment) in attachments.enumerated() {
                let url = store.url(for: attachment)
                guard attachment.kind == .image else {
                    try Data("placeholder\n".utf8).write(to: url)
                    continue
                }
                try png(accent: index.isMultiple(of: 2) ? .systemRed : .systemGreen)
                    .write(to: url)
                ChatThumbnails.warm(attachment, from: store)
            }
        }

        private static func png(accent: NSColor) throws -> Data {
            let size = NSSize(width: 480, height: 300)
            let image = NSImage(size: size, flipped: true) { rect in
                NSColor(white: 0.1, alpha: 1).setFill()
                rect.fill()
                for (row, width) in [0.72, 0.55, 0.81, 0.4, 0.66, 0.3].enumerated() {
                    let color = row == 3 ? accent : NSColor(white: 0.75, alpha: 1)
                    color.setFill()
                    NSBezierPath(
                        roundedRect: NSRect(
                            x: 28, y: 36 + Double(row) * 38, width: (size.width - 56) * width,
                            height: 14),
                        xRadius: 4, yRadius: 4
                    ).fill()
                }
                return true
            }
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                let data = bitmap.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
    }

    /// Made-up chats about general programming; nothing from a real session.
    private struct ChatShotFixtures {
        let now: Date

        private func chat(
            _ agent: ChatAgent, model: String?, minutesAgo: Double, _ messages: [ChatMessage]
        ) -> Chat {
            var chat = Chat(
                agent: agent, model: model, createdAt: now.addingTimeInterval(-minutesAgo * 60))
            chat.messages = messages
            chat.sessionStarted = true
            chat.updatedAt = messages.last?.at ?? chat.createdAt
            return chat
        }

        private func user(_ text: String, minutesAgo: Double) -> ChatMessage {
            ChatMessage(role: .user, text: text, at: now.addingTimeInterval(-minutesAgo * 60))
        }

        private func answer(_ text: String, minutesAgo: Double) -> ChatMessage {
            ChatMessage(role: .assistant, text: text, at: now.addingTimeInterval(-minutesAgo * 60))
        }

        static let projects = ["/Users/you/code/webapp", "/Users/you/code/api"]

        var asked: Chat {
            var chat = Chat(
                agent: .claude, model: "sonnet", mode: .ask,
                project: URL(fileURLWithPath: Self.projects[0]),
                createdAt: now.addingTimeInterval(-60))
            chat.messages = [
                user("Where do we set the session cookie's lifetime?", minutesAgo: 1),
                answer(
                    "In `server/session.ts`: `maxAge` is 14 days, read from "
                        + "`SESSION_DAYS` in `config/env.ts`.",
                    minutesAgo: 0.5),
            ]
            chat.sessionStarted = true
            chat.updatedAt = now.addingTimeInterval(-30)
            return chat
        }

        var coding: Chat {
            var chat = Chat(
                agent: .claude, model: nil, mode: .code,
                project: URL(fileURLWithPath: Self.projects[1]),
                createdAt: now.addingTimeInterval(-120))
            chat.messages = [user("Cap the retry backoff at 30 seconds", minutesAgo: 1)]
            chat.sessionStarted = true
            chat.updatedAt = now.addingTimeInterval(-60)
            return chat
        }

        func edit(sessionID: String) -> PendingApproval {
            let input: JSONValue = .object([
                "file_path": .string(Self.projects[1] + "/src/retry.ts"),
                "old_string": .string("delay * 2"),
                "new_string": .string("Math.min(delay * 2, 30_000)"),
            ])
            return PendingApproval(
                id: UUID(), sessionId: sessionID, cwd: Self.projects[1], toolName: "Edit",
                summary: ApprovalFormatter.summary(toolName: "Edit", toolInput: input),
                createdAt: now.addingTimeInterval(-4), deadline: now.addingTimeInterval(100))
        }

        var finished: Chat {
            chat(
                .claude, model: "sonnet", minutesAgo: 4,
                [
                    user(
                        "When should I reach for a Swift actor instead of a class with a lock?",
                        minutesAgo: 4),
                    answer(
                        "Use an **actor** when the state is touched from async code: "
                            + "callers `await` and the compiler checks every access, so a "
                            + "forgotten lock can't compile.\n\nKeep a class with a `Mutex` "
                            + "when callers are synchronous, the critical section is tiny, or "
                            + "you can't let an `await` suspend in the middle of the work.",
                        minutesAgo: 3),
                ])
        }

        var movedToDesktop: Chat {
            var chat = finished
            chat.movedToDesktopAt = now.addingTimeInterval(-60)
            return chat
        }

        var streaming: Chat {
            chat(
                .claude, model: nil, minutesAgo: 2,
                [
                    user("What does `git rebase --onto` do?", minutesAgo: 2),
                    answer(
                        "It replays a range of commits onto a new base: "
                            + "`git rebase --onto new old branch` takes the commits after `old` "
                            + "up to `branch` and puts them on `new`.",
                        minutesAgo: 1.5),
                    user("Show me the case where it saves time", minutesAgo: 0.2),
                ])
        }

        var streamingActivity: ChatActivity {
            ChatActivity(
                text: "Say `feature` was cut from `topic` instead of `main`, and `topic` isn't "
                    + "merged yet. Plain `git rebase main` would bring `topic`'s commits along. "
                    + "With `--onto` you skip them:",
                queued: ChatDraft(text: "And how do I undo it if it goes wrong?"))
        }

        func file(_ kind: ChatAttachment.Kind, _ name: String, _ bytes: Int) -> ChatAttachment {
            ChatAttachment(kind: kind, name: name, storedName: name, byteCount: bytes)
        }

        var attached: Chat {
            var question = user("Why does this build fail?", minutesAgo: 3)
            question.attachments = [
                file(.image, "build-error.png", 48_000), file(.text, "build.log", 9_800),
            ]
            return chat(
                .claude, model: "sonnet", minutesAgo: 3,
                [
                    question,
                    answer(
                        "The log stops at `ld: symbol(s) not found for architecture arm64`, and "
                            + "the screenshot shows `Charts` linked only for the app target. Add "
                            + "it to the test target's dependencies too.",
                        minutesAgo: 2),
                ])
        }

        var codexFailed: Chat {
            chat(
                .codex, model: nil, minutesAgo: 9,
                [
                    user(
                        "Explain the difference between TCP keepalive and HTTP keep-alive",
                        minutesAgo: 9),
                    ChatMessage(
                        role: .assistant, text: "", status: .failed,
                        errorMessage: ChatFailure.notLoggedIn(.codex).message,
                        at: now.addingTimeInterval(-9 * 60)),
                ])
        }

        var older: Chat {
            chat(
                .claude, model: "haiku", minutesAgo: 60 * 26,
                [
                    user("Regex for a semver tag like v1.2.3", minutesAgo: 60 * 26),
                    answer(
                        "`^v(0|[1-9]\\d*)\\.(0|[1-9]\\d*)\\.(0|[1-9]\\d*)$`", minutesAgo: 60 * 26),
                ])
        }
    }
#endif
