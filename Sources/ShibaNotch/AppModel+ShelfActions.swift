import AppKit
import NotchCore

/// An action still working on files. The line under the shelf shows it, with Cancel.
struct ShelfJob: Equatable, Identifiable {
    let id = UUID()
    let text: String
}

/// The files an action works on, without those that are gone.
private struct ShelfActionFiles {
    let urls: [URL]
    let missing: Int

    var missingNote: String? {
        switch missing {
        case 0: nil
        case 1: "Skipped 1 missing file."
        default: "Skipped \(missing) missing files."
        }
    }
}

extension AppModel {
    /// From a row: the selection when the row is part of it, else that row. From the footer:
    /// the selection, or the whole shelf when nothing is selected.
    private func shelfActionFiles(from item: ShelfItem?) -> ShelfActionFiles {
        let chosen: [ShelfItem]
        if let item, !shelfSelection.contains(item.id) {
            chosen = [item]
        } else if shelfSelection.isEmpty {
            chosen = shelfItems
        } else {
            chosen = shelfItems.filter { shelfSelection.contains($0.id) }
        }
        let present = chosen.filter { shelfFacts(for: $0).exists }
        return ShelfActionFiles(
            urls: present.map(\.url), missing: chosen.count - present.count)
    }

    /// None when there is no file to act on. Asked once per menu: it reads every file on disk.
    func availableShelfActions(from item: ShelfItem? = nil) -> Set<ShelfAction> {
        let files = shelfActionFiles(from: item).urls
        guard !files.isEmpty else { return [] }
        var actions: Set<ShelfAction> = [.share]
        if canAirDrop(files) { actions.insert(.airDrop) }
        if shelfJob == nil { actions.formUnion([.zip, .moveToFolder, .copyToFolder]) }
        return actions
    }

    private func canAirDrop(_ files: [URL]) -> Bool {
        #if DEBUG
        // The shot run's made-up files are not on disk, so AirDrop would refuse them.
        if !stagedShelfFacts.isEmpty { return true }
        #endif
        return ShelfSharing.shared.canAirDrop(files)
    }

    func runShelfAction(_ action: ShelfAction, from item: ShelfItem? = nil) {
        let files = shelfActionFiles(from: item)
        guard !files.urls.isEmpty else {
            shelfNotice = files.missingNote.map { ShelfNotice(text: $0) }
            return
        }
        switch action {
        case .share: shareShelfFiles(files)
        case .airDrop: airDropShelfFiles(files)
        case .zip: zipShelfFiles(files)
        case .moveToFolder: pickShelfFolder(.move, files)
        case .copyToFolder: pickShelfFolder(.copy, files)
        }
    }

    /// The panel stays open while the picker is up, as its button is what the picker points at.
    private func shareShelfFiles(_ files: ShelfActionFiles) {
        guard let anchor = shelfShareAnchor else { return }
        if let note = files.missingNote { shelfNotice = ShelfNotice(text: note) }
        onPinForTyping?()
        rememberFrontApp()
        NSApp.activate()
        isSharePickerOpen = true
        ShelfSharing.shared.showPicker(
            for: files.urls, from: anchor,
            onClosed: { [weak self] choseService in
                self?.isSharePickerOpen = false
                if !choseService { self?.onPickerClosed?() }
            },
            onFinished: { [weak self] in self?.sharingFinished(files.urls, error: $0) })
    }

    private func airDropShelfFiles(_ files: ShelfActionFiles) {
        if let note = files.missingNote { shelfNotice = ShelfNotice(text: note) }
        rememberFrontApp()
        NSApp.activate()
        ShelfSharing.shared.airDrop(files.urls) { [weak self] in
            self?.sharingFinished(files.urls, error: $0)
        }
    }

    private func sharingFinished(_ files: [URL], error: (any Error)?) {
        onPickerClosed?()
        guard let error, (error as? CocoaError)?.code != .userCancelled else { return }
        shelfNotice = ShelfNotice(
            text: "Couldn't share \(Self.naming(files)): \(error.localizedDescription)")
    }

    private func zipShelfFiles(_ files: ShelfActionFiles) {
        // Read now: the user may switch shelves while the zip is made.
        let shelfID = shelves.activeID
        let made = shelfStore.made
        startShelfJob("Zipping \(Self.naming(files.urls))…") { [weak self] in
            do {
                let zip = try await ShelfZip.make(files.urls, in: made)
                self?.shelveZip(zip, on: shelfID, note: files.missingNote)
            } catch is CancellationError {
                self?.shelfNotice = ShelfNotice(text: "Stopped. No zip was made.")
            } catch {
                self?.shelfNotice = ShelfNotice(text: Self.zipProblem(error))
            }
        }
    }

    private static func zipProblem(_ error: any Error) -> String {
        guard let failure = error as? ShelfFileFailure else {
            return "Couldn't make the zip: \(error.localizedDescription)"
        }
        return "Couldn't zip \(failure.name): \(failure.reason)"
    }

    private func shelveZip(_ zip: URL, on shelfID: UUID, note: String?) {
        let isThere = shelves.shelves.contains { $0.id == shelfID }
        shelves.add([zip], to: isThere ? shelfID : shelves.activeID)
        // Files taken off the shelf meanwhile can still be put back; the new row speaks for
        // itself.
        guard shelfNotice?.undo == nil || note != nil else { return }
        shelfNotice = ShelfNotice(text: Self.sentences("Made “\(zip.lastPathComponent)”.", note))
    }

