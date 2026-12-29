import AppKit
import Combine
import Photos

struct Notice: Equatable {
    let text: String
    let warning: Bool
    let id = UUID()
}

// UI and library completions run on the main thread.
final class Session: ObservableObject {
    @Published private(set) var phase = Phase.welcome
    @Published private(set) var preview: Preview?
    @Published private(set) var filter = Filter()
    @Published private(set) var notice: Notice?
    @Published private(set) var demo = false
    @Published private(set) var limited = false
    @Published private(set) var sampleResult = Deletion.success
    @Published private(set) var gate = Gate()
    let playback = Playback()
    @Published var help = false { didSet { if help { playback.pause() } } }
    @Published var resetPrompt = false { didSet { if resetPrompt { playback.pause() } } }
    @Published private(set) var mode = DeleteMode.direct
    @Published private(set) var pending = [Pending]()
    @Published private(set) var batchOpen = false
    @Published private(set) var committing = false
    @Published private(set) var batchError: String?
    private var batchToken = UUID()
    private var needsList = false
    private(set) var pendingHere = 0
    private(set) var undoQueued = false
    var chosen: [Shot] { pending.filter(\.selected).map(\.item) }
    var batching: Bool { mode == .batch }
    var overlayOpen: Bool { help || resetPrompt || batchOpen }
    var canReviewBatch: Bool { active && !busy && !overlayOpen && !pending.isEmpty }


    private var source: Library?
    private var progress = ProgressStore()
    private var operation = UUID()
    private var allIDs = [String]()
    private var queue = [String]()
    private(set) var position = 0
    private(set) var skipped = 0
    private(set) var keptCount = 0
    private(set) var deletedCount = 0
    private var undoID: String?
    private let clock: () -> TimeInterval

