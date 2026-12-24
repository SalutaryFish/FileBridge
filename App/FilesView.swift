import SwiftUI
import UIKit
import QuickLook

// MARK: - Files

struct FileView: View {
    @Environment(AppModel.self) private var app
    var place: UUID
    var path: String
    @State private var shown = Shown.loading
    @State private var copy: URL?
    @State private var info = ""
    @State private var tables: [String] = []
    @State private var table: String?
    @State private var offset = 0
    @State private var finder = TextFinder()
    @State private var editing = false
    @State private var text = ""
    /// What the file held when it was opened. Saving over anything newer is refused.
    @State private var sha = ""
    @State private var saved = ""
    @State private var canEdit = false

    enum Shown { case loading, text(String), preview(URL), problem(String) }
    private static let rowsPerPage = 200
    /// Past this much text the text view slows down. The whole file stays in Share.
    private static let textLimit = 3_000_000

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: Files.name(path), detail: editing && text != saved ? "Not saved yet" : info.isEmpty ? path : info, warn: editing && text != saved, trailing: AnyView(buttons))
            if let kept = app.unsaved[key] { lost(kept) }
            if let h = app.heat(place, path), h.kind != .fresh {
                HStack(spacing: 8) { HeatMark(heat: h); Text(h.words); Spacer(); if h.kind == .waiting { Button("Review") { app.history { ($0.show, $0.place, $0.path) = (.waiting, place, path) } }.foregroundStyle(C.accent) } }
                    .font(.footnote.weight(.medium)).foregroundStyle(app.prefs.color(h.kind).color).padding(.horizontal, 14).frame(height: 36).background(app.prefs.color(h.kind).soft)
            }
            if !tables.isEmpty { tablePicker }
            switch shown {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .text(let t):
                TextPane(text: editing ? text : t, finder: finder, size: app.prefs.v.editorText, edit: editing ? { text = $0 } : nil)
            case .preview(let url): PreviewPane(url: url)
            case .problem(let p):
                Text(p).font(.subheadline).foregroundStyle(C.bad).padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        // Again when an agent changed it, but never under your fingers.
        .task(id: shows ? app.version : -1) { if case .loading = shown { await load() } else if shows, !editing { await load() } }
        .onDisappear {
            if editing { save() }
            if let copy { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
        }
    }
    private var key: String { AppModel.key(place, path) }
    private var shows: Bool { app.page.screen == .file(place: place, path: path) }

    // MARK: Editing

    /// Leaving saves too, so going back never costs you anything.
    private func save(_ then: (() -> Void)? = nil) {
        guard text != saved else { then?(); return }
        let new = text, was = sha, app = app, key = key
        Task {
            do {
                sha = try await app.saveText(place, path, new, was: was)
                saved = new
                if case .text = shown { shown = .text(new) }
                then?()
            } catch {
                app.unsaved[key] = new
                app.notice = AppModel.words(error)
                editing = false
                await load()
            }
        }
    }
    private func lost(_ kept: String) -> some View {
        HStack(spacing: 14) {
            Text("Your last text was not saved").foregroundStyle(C.wait).lineLimit(1)
            Spacer()
            Button("Copy it") { UIPasteboard.general.string = kept; app.unsaved[key] = nil; app.notice = "Copied." }.foregroundStyle(C.accent)
            Button("Drop it") { app.unsaved[key] = nil }.foregroundStyle(C.dim)
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 14).frame(height: 40).background(C.waitSoft)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            if editing {
                IconButton(icon: "arrow.uturn.backward", label: "Undo typing") { finder.view?.undoManager?.undo() }
                IconButton(icon: "arrow.uturn.forward", label: "Redo typing") { finder.view?.undoManager?.redo() }
                Button("Done") { save { editing = false } }.font(.subheadline.weight(.semibold)).foregroundStyle(C.accent).frame(minWidth: 56, minHeight: 44)
            } else if case .text = shown {
                IconButton(icon: "magnifyingglass", label: "Find") { finder.show() }
                if canEdit { IconButton(icon: "pencil", label: "Edit") { if case .text(let t) = shown { (text, saved, editing) = (t, t, true) } } }
            }
            if !editing { IconButton(icon: "info.circle", label: "Details") { withAnimation(.nav) { app.right = 1 } } }
            if let copy, !editing {
                ShareLink(item: copy) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Share or open in another app")
            }
        }
    }

    /// Databases: one table at a time, a page of rows at a time.
    private var tablePicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip("Tables", table == nil) { table = nil; offset = 0 }
                ForEach(tables, id: \.self) { t in chip(t, table == t) { table = t; offset = 0 } }
                if table != nil {
                    chip("Next \(Self.rowsPerPage)", false) { offset += Self.rowsPerPage }
                    if offset > 0 { chip("Back to the start", false) { offset = 0 } }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .onChange(of: table) { Task { await showTable() } }
        .onChange(of: offset) { Task { await showTable() } }
    }
    private func chip(_ title: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(on ? C.onInk : C.ink).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 32)
                .background(on ? C.accent : C.raised, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        do {
            let (data, stamp) = try await app.look(place, path)
            info = "\(Files.size(stamp.size)), changed \(app.prefs.date(stamp.modified))"
            if stamp.sha == sha { return }
            sha = stamp.sha
            if let copy { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
            copy = try Files.copy(data, named: Files.name(path))
            let format = FileFormat.detect(data)
            switch format {
            case .text, .xmlPlist, .binaryPlist:
                let text = try Codec.text(data, format)
                canEdit = text.count <= Self.textLimit
                shown = .text(text.count > Self.textLimit
                    ? String(text.prefix(Self.textLimit)) + "\n\n(The rest is too long to show here. Share opens the whole file.)"
                    : text)
            case .sqlite:
                let summary = try await describe(nil)
                tables = Files.tables(in: summary)
                shown = .text(summary)
            case .binary:
                shown = copy.map { .preview($0) } ?? .problem("This file could not be shown.")
            }
        } catch {
            shown = .problem(AppModel.words(error))
        }
    }
    private func showTable() async {
        do { shown = .text(try await describe(table)) } catch { shown = .problem(AppModel.words(error)) }
    }
    /// Reads a fresh copy each time, with the write-ahead log, so rows saved a moment ago are there.
    private func describe(_ table: String?) async throws -> String {
        let main = try await app.look(place, path).data
        let wal = try? await app.look(place, path + "-wal").data
        return try Database.describe(main: main, wal: wal, table: table, offset: offset, rows: Self.rowsPerPage)
    }
}