    private func pickShelfFolder(_ kind: ShelfTransfer.Kind, _ files: ShelfActionFiles) {
        onPinForTyping?()
        rememberFrontApp()
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        let verb = kind == .move ? "Move" : "Copy"
        panel.message = "\(verb) \(Self.naming(files.urls)) to a folder"
        panel.prompt = verb
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.begin { [weak self] response in
            let folder = response == .OK ? panel.url : nil
            Task { @MainActor in
                self?.onPickerClosed?()
                guard let folder else { return }
                self?.transferShelfFiles(
                    ShelfTransfer(kind: kind, files: files.urls, folder: folder),
                    note: files.missingNote)
            }
        }
    }

    /// Asks first when a name is taken; the notice's buttons call `answerShelfQuestion`.
    func transferShelfFiles(_ transfer: ShelfTransfer, note: String?) {
        let taken = transfer.plan(.skip, isTaken: Self.isOnDisk).skipped
        guard !taken.isEmpty else {
            startShelfTransfer(transfer, .skip, note: note)
            return
        }
        let folder = transfer.folder.lastPathComponent
        let text = taken.count == 1
            ? "The name “\(taken[0].lastPathComponent)” is taken in “\(folder)”."
            : "\(taken.count) names are taken in “\(folder)”."
        shelfNotice = ShelfNotice(
            text: text, question: ShelfTakenQuestion(transfer: transfer, note: note))
    }

    func answerShelfQuestion(_ question: ShelfTakenQuestion, _ answer: ShelfTransfer.Taken) {
        shelfNotice = nil
        startShelfTransfer(question.transfer, answer, note: question.note)
    }

    private func startShelfTransfer(
        _ transfer: ShelfTransfer, _ taken: ShelfTransfer.Taken, note: String?
    ) {
        let plan = transfer.plan(taken, isTaken: Self.isOnDisk)
        let kind = transfer.kind
        guard !plan.moves.isEmpty else {
            finishShelfTransfer(transfer, plan, ShelfTransfer.Outcome(), note: note)
            return
        }
        let doing = kind == .move ? "Moving" : "Copying"
        startShelfJob("\(doing) \(Self.naming(plan.moves.map(\.from)))…") { [weak self] in
            let outcome = await ShelfTransfer.perform(plan.moves, kind: kind)
            self?.finishShelfTransfer(transfer, plan, outcome, note: note)
        }
    }

    private func finishShelfTransfer(
        _ transfer: ShelfTransfer, _ plan: ShelfTransfer.Plan, _ outcome: ShelfTransfer.Outcome,
        note: String?
    ) {
        let isMove = transfer.kind == .move
        if isMove { shelves.relocate(outcome.done) }
        let folder = "“\(transfer.folder.lastPathComponent)”"
        let done = outcome.done.map(\.from)
        let text = Self.sentences(
            outcome.wasCancelled ? "Stopped." : nil,
            done.isEmpty ? nil : "\(isMove ? "Moved" : "Copied") \(Self.naming(done)) to \(folder).",
            plan.skipped.isEmpty
                ? nil : "Skipped \(Self.naming(plan.skipped)): the name is taken.",
            plan.alreadyThere.isEmpty
                ? nil : "Already in \(folder): \(Self.naming(plan.alreadyThere)).",
            plan.insideItself.isEmpty
                ? nil : "Skipped \(Self.naming(plan.insideItself)): a folder can't go inside itself.",
            Self.problem(isMove ? "move" : "copy", outcome.failures),
            note)
        shelfNotice = ShelfNotice(
            text: text, undo: isMove && !outcome.done.isEmpty ? .move(outcome.done) : nil)
    }

    func undoShelfMove(_ moves: [ShelfMove]) {
        let back = moves.undone
        startShelfJob("Moving \(Self.naming(back.map(\.from))) back…") { [weak self] in
            let outcome = await ShelfTransfer.perform(back, kind: .move)
            guard let self else { return }
            shelves.relocate(outcome.done)
            let done = outcome.done.map(\.from)
            // What was not moved back yet can still be.
            let left = moves.filter { move in !outcome.done.contains { $0.from == move.to } }
            shelfNotice = ShelfNotice(
                text: Self.sentences(
                    outcome.wasCancelled ? "Stopped." : nil,
                    done.isEmpty ? nil : "Moved \(Self.naming(done)) back.",
                    Self.problem("move back", outcome.failures)),
                undo: left.isEmpty ? nil : .move(left))
        }
    }

    /// One at a time: the buttons are off while a job runs.
    private func startShelfJob(_ text: String, work: @escaping @MainActor () async -> Void) {
        guard shelfJob == nil else { return }
        shelfNotice = nil
        shelfJob = ShelfJob(text: text)
        shelfJobTask = Task {
            await work()
            shelfJob = nil
            shelfJobTask = nil
        }
    }

    func cancelShelfJob() {
        shelfJobTask?.cancel()
    }

    private static func isOnDisk(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// "a.png" or "3 files".
    private static func naming(_ files: [URL]) -> String {
        files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"
    }

    private static func problem(_ verb: String, _ failures: [ShelfFileFailure]) -> String? {
        guard let first = failures.first else { return nil }
        let more = failures.count > 1 ? " \(failures.count - 1) more failed too." : ""
        return "Couldn't \(verb) \(first.name): \(first.reason)\(more)"
    }

    private static func sentences(_ parts: String?...) -> String {
        parts.compactMap(\.self).joined(separator: " ")
    }
}
