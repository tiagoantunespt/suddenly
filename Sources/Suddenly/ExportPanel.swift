import AppKit
import ComicCore
import SwiftUI
import UniformTypeIdentifiers

/// The save dialog for finished comics.
@MainActor
enum ExportPanel {
    final class Options: ObservableObject {
        @Published var format = Exporter.Format.pdf
        @Published var fine = 1
        @Published var thisPageOnly = false
        var reveal = true
        /// Pixels per point.
        var scale: CGFloat { [2, 300 / 72, 600 / 72][fine] }
    }

    private struct Choices: View {
        @ObservedObject var o: Options
        var comic: Comic
        private static let wide: CGFloat = 244
        private var pages: Int { comic.pages.count }
        private var note: String {
            Paperback.obstacle(comic)
                ?? "Two PDFs: the pages, and one wide cover with the spine. When Amazon asks, the size is \(comic.size.inches), with bleed."
        }
        var body: some View {
            Form {
                Picker("Format:", selection: $o.format) { ForEach(Exporter.Format.allCases, id: \.self) { Text($0.name).tag($0) } }
                Picker("Pictures:", selection: $o.fine) {
                    Text("For screens (144 dpi)").tag(0)
                    Text("For print (300 dpi)").tag(1)
                    Text("Very large (600 dpi)").tag(2)
                }
                if o.format == .paperback {
                    Text(note).font(.callout).foregroundStyle(.secondary).frame(width: Self.wide, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else if pages > 1 {
                    Picker("Pages:", selection: $o.thisPageOnly) {
                        Text("All \(pages) pages").tag(false)
                        Text("This page only").tag(true)
                    }
                }
                // As wide as a note, so that nothing moves sideways when somebody picks another format.
                Color.clear.frame(width: Self.wide, height: 1)
            }
            // The dialog doesn't grow with what is in it either, so there is always room for the longest note.
            .frame(width: 330, height: 116, alignment: .top).padding(.vertical, 14)
        }
    }

    private static var changes: Any?

    static func show(for editor: Editor, over window: NSWindow) {
        let panel = NSSavePanel()
        let o = Options()
        let name = editor.comic.title.isEmpty ? "Untitled" : editor.comic.title
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.accessoryView = NSHostingView(rootView: Choices(o: o, comic: editor.comic))
        func types() {
            // Several PNGs go into a folder, and so do the two halves of a book.
            let folder = o.format == .paperback || o.format == .png && !o.thisPageOnly && editor.comic.pages.count > 1
            panel.allowedContentTypes =
                o.format == .pdf ? [.pdf] : o.format == .cbz ? [UTType(filenameExtension: "cbz") ?? .zip] : folder ? [.folder] : [.png]
        }
        types()
        changes = o.objectWillChange.receive(on: RunLoop.main).sink { _ in types() }
        panel.beginSheetModal(for: window) { answer in
            changes = nil
            guard answer == .OK, let url = panel.url else { return }
            export(editor, o, to: url)
        }
    }

    static func export(_ editor: Editor, _ o: Options, to url: URL) {
        var comic = editor.comic
        if o.thisPageOnly, o.format != .paperback { comic.pages = [editor.page] }
        let exporter = Exporter(comic, store: editor.store)
        let format = o.format
        let scale = o.scale
        editor.run("Exporting") { report in
            try await Task.detached(priority: .userInitiated) {
                let step: (Double) -> Void = { p in Task { @MainActor in report(p) } }
                switch format {
                case .pdf: try exporter.pdf(dpi: scale * 72, progress: step).write(to: url, options: .atomic)
                case .cbz: try exporter.cbz(scale: scale, progress: step).write(to: url, options: .atomic)
                case .paperback: try Paperback(exporter.comic, store: exporter.store, dpi: scale * 72).write(to: url, progress: step)
                case .png:
                    let many = exporter.comic.pages.count > 1
                    if many { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
                    for (i, page) in exporter.comic.pages.enumerated() {
                        try Task.checkCancellation()
                        guard let image = exporter.bitmap(page, scale: scale), let data = Exporter.png(image) else {
                            throw Exporter.Failure.couldNotDraw
                        }
                        try data.write(
                            to: many ? url.appendingPathComponent("\(url.lastPathComponent) \(exporter.number(i)).png") : url,
                            options: .atomic)
                        step(Double(i + 1) / Double(exporter.comic.pages.count))
                    }
                }
            }.value
            editor.say("Exported \(url.lastPathComponent).")
            if o.reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }
}
