import SwiftUI
import UIKit

/// Graphite neutrals with one iris accent. Amber, green and red only ever mean status.
enum C {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
    static let ground = pair(0xF2F2F5, 0x0C0C0F)
    static let side = pair(0xFFFFFF, 0x17171C)
    static let card = pair(0xFFFFFF, 0x1D1D23)
    static let raised = pair(0xECECF1, 0x2A2A32)
    static let field = pair(0xF3F3F6, 0x17171C)
    static let ink = pair(0x16161B, 0xF5F5F7)
    static let dim = pair(0x4C4C57, 0xB9B9C4)
    static let faint = pair(0x686874, 0x9494A1)
    static let line = pair(0xE2E2E9, 0x2E2E37)
    static let onInk = pair(0xFFFFFF, 0x141418)
    static let stripe = pair(0xF7F7FA, 0x212128)
    static let iris = pair(0x4A41D4, 0xADA8FF)
    static let irisSoft = pair(0xEAE8FD, 0x2B2848)
    static let blue = pair(0x2C6DB5, 0x7AB4F0)
    static let blueSoft = pair(0xE2EDFA, 0x1B2D42)
    /// The accent chosen in Settings. The app redraws when it changes.
    nonisolated(unsafe) static var tint = Tint.iris
    static var accent: Color { tint.color }
    static var accentSoft: Color { tint.soft }
    static let bubble = pair(0xE4E2FB, 0x34324F)
    static let bubbleInk = pair(0x1B1740, 0xF5F5F7)
    static let wait = pair(0x865500, 0xF3B64C)
    static let waitSoft = pair(0xFDF1DA, 0x33290F)
    static let ok = pair(0x0E7440, 0x63D192)
    static let okSoft = pair(0xDDF4E6, 0x17301F)
    static let bad = pair(0xBF2F26, 0xFF9187)
    static let badSoft = pair(0xFCE7E4, 0x351B19)
}

extension Font {
    static let mono = Font.system(.footnote, design: .monospaced)
    static let monoSmall = Font.system(.caption, design: .monospaced)
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(C.onInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity)
            .background(C.ink.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 12))
            .opacity(enabled ? 1 : 0.4)
    }
}

struct QuietButton: ButtonStyle {
    var tint = C.ink
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity)
            .background(C.raised.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 12))
            .opacity(enabled ? 1 : 0.4)
    }
}

struct IconButton: View {
    var icon: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(C.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension Animation {
    static let nav = Animation.spring(response: 0.32, dampingFraction: 0.9)
}

extension View {
    func card(_ padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(C.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(C.line, lineWidth: 1))
    }
}

/// Plain buttons in a row. Unlike the system control, sliding across them never changes the choice.
struct Segments<T: Hashable>: View {
    var all: [T]
    var picked: T
    var title: KeyPath<T, String>
    var pick: (T) -> Void
    var body: some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.self) { v in
                Button { pick(v) } label: {
                    Text(v[keyPath: title]).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(v == picked ? C.ink : C.dim)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(v == picked ? C.card : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(v == picked ? .isSelected : [])
            }
        }
        .padding(3)
        .background(C.raised, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The title row every screen shares. What is in the left corner is also what a swipe to the right does.
struct PageTitle: View {
    @Environment(AppModel.self) private var app
    var title: String
    var detail: String
    var warn = false
    /// Buttons on the right, for screens that have their own.
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 2) {
            if !app.stack.isEmpty {
                let above = app.above
                if above.isEmpty { IconButton(icon: "chevron.left", label: "Back") { withAnimation(.nav) { app.back() } } }
                else {
                    // One tap goes back one step. Holding it lists the folders above, to go up several at once.
                    Menu {
                        ForEach(above, id: \.self) { a in Button { app.openFolder(a.place, a.path) } label: { Label(a.path.isEmpty ? app.gateState.places.first { $0.id == a.place }?.name ?? "" : Files.name(a.path), systemImage: "folder") } }
                        Button { app.go(.files) } label: { Label("All places", systemImage: "square.grid.2x2") }
                    } label: { Image(systemName: "chevron.left").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    primaryAction: { withAnimation(.nav) { app.back() } }
                        .accessibilityLabel("Back")
                }
            } else if app.hasLeft {
                IconButton(icon: app.tab == .review ? "line.3.horizontal.decrease" : "sidebar.left", label: app.tab == .chat ? "Chats" : app.tab == .review ? "Filters" : "Places") {
                    withAnimation(.nav) { app.left = 1 }
                }
                .overlay(alignment: .topTrailing) { if app.tab == .review, app.filter.isOn { Circle().fill(C.accent).frame(width: 7, height: 7).padding(10) } }
            } else { Spacer().frame(width: 8) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(warn ? C.wait : C.faint).lineLimit(1).truncationMode(.head) }
            }
            Spacer(minLength: 4)
            if let trailing { trailing }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
    }
}

/// A small round button: a filter, a view, a choice.
struct Chip: View {
    var title: String
    var icon: String?
    var on = false
    var menu = false
    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.caption) }
            Text(title).lineLimit(1)
            if menu { Image(systemName: "chevron.down").font(.caption2) }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(on ? C.accent : C.ink)
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(on ? C.accentSoft : C.raised, in: Capsule())
        .contentShape(Capsule())
    }
}
struct SearchField: View {
    var prompt: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.footnote).foregroundStyle(C.faint)
            TextField(LocalizedStringKey(prompt), text: $text)
                .font(.subheadline).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.footnote).foregroundStyle(C.faint).frame(width: 30, height: 36) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 11).padding(.trailing, text.isEmpty ? 11 : 2)
        .frame(height: 38)
        .background(C.field, in: RoundedRectangle(cornerRadius: 10))
    }
}
/// A state in a word, on its own colour.
struct Pill: View {
    var text: String
    var ink: Color
    var back: Color
    var body: some View {
        Text(text).font(.caption2.weight(.semibold)).foregroundStyle(ink).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3).background(back, in: Capsule())
    }
}
/// The mark on a file or folder an agent is busy with: a colour, and words so colour is not the only sign.
struct HeatMark: View {
    @Environment(AppModel.self) private var app
    var heat: Heat
    var body: some View {
        let t = app.prefs.color(heat.kind)
        HStack(spacing: 5) {
            Circle().fill(t.color).frame(width: 7, height: 7)
            if heat.kind == .waiting { Text("\(heat.count)").font(.caption.weight(.semibold)).foregroundStyle(t.color) }
        }
        .accessibilityLabel(heat.words)
    }
}
/// A bar that fills up, for limits and progress.
struct Meter: View {
    var part: Double
    var color: Color = C.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(C.raised)
                Capsule().fill(color).frame(width: max(part > 0 ? 4 : 0, g.size.width * min(1, part)))
            }
        }
        .frame(height: 7)
    }
}
struct Heading: View {
    var text: String
    var color = C.faint
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 18).padding(.bottom, 4)
    }
}
struct Fact: View {
    var name: String
    var value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(C.faint)
            Spacer(minLength: 12)
            Text(value).foregroundStyle(C.ink).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.footnote)
        .padding(.vertical, 3)
    }
}

