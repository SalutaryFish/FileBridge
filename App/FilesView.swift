import SwiftUI
import UIKit
import QuickLook

// Your own look at your places, without switching to the Files app. The agents' rules and masks do
// not apply here: it is your phone. Links are still never followed, and File-Bridge's own data stays
// closed (see Gate.browse). Each folder and file is a screen, so a back swipe walks up the folders.

// MARK: - Folders

struct FolderView: View {
    @Environment(AppModel.self) private var app
    var place: UUID
    var path: String
    @State private var entries: [FileEntry]?
    @State private var more = false
    @State private var problem: String?

    private var placeName: String { app.gateState.places.first { $0.id == place }?.name ?? "Place" }

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: path.isEmpty ? placeName : Files.name(path), detail: path.isEmpty ? "Your files" : "\(placeName)/\(path)")
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let problem {
                        Text(problem).font(.subheadline).foregroundStyle(C.bad)
                    } else if let entries {
                        if entries.isEmpty { Text("This folder is empty.").font(.subheadline).foregroundStyle(C.dim) }
                        else {
                            LazyVStack(spacing: 0) {
                                ForEach(entries, id: \.path) { e in
                                    row(e)
                                    if e.path != entries.last?.path { C.line.frame(height: 1).padding(.leading, 44) }
                                }
                            }
                            .card(0)
                        }
                        if more { Text("Showing the first \(entries.count) items.").font(.footnote).foregroundStyle(C.faint) }
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(24)
                    }
                }
                .padding(16)
            }
        }
        .task { await load() }
    }

    private func load() async {
        do { let r = try await app.browse(place, path); entries = r.entries; more = r.more }
        catch { problem = AppModel.words(error) }
    }

    private func row(_ e: FileEntry) -> some View {
        Button {
            switch e.kind {
            case .folder: app.go(.folder(place: place, path: e.path))
            case .file: app.go(.file(place: place, path: e.path))
            case .link: app.notice = "\(Files.name(e.path)) is a link. Links are never followed."
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: Files.icon(e))
                    .font(.system(size: 17)).foregroundStyle(e.kind == .folder ? C.accent : C.faint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Files.name(e.path)).font(.subheadline).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                    Text(Files.detail(e)).font(.monoSmall).foregroundStyle(C.faint).lineLimit(1)
                }
                Spacer(minLength: 4)
                if e.kind == .folder { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(C.faint) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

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

    enum Shown { case loading, text(String), preview(URL), problem(String) }
    private static let rowsPerPage = 200
    /// Past this much text the text view slows down. The whole file stays in Share.
    private static let textLimit = 3_000_000

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: Files.name(path), detail: info.isEmpty ? path : info, trailing: AnyView(buttons))
            if !tables.isEmpty { tablePicker }
            switch shown {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .text(let t): TextPane(text: t, finder: finder)
            case .preview(let url): PreviewPane(url: url)
            case .problem(let p):
                Text(p).font(.subheadline).foregroundStyle(C.bad).padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .task { await load() }
        .onDisappear { if let copy { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) } }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            if case .text = shown { IconButton(icon: "magnifyingglass", label: "Find") { finder.show() } }
            if let copy {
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
            info = "\(Int64(stamp.size).formatted(.byteCount(style: .file))), changed \(stamp.modified.formatted(.relative(presentation: .named)))"
            copy = try Files.copy(data, named: Files.name(path))
            let format = FileFormat.detect(data)
            switch format {
            case .text, .xmlPlist, .binaryPlist:
                let text = try Codec.text(data, format)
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

    static func detail(_ e: FileEntry) -> String {
        let when = e.modified.formatted(date: .abbreviated, time: .shortened)
        switch e.kind {
        case .folder: return when
        case .link: return "link, not followed"
        case .file: return "\(Int64(e.size).formatted(.byteCount(style: .file)))  \(when)"
        }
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

/// Plain text, selectable and searchable. UITextView keeps a long file smooth where Text would not.
struct TextPane: UIViewRepresentable {
    var text: String
    var finder: TextFinder
    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isFindInteractionEnabled = true
        v.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        v.textColor = .label
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 30, right: 10)
        v.alwaysBounceVertical = true
        v.dataDetectorTypes = []
        finder.view = v
        return v
    }
    func updateUIView(_ v: UITextView, context: Context) {
        if v.text != text { v.text = text; v.contentOffset = .zero }
        finder.view = v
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
