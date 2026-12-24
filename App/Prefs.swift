import SwiftUI

/// A colour you can pick for the app or for the marks on busy folders.
enum Tint: String, Codable, CaseIterable, Hashable {
    case iris, blue, green, amber, red, graphite
    var title: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .iris: C.iris; case .blue: C.blue; case .green: C.ok; case .amber: C.wait; case .red: C.bad; case .graphite: C.dim
        }
    }
    var soft: Color {
        switch self {
        case .iris: C.irisSoft; case .blue: C.blueSoft; case .green: C.okSoft; case .amber: C.waitSoft; case .red: C.badSoft; case .graphite: C.raised
        }
    }
}

/// What the Files tab can show about each file.
enum FileDetail: String, Codable, CaseIterable, Hashable, Identifiable {
    case size, changed, created, kind, access, by, ending
    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: "Size"; case .changed: "Changed"; case .created: "Created"; case .kind: "Kind"
        case .access: "What agents may do"; case .by: "Changed by an agent"; case .ending: "Ending"
        }
    }
}

/// Everything in Settings, with what it starts as.
struct PrefValues: Codable, Equatable {
    enum Theme: String, Codable, CaseIterable { case auto, light, dark; var title: String { self == .auto ? "Automatic" : rawValue.capitalized } }
    enum Rows: String, Codable, CaseIterable {
        case tight, normal, roomy
        var title: String { rawValue.capitalized }
        var height: CGFloat { switch self { case .tight: 44; case .normal: 54; case .roomy: 64 } }
    }
    enum Dates: String, Codable, CaseIterable { case ago, exact; var title: String { self == .ago ? "2 hours ago" : "24 Dec, 14:02" } }
    enum SwipeRight: String, Codable, CaseIterable { case back, list; var title: String { self == .back ? "Back, then the list" : "The list, back at the edge" } }
    enum Sort: String, Codable, CaseIterable { case name, changed, created, size, kind; var title: String { rawValue.capitalized } }
    struct Pin: Codable, Hashable { var place: UUID; var path: String }

    var theme = Theme.auto
    var accent = Tint.iris
    var rows = Rows.normal
    var zebra = true
    var dates = Dates.ago

    var bar: [AppModel.Tab] = [.files, .chat, .terminal, .review]
    var more: [AppModel.Tab] = [.bridge, .access, .settings]
    var start: AppModel.Tab?
    var labels = true

    var grid = false
    var details: [FileDetail] = [.size, .changed, .created]
    var detailsOff: [FileDetail] = [.kind, .access, .by, .ending]
    var looks = Gate.Look.allCases
    var looksOff: [Gate.Look] = []
    var foldersFirst = true
    var hidden = false
    var endings = true
    var sort = Sort.name
    var down = false
    var pins: [Pin] = []

    var marks = true
    var marksUp = true
    var working = Tint.blue
    var waiting = Tint.amber
    var fresh = Tint.green
    var freshMinutes = 60

    var grouping = Review.Grouping.task
    var next = true
    var timeline = true
    var faceMinutes = 0

    /// Chats can run on the real Claude Code in Linux, with the plan signed in to there.
    var claudeCode = false
    var thinking = true
    var costs = true
    var budget = 0

    var newMode = Mode.acceptEdits
    var newPermission = Permission.read

    var swipeRight = SwipeRight.back
    var swipeLeft = true
    var swipeTabs = true

    var terminalText = 12
    var editorText = 13
}

@MainActor @Observable
final class Prefs {
    var v: PrefValues { didSet { if v != oldValue { save() } } }
    @ObservationIgnored private static let key = "prefs"

    init() {
        var start = PrefValues()
        // Settings added since the last version keep what they start as.
        if let saved = UserDefaults.standard.data(forKey: Self.key).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }),
           let fresh = try? JSONEncoder().encode(PrefValues()), var all = try? JSONSerialization.jsonObject(with: fresh) as? [String: Any] {
            all.merge(saved) { _, old in old }
            if let d = try? JSONSerialization.data(withJSONObject: all), let p = try? JSONDecoder().decode(PrefValues.self, from: d) { start = p }
        }
        start.mend()
        v = start
        C.tint = start.accent
    }
    private func save() {
        C.tint = v.accent
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
    func reset() { v = PrefValues() }

    func color(_ h: Heat.Kind) -> Tint { switch h { case .working: v.working; case .waiting: v.waiting; case .fresh: v.fresh } }
    func date(_ d: Date?) -> String {
        guard let d else { return "" }
        if v.dates == .ago, Date().timeIntervalSince(d) < 6 * 86_400 { return d.formatted(.relative(presentation: .named)) }
        return d.formatted(date: .abbreviated, time: v.dates == .ago ? .omitted : .shortened)
    }
}

extension PrefValues {
    /// Every tab, detail and view is in exactly one of its two lists, whatever was saved.
    mutating func mend() {
        func fix<T: Hashable>(_ a: inout [T], _ b: inout [T], _ all: [T]) {
            var seen = Set<T>()
            a = a.filter { seen.insert($0).inserted }
            b = b.filter { seen.insert($0).inserted }
            b += all.filter { !seen.contains($0) }
        }
        fix(&bar, &more, AppModel.Tab.allCases)
        fix(&details, &detailsOff, FileDetail.allCases)
        fix(&looks, &looksOff, Gate.Look.allCases)
        if bar.isEmpty { bar = [more.removeFirst()] }
    }
}

/// Why a file or folder is coloured.
struct Heat: Hashable {
    enum Kind: Hashable { case working, waiting, fresh }
    var kind: Kind
    var who: String
    var count = 0
    var time = Date()
    var words: String {
        switch kind {
        case .working: "\(who) is working here"
        case .waiting: "\(count) waiting for you"
        case .fresh: "Changed by \(who)"
        }
    }
}