// MARK: - Pieces

enum Files {
    static func name(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }

    static func size(_ n: Int) -> String { Int64(n).formatted(.byteCount(style: .file)) }
    /// The name, with or without its ending.
    static func title(_ e: FileEntry, _ v: PrefValues) -> String {
        let n = name(e.path)
        guard !v.endings, e.kind == .file, !n.hasPrefix(".") else { return n }
        return (n as NSString).deletingPathExtension
    }
    static func kind(_ e: FileEntry) -> String {
        switch e.kind { case .folder: return "Folder"; case .link: return "Link"; case .file: break }
        switch icon(e) {
        case "photo": return "Picture"; case "film": return "Video"; case "waveform": return "Sound"; case "doc.richtext": return "PDF"; case "doc.zipper": return "Archive"
        case "curlybraces": return "Data"; case "cylinder": return "Database"; case "chevron.left.forwardslash.chevron.right": return "Code"
        default:
            let e = (e.path as NSString).pathExtension.lowercased()
            return ["", "txt", "md", "rtf", "log", "doc", "docx", "pages", "csv"].contains(e) ? "Text" : e.uppercased()
        }
    }
    static func sorted(_ l: [FileEntry], _ v: PrefValues) -> [FileEntry] {
        // The parts to compare are worked out once each, as a folder can hold thousands.
        let keyed = l.map { (e: $0, name: name($0.path), kind: v.sort == .kind ? kind($0) : "") }
        return keyed.sorted { a, b in
            if v.foldersFirst, (a.e.kind == .folder) != (b.e.kind == .folder) { return a.e.kind == .folder }
            let by: ComparisonResult = switch v.sort {
            case .name: .orderedSame
            case .changed: a.e.modified.compare(b.e.modified)
            case .created: (a.e.created ?? .distantPast).compare(b.e.created ?? .distantPast)
            case .size: a.e.size < b.e.size ? .orderedAscending : a.e.size > b.e.size ? .orderedDescending : .orderedSame
            case .kind: a.kind.compare(b.kind)
            }
            if by != .orderedSame { return (by == .orderedAscending) != v.down }
            let n = a.name.localizedStandardCompare(b.name)
            return v.sort == .name && v.down ? n == .orderedDescending : n == .orderedAscending
        }.map(\.e)
    }

