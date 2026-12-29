import Foundation

enum Grouping: String, CaseIterable { case library = "Library", screenshots = "Screenshots", videos = "Videos" }
enum Period: String, CaseIterable { case year = "This year", all = "All time" }

struct Filter: Equatable {
    var group: Grouping = .library
    var period: Period = .all

    func interval(now: Date = Date(), calendar: Calendar = .current) -> DateInterval? {
        period == .year ? calendar.dateInterval(of: .year, for: now) : nil
    }

    func includes(_ item: Shot, within range: DateInterval?) -> Bool {
        if group == .screenshots && (!item.screenshot || item.video) { return false }
        if group == .videos && !item.video { return false }
        guard let range else { return true }
        guard let date = item.date else { return false }
        return date >= range.start && date < range.end
    }
}

struct Shot: Equatable, Identifiable, Codable {
    let id: String
    let date: Date?
    let revision: Date?
    let width: Int
    let height: Int
    let screenshot: Bool
    let live: Bool
    let favorite: Bool
    let protection: String?

    var video: Bool = false
    var duration: Double = 0
    var screenRecording: Bool = false

    var kind: String {
        if video { return screenRecording ? "Screen recording" : "Video" }
        return screenshot ? "Screenshot" : (live ? "Live Photo" : "Photo") }
}

enum DeleteMode: String { case direct = "Immediate", batch = "Batch Delete" }

struct Pending: Codable, Equatable, Identifiable {
    let item: Shot
    var selected = true
    var id: String { item.id }
}

enum Action: Equatable { case keep, delete }
enum Deletion: Equatable {
    case success, cancelled, failure(String), stale
}

enum Phase: Equatable {
    case welcome, authorizing, denied, fetching, loading, unavailable(String), ready, deleting, done, libraryError(String)
}

struct Ticket: Equatable {
    let id: String
    let generation: UInt64
}

// Each displayed image gets a one-use ticket, including after undo or cancellation.
// A queued click, an old key event or the tail of a gesture cannot target its successor.
struct Gate {
    private(set) var ticket: Ticket?
    private var generation: UInt64 = 0
    private var freshAfter: TimeInterval = 0
    private var deleteAfter: TimeInterval = 0
    mutating func close() { ticket = nil }
    mutating func show(_ id: String, at time: TimeInterval) {
        generation &+= 1
        ticket = Ticket(id: id, generation: generation)
        freshAfter = time
    }
    func canStart(_ candidate: Ticket, at time: TimeInterval) -> Bool {
        ticket == candidate && time >= freshAfter
    }
    mutating func consume(_ action: Action, ticket candidate: Ticket, started: TimeInterval,
                          now: TimeInterval, repeated: Bool = false) -> Bool {
        guard !repeated, canStart(candidate, at: started), now >= started else { return false }
        if action == .delete {
            guard started >= deleteAfter, now - freshAfter >= 0.32 else { return false }
        }
        close()
        deleteAfter = now + 0.48
        return true
    }
}

// Count only direct horizontal movement. Never make decisions from velocity or inertia.
struct Motion {
    let ticket: Ticket
    let started: TimeInterval
    let threshold: CGFloat
    private(set) var x: CGFloat = 0
    private(set) var y: CGFloat = 0
    private(set) var invalid = false
    private var armedAt: TimeInterval?
    private var moves = 0
    private var direction: Int = 0

    init(ticket: Ticket, started: TimeInterval, width: CGFloat) {
        self.ticket = ticket
        self.started = started
        self.threshold = min(158, max(88, width * 0.22))
    }

    static func fingerDelta(_ dx: CGFloat, inverted: Bool) -> CGFloat { inverted ? dx : -dx }

    mutating func move(to dx: CGFloat, _ dy: CGFloat, at time: TimeInterval) {
        if dx != x { moves += 1 }
        x = dx
        y = dy
        if abs(y) > 18 && abs(y) > abs(x) { invalid = true }
        if direction == 0 && abs(x) > 22 { direction = x < 0 ? -1 : 1 }
        if (direction == 1 && x < -12) || (direction == -1 && x > 12) { invalid = true }
        if !invalid && abs(x) >= threshold && abs(x) > abs(y) * 1.8 {
            if armedAt == nil { armedAt = time }
        } else {
            armedAt = nil
        }
    }

    var armed: Bool { armedAt != nil }
    func finish(at time: TimeInterval) -> Action? {
        guard let armedAt, moves >= 2, time - started >= 0.09, time - armedAt >= 0.045 else { return nil }
        return x < 0 ? .delete : .keep
    }
}

final class ProgressStore {
    private let defaults: UserDefaults?
    private(set) var kept: Set<String>
    var pending: [Pending] = [] {
        didSet {
            if let data = try? PropertyListEncoder().encode(pending) {
                defaults?.set(data, forKey:"pending.v1")
            }
        }
    }
    var mode: DeleteMode = .direct {
        didSet { defaults?.set(mode.rawValue,forKey:"deleteMode") }
    }
    static let idsKey = "kept.v1"
    init(_ defaults: UserDefaults? = nil) {
        self.defaults = defaults
        mode = DeleteMode(rawValue:defaults?.string(forKey:"deleteMode") ?? "") ?? .direct
        if let saved = defaults?.data(forKey:"pending.v1"),
           let rows = try? PropertyListDecoder().decode([Pending].self,from:saved) {
            var seen = Set<String>()
            pending = rows.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        }
        kept = Set(defaults?.stringArray(forKey: Self.idsKey) ?? [])
    }
    var filter: Filter {
        get {
            Filter(group: Grouping(rawValue: defaults?.string(forKey: "media.group") ?? "") ?? .library,
                   period: Period(rawValue: defaults?.string(forKey: "media.period") ?? "") ?? .all)
        }
        set {
            defaults?.set(newValue.group.rawValue, forKey: "media.group")
            defaults?.set(newValue.period.rawValue, forKey: "media.period")
        }
    }
    func keep(_ id: String) {
        kept.insert(id)
        defaults?.set(Array(kept), forKey: Self.idsKey)
    }
    func forget(_ ids: Set<String>) {
        kept.subtract(ids)
        defaults?.set(Array(kept), forKey: Self.idsKey)
    }
}
