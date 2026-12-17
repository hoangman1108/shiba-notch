import Foundation

@testable import NotchCore

/// A shell script that answers like the Claude or Codex CLI, chosen by the first word of the
/// prompt it reads on stdin. It logs each argument list and prompt so tests can check them.
struct ChatFakeCLI {
    let folder: URL
    let executable: URL

    var argumentLog: [String] { lines(of: "arguments") }
    var promptLog: [String] { lines(of: "prompts") }
    /// What each run read on stdin; for Claude one stream-json line per run.
    var stdinLog: [String] { lines(of: "stdin") }
    /// The folder each run started in.
    var directoryLog: [String] { lines(of: "cwds") }
    /// Per run: host session id | Ask's CLAUDE.md variable | a provider setting.
    var environmentLog: [String] { lines(of: "env") }
    var stubbornPID: pid_t? {
        lines(of: "stubborn").first.flatMap { pid_t($0) }
    }
    var grandchildPID: pid_t? {
        lines(of: "grandchild").first.flatMap { pid_t($0) }
    }

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat-fake-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        executable = folder.appendingPathComponent("fake-cli")
        try Self.script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }

    @MainActor
    func runner(
        executableFound: Bool = true, codexDefault: String? = nil,
        environment extra: [String: String] = [:]
    ) -> (ChatRunner, ChatStore) {
        let store = ChatStore(directory: folder.appendingPathComponent("chats"))
        let path = executableFound ? executable.path : nil
        var environment = ProcessInfo.processInfo.environment.merging(extra) { $1 }
        environment["FAKE_DIR"] = folder.path
        let configuration = ChatRunner.Configuration(
            store: store, workspace: folder.appendingPathComponent("workspace"),
            environment: environment,
            resolveExecutable: { _ in path },
            codexDefaultModel: { codexDefault },
            claudeTrustFile: trustFile)
        return (ChatRunner(configuration: configuration), store)
    }

    /// Claude Code's trust record for this fake: its whole folder is trusted, except
    /// `untrusted/`, which has no entry.
    var trustFile: URL {
        let url = folder.appendingPathComponent("claude.json")
        let projects = [folder.path, folder.resolvingSymlinksInPath().path].map {
            "\"\($0)\":{\"hasTrustDialogAccepted\":true}"
        }
        let json = "{\"projects\":{\(projects.joined(separator: ","))}}"
        try? json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func lines(of name: String) -> [String] {
        let url = folder.appendingPathComponent(name)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    private static let script = #"""
    #!/bin/bash
    raw=$(cat)
    printf '%s\n' "$*" >> "$FAKE_DIR/arguments"
    printf '%s\n' "$raw" >> "$FAKE_DIR/stdin"
    printf '%s\n' "$PWD" >> "$FAKE_DIR/cwds"
    printf '%s|%s|%s\n' "${CLAUDE_CODE_SESSION_ID-}" \
      "${CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD-}" "${CLAUDE_CODE_USE_BEDROCK-}" \
      >> "$FAKE_DIR/env"
    prompt=$raw
    if [[ " $* " == *" --input-format stream-json "* ]]; then
      field() { plutil -extract "$1" raw -o - - <<< "$raw"; }
      if [[ $(plutil -type message.content - <<< "$raw") == array ]]; then
        prompt=$(field "message.content.$(($(field message.content) - 1)).text")
      else
        prompt=$(field message.content)
      fi
    fi
    printf '%s\n' "$prompt" >> "$FAKE_DIR/prompts"
    init() { printf '{"type":"system","subtype":"init","session_id":"fake","tools":[]}\n'; }
    block() {
      printf '{"type":"stream_event","event":{"type":"content_block_start","index":0,'
      printf '"content_block":{"type":"text","text":""}}}\n'
    }
    delta() {
      printf '{"type":"stream_event","event":{"type":"content_block_delta","index":0,'
      printf '"delta":{"type":"text_delta","text":"%s"}}}\n' "$1"
    }
    result() { printf '{"type":"result","subtype":"success","is_error":false,"result":"x"}\n'; }
    case "$prompt" in
      slow*)
        init; block
        for word in one two three; do delta "$word "; sleep 0.2; done
        result ;;
      flood*)
        init; block
        for ((i = 0; i < 5000; i++)); do delta "0123456789"; done
        result ;;
      approve*)
        init
        printf '{"type":"stream_event","event":{"type":"content_block_start","index":0,'
        printf '"content_block":{"type":"tool_use","id":"t1","name":"Edit","input":{}}}}\n'
        printf '{"type":"system","subtype":"hook_started","hook_id":"h1",'
        printf '"hook_name":"PermissionRequest:Edit","hook_event":"PermissionRequest"}\n'
        sleep 1
        printf '{"type":"system","subtype":"hook_response","hook_id":"h1",'
        printf '"hook_name":"PermissionRequest:Edit","hook_event":"PermissionRequest",'
        printf '"output":"{}","exit_code":0,"outcome":"success"}\n'
        sleep 0.5
        block; delta "done"; result ;;
      twoblocks*)
        init; block; delta "first"; block; delta "second"; result ;;
      stubborn*)
        trap '' TERM
        echo $$ > "$FAKE_DIR/stubborn"
        init; block; delta "partial"
        sleep 30 ;;
      codexwarn*)
        printf '{"type":"thread.started","thread_id":"thread-1"}\n'
        printf '{"type":"error","message":"Reconnecting... 1/5"}\n'
        printf '{"type":"item.completed","item":{"id":"i0","type":"agent_message","text":"done"}}\n'
        printf '{"type":"turn.completed","usage":{"input_tokens":1}}\n' ;;
      hang*)
        sleep 30 &
        echo $! > "$FAKE_DIR/grandchild"
        init; block; delta "partial"
        sleep 30 ;;
      rejectfile*)
        init
        printf '{"type":"assistant","error":"invalid_request","message":{"model":"<synthetic>",'
        printf '"content":[{"type":"text","text":"API Error: a document in the conversation '
        printf 'could not be processed and was removed."}]}}\n'
        block; delta "I don't see a file."; result ;;
      auth*)
        printf '{"type":"assistant","error":"authentication_failed","message":{"content":'
        printf '[{"type":"text","text":"Not logged in · Please run /login"}]}}\n'
        printf '{"type":"result","subtype":"success","is_error":true,'
        printf '"result":"Not logged in · Please run /login"}\n'
        exit 1 ;;
      crash*)
        echo "boom" >&2
        exit 3 ;;
      lost*)
        if [[ " $* " == *" --resume "* ]]; then
          echo "No conversation found with session ID: fake" >&2
          printf '{"type":"result","subtype":"error_during_execution","is_error":true}\n'
          exit 1
        fi
        init; block; delta "fresh"; result ;;
      codexfail*)
        printf '{"type":"thread.started","thread_id":"thread-1"}\n'
        printf '{"type":"error","message":"Your access token could not be refreshed. '
        printf 'Please log out and sign in again."}\n'
        printf '{"type":"turn.failed","error":{"message":"Your access token could not be '
        printf 'refreshed. Please log out and sign in again."}}\n'
        exit 1 ;;
      codex*)
        printf '{"type":"thread.started","thread_id":"thread-1"}\n'
        printf '{"type":"turn.started"}\n'
        item='{"type":"item.completed","item":{"id":"%s","type":"agent_message","text":"%s"}}\n'
        printf "$item" i0 hi
        printf "$item" i1 again
        printf '{"type":"turn.completed","usage":{"input_tokens":1}}\n' ;;
      *)
        init; block; delta "ok"; result ;;
    esac
    """#
}

@MainActor
func waitUntilIdle(_ runner: ChatRunner, _ id: UUID, seconds: Double = 10) async throws {
    try await waitFor(seconds: seconds) { !runner.isAnswering(id) }
}

@MainActor
func waitFor(seconds: Double = 10, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() {
        if Date() > deadline { throw WaitTimeout() }
        try await Task.sleep(for: .milliseconds(20))
    }
}

struct WaitTimeout: Error {}
