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
        var pages: Int
        var body: some View {
            Form {
                Picker("Format:", selection: $o.format) { ForEach(Exporter.Format.allCases, id: \.self) { Text($0.name).tag($0) } }
                Picker("Pictures:", selection: $o.fine) {
                    Text("For screens (144 dpi)").tag(0)
                    Text("For print (300 dpi)").tag(1)
                    Text("Very large (600 dpi)").tag(2)
                }
                if pages > 1 {
                    Picker("Pages:", selection: $o.thisPageOnly) {
                        Text("All \(pages) pages").tag(false)
                        Text("This page only").tag(true)
                    }
                }
            }
            .frame(width: 330).padding(.vertical, 14)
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
        panel.accessoryView = NSHostingView(rootView: Choices(o: o, pages: editor.comic.pages.count))
        func types() {
            // Several PNGs go into a folder.
            let folder = o.format == .png && !o.thisPageOnly && editor.comic.pages.count > 1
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
        if o.thisPageOnly { comic.pages = [editor.page] }
        let exporter = Exporter(comic, store: editor.store)
        let format = o.format
        let scale = o.scale
        editor.run("Exporting") { report in
            try await Task.detached(priority: .userInitiated) {
                let step: (Double) -> Void = { p in Task { @MainActor in report(p) } }
                switch format {
                case .pdf: try exporter.pdf(dpi: scale * 72, progress: step).write(to: url, options: .atomic)
                case .cbz: try exporter.cbz(scale: scale, progress: step).write(to: url, options: .atomic)
                case .png:
                    let many = exporter.comic.pages.count > 1
                    if many { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
                    for (i, page) in exporter.comic.pages.enumerated() {
                        try Task.checkCancellation()
                        guard let image = exporter.bitmap(page, scale: scale), let data = Exporter.png(image) else {
                            throw Exporter.Failure.couldNotDraw
                        }
                        try data.write(
                            to: many ? url.appendingPathComponent(String(format: "%@ %03d.png", url.lastPathComponent, i + 1)) : url,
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
