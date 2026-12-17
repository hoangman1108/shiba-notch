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

        var canvasSize: CGSize {
            switch self {
            case .empty: CGSize(width: 960, height: 400)
            case .list: CGSize(width: 960, height: 430)
            case .streaming, .finished, .error: CGSize(width: 960, height: 470)
            case .attached: CGSize(width: 960, height: 520)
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
                }
            for chat in chats { try store.save(chat) }

            let model = AppModel()
            model.chat = ChatRunner(
                configuration: ChatRunner.Configuration(
                    store: store, workspace: folder.appendingPathComponent("workspace-\(rawValue)"),
                    environment: [:], resolveExecutable: { _ in nil }))
            model.panelTab = .chat
            model.selectedChatID = self == .empty || self == .list ? nil : chats.first?.id
            if self == .streaming, let id = chats.first?.id {
                model.stagedChatActivities[id] = fixtures.streamingActivity
                model.chatDrafts[id] = ""
            }
            if self == .attached, let id = chats.first?.id {
                model.chatDraftAttachments[id] = [fixtures.file(.text, "Package.swift", 1_204)]
                model.chatDrafts[id] = "And this one?"
            }
            let layout = NotchLayout()
            layout.mode = .expanded
            return ShotBackdrop(size: size ?? canvasSize) {
                NotchRootView(
                    model: model, layout: layout, onCollapse: {}, onOpenApprovals: {},
                    onShowChanges: { _ in }
                )
                .frame(width: layout.expandedWidth, height: layout.detailMaxHeight)
            }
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