extension View {
    /// A row of a list that fills the width. Every other one is shaded, unless that is turned off.
    func listRow(_ n: Int, _ prefs: Prefs, busy: Tint? = nil, picked: Bool = false) -> some View {
        self.padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: prefs.v.rows.height, alignment: .leading)
            .background(picked ? C.accentSoft : busy.map { $0.color.opacity(0.09) } ?? (prefs.v.zebra && n % 2 == 1 ? C.stripe : C.card))
            .overlay(alignment: .leading) { if let busy { busy.color.frame(width: 3) } }
            .overlay(alignment: .bottom) { if !prefs.v.zebra { C.line.frame(height: 1) } }
            .contentShape(Rectangle())
    }
}

struct DiffView: View {
    var lines: [DiffLine]
    var limit = 60
    /// The number of the part each line belongs to, for an edit that can be taken in parts.
    var parts: [Int?] = []
    var out: Set<Int> = []
    var toggle: ((Int) -> Void)?
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.prefix(limit).enumerated()), id: \.offset) { i, l in
                if let toggle, let n = part(i), i == 0 || part(i - 1) != n {
                    Button { toggle(n) } label: {
                        Label(out.contains(n) ? "Left out" : "Included", systemImage: out.contains(n) ? "square" : "checkmark.square.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(out.contains(n) ? C.faint : C.accent)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).padding(.horizontal, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                HStack(alignment: .top, spacing: 6) {
                    Text((l.new ?? l.old).map(String.init) ?? "").foregroundStyle(C.faint).frame(width: 30, alignment: .trailing)
                    Text(sign(l.kind)).frame(width: 10)
                    Text(l.text.isEmpty ? " " : l.text).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.monoSmall)
                .foregroundStyle(ink(l.kind))
                .padding(.trailing, 8)
                .padding(.vertical, 2)
                .background(back(l.kind))
                .opacity(part(i).map(out.contains) ?? false ? 0.4 : 1)
            }
            if lines.count > limit {
                Text("\(lines.count - limit) more lines").font(.caption).foregroundStyle(C.faint).padding(8)
            }
        }
        .background(C.field, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func part(_ i: Int) -> Int? { parts.indices.contains(i) ? parts[i] : nil }
    private func sign(_ k: DiffLine.Kind) -> String { switch k { case .added: "+"; case .removed: "−"; case .same: " "; case .gap: "⋯" } }
    private func ink(_ k: DiffLine.Kind) -> Color { switch k { case .added: C.ok; case .removed: C.bad; case .same: C.dim; case .gap: C.faint } }
    private func back(_ k: DiffLine.Kind) -> Color { switch k { case .added: C.okSoft; case .removed: C.badSoft; default: Color.clear } }
}
