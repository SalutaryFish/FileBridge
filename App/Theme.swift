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
    static let accent = pair(0x4A41D4, 0xADA8FF)
    static let accentSoft = pair(0xEAE8FD, 0x2B2848)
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

/// The title row every tab shares.
struct PageTitle: View {
    @Environment(AppModel.self) private var app
    var title: String
    var detail: String
    /// Buttons on the right, for screens that have their own.
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 4) {
            if app.tab == nil, app.previous != nil {
                IconButton(icon: "chevron.left", label: "Back") { withAnimation(.nav) { app.back() } }
            } else {
                IconButton(icon: "sidebar.left", label: "Chats") { withAnimation(.nav) { app.drawer = 1 } }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).foregroundStyle(C.ink)
                Text(detail).font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            if let trailing { trailing }
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
    }
}

struct DiffView: View {
    var lines: [DiffLine]
    var limit = 60
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.prefix(limit).enumerated()), id: \.offset) { _, l in
                HStack(alignment: .top, spacing: 8) {
                    Text(sign(l.kind)).frame(width: 10)
                    Text(l.text.isEmpty ? " " : l.text).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.monoSmall)
                .foregroundStyle(ink(l.kind))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(back(l.kind))
            }
            if lines.count > limit {
                Text("\(lines.count - limit) more lines").font(.caption).foregroundStyle(C.faint).padding(8)
            }
        }
        .background(C.field, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func sign(_ k: DiffLine.Kind) -> String { switch k { case .added: "+"; case .removed: "−"; case .same: " "; case .gap: "⋯" } }
    private func ink(_ k: DiffLine.Kind) -> Color { switch k { case .added: C.ok; case .removed: C.bad; case .same: C.dim; case .gap: C.faint } }
    private func back(_ k: DiffLine.Kind) -> Color { switch k { case .added: C.okSoft; case .removed: C.badSoft; default: Color.clear } }
}