    static func icon(_ e: FileEntry) -> String {
        switch e.kind {
        case .folder: return "folder.fill"
        case .link: return "link"
        case .file: break
        }
        switch (name(e.path) as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp": return "photo"
        case "mov", "mp4", "m4v": return "film"
        case "mp3", "m4a", "wav", "aac", "flac": return "waveform"
        case "pdf": return "doc.richtext"
        case "zip", "ipa", "gz", "tar", "aar": return "doc.zipper"
        case "plist", "json", "xml", "yml", "yaml", "toml": return "curlybraces"
        case "sqlite", "db", "sqlite3", "store": return "cylinder"
        case "swift", "js", "ts", "py", "sh", "c", "h", "m", "html", "css": return "chevron.left.forwardslash.chevron.right"
        default: return "doc.text"
        }
    }

    /// A private copy in the app's temporary folder, for Share and Quick Look. The viewer removes it.
    static func copy(_ data: Data, named name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "view/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: name.isEmpty ? "file" : name)
        try data.write(to: url, options: .completeFileProtection)
        return url
    }

    /// Table names from Database.describe's summary: one "name (n rows): …" line each.
    static func tables(in summary: String) -> [String] {
        summary.split(separator: "\n").dropFirst().compactMap { line in
            if let r = line.range(of: " (") { return String(line[..<r.lowerBound]) }
            if let r = line.range(of: ": cannot be read") { return String(line[..<r.lowerBound]) }
            return nil
        }
    }

    /// Copies left by a viewer that never closed, as when the app was stopped.
    static func clearOldCopies() {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "view"))
    }
}

/// Opens the text view's own find bar from a button, as a phone has no Command-F.
@MainActor final class TextFinder {
    weak var view: UITextView?
    func show() { view?.findInteraction?.presentFindNavigator(showingReplace: false) }
}

/// Plain text, selectable and searchable, and editable when asked. UITextView keeps a long file smooth where Text would not.
struct TextPane: UIViewRepresentable {
    var text: String
    var finder: TextFinder
    var size = 12
    var edit: ((String) -> Void)?
    func makeCoordinator() -> Typed { Typed() }
    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isFindInteractionEnabled = true
        v.textColor = .label
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 30, right: 10)
        v.alwaysBounceVertical = true
        v.dataDetectorTypes = []
        // Code and settings files must keep the characters that were typed.
        v.autocorrectionType = .no
        v.autocapitalizationType = .none
        v.smartQuotesType = .no
        v.smartDashesType = .no
        v.keyboardDismissMode = .interactive
        v.delegate = context.coordinator
        finder.view = v
        return v
    }
    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.edit = edit
        if v.text != text { v.text = text; v.contentOffset = .zero }
        if context.coordinator.size != size { context.coordinator.size = size; v.font = .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular) }
        if v.isEditable != (edit != nil) { v.isEditable = edit != nil; if edit != nil { v.becomeFirstResponder() } else { v.resignFirstResponder() } }
        finder.view = v
    }
    final class Typed: NSObject, UITextViewDelegate {
        var edit: ((String) -> Void)?
        var size = 0
        func textViewDidChange(_ v: UITextView) { edit?(v.text) }
    }
}

/// Anything else, as Apple's Quick Look shows it: pictures, PDFs, video, documents.
struct PreviewPane: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> FilePreview { FilePreview(url: url) }
    func updateUIViewController(_ c: FilePreview, context: Context) {
        if c.url != url { c.url = url; c.reloadData() }
    }
}

final class FilePreview: QLPreviewController, QLPreviewControllerDataSource {
    var url: URL
    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
        dataSource = self
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    nonisolated func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    nonisolated func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        MainActor.assumeIsolated { url as NSURL }
    }
}