    typealias Authorize = (@escaping (PHAuthorizationStatus) -> Void) -> Void
    private let authorize: Authorize
    private let makeLibrary: () -> Library
    private let makeProgress: () -> ProgressStore

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         authorize: @escaping Authorize = Access.ask,
         library: @escaping () -> Library = { AppleLibrary() },
         store: @escaping () -> ProgressStore = { ProgressStore(.standard) }) {
        clock = now
        self.authorize = authorize
        makeLibrary = library
        makeProgress = store
    }
    var total: Int { allIDs.count }
    var remaining: Int { queue.count - position }
    var reviewed: Int { keptCount + deletedCount + pendingHere }
    var busy: Bool { phase == .authorizing || phase == .deleting || committing }
    var canClose: Bool { phase != .deleting && !committing }
    var active: Bool { source != nil }
    var ticket: Ticket? { phase == .ready && !overlayOpen && !committing ? gate.ticket : nil }
    var canUndo: Bool { undoID != nil && !busy && !overlayOpen }
    var protected: String? { preview?.item.protection }
    var deletionAllowed: Bool { ticket != nil && protected == nil }
    var canReset: Bool { !busy && (keptCount > 0 || skipped > 0) }

    func connect() {
        guard !active, phase == .welcome || phase == .denied else { return }
        let attempt = UUID()
        operation = attempt
        phase = .authorizing
        authorize { [weak self] status in
            guard let self, self.operation == attempt, self.phase == .authorizing, !self.active else { return }
            self.operation = UUID()
            guard Access.usable(status) else { self.phase = .denied; return }
            self.limited = status == .limited
            self.begin(self.makeLibrary(), store: self.makeProgress())
        }
    }

    // Demo and fixture entry. Only the current authorization callback may finish a connection.
    func start(_ library: Library, store: ProgressStore = ProgressStore()) {
        guard !active, !busy, phase == .welcome || phase == .denied else { return }
        begin(library, store: store)
    }

    private func begin(_ library: Library, store: ProgressStore) {
        source = library
        demo = library.demo
        sampleResult = .success
        progress = store
        pending = store.pending
        mode = store.mode
        filter = store.filter
        // Initial listing is the authorized transition out of .authorizing.
        // Public refresh remains locked during permission and deletion requests.
        fetchList(library)
    }

    func useDemoResult(_ value: Deletion) {
        guard let samples = source as? Samples, !busy else { return }
        sampleResult = value
        samples.outcome = value
    }

    func togglePlayback(_ captured: Ticket?) {
        guard let source, let captured, ticket == captured, let item = preview?.item, item.id == captured.id else { return }
        playback.toggle(item,source:source)
    }

    func finishScrub(_ id:String) {
        guard ticket?.id == id, let item = preview?.item, item.id == id, let source else { return }
        playback.endScrub(item,source:source)
    }

    func setMode(_ selected:DeleteMode) {
        guard !busy, !overlayOpen, active, selected != mode else { return }
        mode = selected
        progress.mode = selected
        if let item = preview?.item, phase == .ready { gate.show(item.id,at:clock()) }
        tell(batching ? "Left adds to the batch. Review it before deleting." : "Left now deletes immediately from Photos.")
    }

    private func savePending() { progress.pending = pending }
    func openBatch() {
        guard canReviewBatch else { return }
        playback.pause()
        batchError = nil
        needsList = false
        batchOpen = true
    }
    func closeBatch() {
        guard batchOpen, !committing else { return }
        batchOpen = false
        batchError = nil
        if needsList { refresh() }
        else if phase == .ready, let frame = preview { gate.show(frame.item.id,at:clock()) }
    }
    func batchThumb(_ item:Shot, completion:@escaping (NSImage?,String?) -> Void) {
        guard batchOpen, let source, pending.contains(where: { $0.item == item }) else { return }
        source.thumbnail(item,completion:completion)
    }
    func setSelection(_ id:String?, to selected:Bool) {
        guard batchOpen, !committing else { return }
        var updated = pending
        for index in updated.indices where id == nil || updated[index].id == id {
            updated[index].selected = selected
        }
        pending = updated
        savePending()
    }
    func unqueue(_ id:String) {
        guard batchOpen, !committing, pending.contains(where:{$0.id == id}) else { return }
        pending.removeAll { $0.id == id }
        savePending()
        needsList = true
        if pending.isEmpty { closeBatch() }
    }

    func commitBatch(_ selection:[Shot]) {
        guard batchOpen, !busy, let source, !selection.isEmpty, selection == chosen,
              AppleLibrary.validSelection(selection, selection) else { return }
        let token = UUID()
        batchToken = token
        committing = true
        batchError = nil
        source.remove(selection) { [weak self] result in
            guard let self, self.batchToken == token, self.committing else { return }
            self.batchToken = UUID()
            self.committing = false
            switch result {
            case .success:
                let ids = Set(selection.map(\.id))
                self.pending.removeAll { ids.contains($0.id) }
                self.savePending()
                self.needsList = true
                self.closeBatch()
                self.tell(self.demo ? "Simulated deletion of \(ids.count) items" : "Deleted \(ids.count) from Photos")
            case .cancelled:
                self.batchError = "Deletion canceled. Your batch is still pending."
            case .failure(let reason):
                self.batchError = "Deletion unconfirmed. The batch is still pending. " + reason
            case .stale:
                self.batchError = "An item changed, is missing, or became protected. Nothing was submitted. Remove or deselect it and retry."
            }
        }
    }

    private func invalidate() {
        playback.stop()
        pendingHere = 0
        undoQueued = false
        operation = UUID()
        source?.cancel()
        gate.close()
        preview = nil
        notice = nil
        undoID = nil
        queue = []
        allIDs = []
        position = 0
        skipped = 0
        keptCount = 0
        deletedCount = 0
    }

    func leave() {
        guard !busy, !batchOpen else { return }
        invalidate()
        source = nil
        pending = []
        mode = .direct
        batchToken = UUID()
        demo = false
        limited = false
        progress = ProgressStore()
        phase = .welcome
    }

    func choose(_ selected: Filter) {
        guard !busy, !batchOpen, selected != filter else { return }
        filter = selected
        progress.filter = selected
        refresh()
    }

    func resetKept() {
        guard canReset, !batchOpen else { return }
        progress.forget(Set(allIDs))
        refresh()
    }

    func refresh() {
        guard let source, !busy, !batchOpen else { return }
        fetchList(source)
    }

    private func fetchList(_ source: Library) {
        invalidate()
        let token = operation
        phase = .fetching
        source.list(filter) { [weak self] result in
            guard let self, token == self.operation, self.phase == .fetching else { return }
            switch result {
            case .failure(let problem): self.phase = .libraryError(problem)
            case .ids(let ids):
                var seen = Set<String>()
                self.allIDs = ids.filter { seen.insert($0).inserted }
                let pendingIDs = Set(self.pending.map(\.id))
                self.pendingHere = self.allIDs.reduce(0) { $0 + (pendingIDs.contains($1) ? 1 : 0) }
                self.queue = self.allIDs.filter { !self.progress.kept.contains($0) && !pendingIDs.contains($0) }
                self.keptCount = self.total - self.queue.count - self.pendingHere
                self.show()
            }
        }
    }

    func retry() {
        guard case .unavailable = phase else { return }
        show()
    }

    func skip() {
        switch phase {
        case .loading, .unavailable: break
        default: return
        }
        undoID = nil
        skipped += 1
        position += 1
        show()
    }

    func undoKeep() {
        guard canUndo, let id = undoID, position > 0, queue[position-1] == id else { return }
        undoID = nil
        position -= 1
        if undoQueued {
            pending.removeAll { $0.id == id }
            pendingHere -= 1
            savePending()
            undoQueued = false
        } else {
            progress.forget([id])
            keptCount -= 1
        }
        notice = nil
        show()
    }

    private func show() {
        playback.stop()
        let token = UUID()
        operation = token
        if phase == .loading { source?.cancel() }
        gate.close()
        preview = nil
        guard position < queue.count else { phase = .done; return }
        let id = queue[position]
        phase = .loading
        source?.load(id, next: Array(queue.dropFirst(position+1).prefix(2))) { [weak self] result in
            guard let self, self.operation == token, self.phase == .loading else { return }
            switch result {
            case .failure(let message):
                self.phase = .unavailable(message)
            case .image(let frame):
                guard frame.item.id == id else {
                    self.phase = .unavailable("The preview changed. Please refresh the library.")
                    return
                }
                self.playback.prepare(frame.item)
                self.preview = frame
                self.gate.show(id, at: self.clock())
                self.phase = .ready
            }
        }
    }

    func dismissNotice() { notice = nil }
    private func tell(_ message: String, warning: Bool = false) {
        let value = Notice(text: message, warning: warning)
        notice = value
        guard !warning else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            if self?.notice?.id == value.id { self?.notice = nil }
        }
    }

    @discardableResult
    func act(_ action: Action, on captured: Ticket, started: TimeInterval, repeated: Bool = false) -> Bool {
        guard let source, !playback.scrubbing, ticket == captured, position < queue.count, queue[position] == captured.id,
              let frame = preview, frame.item.id == captured.id,
              action != .delete || deletionAllowed else { return false }
        guard gate.consume(action, ticket: captured, started: started, now: clock(), repeated: repeated) else {
            if action == .delete && !repeated {
                tell("Paused for safety. Check the item and try again.")
            }
            return false
        }
        notice = nil
        playback.pause()
        if action == .keep {
            undoQueued = false
            progress.keep(captured.id)
            keptCount += 1
            undoID = captured.id
            position += 1
            show()
        } else if batching {
            if !pending.contains(where: { $0.id == captured.id }) {
                pending.append(Pending(item:frame.item))
                savePending()
                pendingHere += 1
            }
            undoQueued = true
            undoID = captured.id
            position += 1
            show()
        } else {
            phase = .deleting
            let token = UUID()
            operation = token
            source.remove([frame.item]) { [weak self] result in
                guard let self, self.operation == token, self.phase == .deleting,
                      self.preview?.item.id == captured.id else { return }
                self.operation = UUID()
                switch result {
                case .success:
                    self.deletedCount += 1
                    self.undoID = nil
                    self.position += 1
                    self.tell(self.demo ? "Sample deleted in this demo" : "Deleted from Photos")
                    self.show()
                case .stale:
                    self.playback.stop()
                    self.preview = nil
                    self.phase = .unavailable("The item changed or is no longer available. No deletion was requested. Reload it before deciding.")
                case .cancelled, .failure:
                    self.gate.show(captured.id, at: self.clock())
                    self.phase = .ready
                    if case .failure(let message) = result {
                        self.tell("Deletion unconfirmed. " + message, warning: true)
                    } else {
                        self.tell("Deletion canceled. Still on the same item.")
                    }
                }
            }
        }
        return true
    }
}
