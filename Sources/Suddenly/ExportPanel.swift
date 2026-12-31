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
        /// The printed book a cover is for.
        @Published var volume = Volume(pages: 0)
        var reveal = true
        /// Pixels per point.
        var scale: CGFloat { [2, 300 / 72, 600 / 72][fine] }
        /// As it is typed: whoever clicks Export doesn't press Return first.
        var pages: String {
            get { volume.pages > 0 ? String(volume.pages) : "" }
            set { volume.pages = newValue.compactMap(\.wholeNumberValue).prefix(4).reduce(0) { $0 * 10 + $1 } }
        }
    }

    private struct Choices: View {
        @ObservedObject var o: Options
        var comic: Comic
        private static let wide: CGFloat = 244
        private var pages: Int { comic.pages.count }
        private var note: String {
            guard o.format == .cover else {
                return Paperback.obstacle(comic)
                    ?? "Two PDFs: the pages, and one wide cover with the spine. When Amazon asks, the size is \(comic.size.inches), with bleed."
            }
            guard o.volume.pages > 0 else {
                return "How many pages does the finished book have, with everything in it? The spine gets as wide as they are thick."
            }
            return o.volume.obstacle(comic.size)
                ?? "One PDF for a book of \(comic.size.inches), with a spine of \(PageSize.short(o.volume.spine)). Amazon prints a barcode at the bottom \(comic.style.rightToLeft ? "left" : "right") of the back."
        }
        var body: some View {
            Form {
                Picker("Format:", selection: $o.format) { ForEach(Exporter.Format.allCases, id: \.self) { Text($0.name).tag($0) } }
                if o.format == .cover {
                    TextField("Pages:", text: $o.pages, prompt: Text("Such as 240")).frame(width: 170)
                    Picker("Printed in:", selection: $o.volume.paper) {
                        ForEach(Volume.Paper.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                } else {
                    Picker("Pictures:", selection: $o.fine) {
                        Text("For screens (144 dpi)").tag(0)
                        Text("For print (300 dpi)").tag(1)
                        Text("Very large (600 dpi)").tag(2)
                    }
                }
                if o.format == .paperback || o.format == .cover {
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
            .frame(width: 330, height: 146, alignment: .top).padding(.vertical, 14)
        }
    }

    private static var changes: Any?

    /// Nobody gets a cover with a spine that is only a guess.
    private final class Guardian: NSObject, NSOpenSavePanelDelegate {
        let o: Options
        init(_ o: Options) { self.o = o }

        func panel(_ sender: Any, validate url: URL) throws {
            guard o.format == .cover, o.volume.pages < 1 else { return }
            throw NSError(
                domain: "Suddenly", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "How many pages does the book have?",
                    NSLocalizedRecoverySuggestionErrorKey:
                        "The spine has to be as wide as the finished book is thick. Count every page in it.",
                ])
        }
    }

    static func show(for editor: Editor, over window: NSWindow, as format: Exporter.Format = .pdf) {
        let panel = NSSavePanel()
        let o = Options()
        o.format = format
        if let v = editor.comic.volume { o.volume = v }
        let name = editor.comic.title.isEmpty ? "Untitled" : editor.comic.title
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.accessoryView = NSHostingView(rootView: Choices(o: o, comic: editor.comic))
        let guardian = Guardian(o)
        panel.delegate = guardian
        func types() {
            // Several PNGs go into a folder, and so do the two halves of a book.
            let folder = o.format == .paperback || o.format == .png && !o.thisPageOnly && editor.comic.pages.count > 1
            panel.allowedContentTypes =
                o.format == .pdf || o.format == .cover
                ? [.pdf] : o.format == .cbz ? [UTType(filenameExtension: "cbz") ?? .zip] : folder ? [.folder] : [.png]
        }
        types()
        changes = o.objectWillChange.receive(on: RunLoop.main).sink { _ in types() }
        panel.beginSheetModal(for: window) { answer in
            changes = nil
            // Panels don't keep whoever they ask.
            withExtendedLifetime(guardian) { panel.delegate = nil }
            guard answer == .OK, let url = panel.url else { return }
            export(editor, o, to: url)
        }
    }

    static func export(_ editor: Editor, _ o: Options, to url: URL) {
        var comic = editor.comic
        let volume = o.volume
        if o.format == .cover {
            // For the next time, since a cover is hardly ever exported once.
            if comic.volume != volume { editor.change("Set Up Printed Book") { $0.volume = volume } }
        } else if o.thisPageOnly, o.format != .paperback {
            comic.pages = [editor.page]
        }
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
                case .cover: try Wrap(exporter.comic, volume, store: exporter.store).pdf().write(to: url, options: .atomic)
                case .png:
                    let many = exporter.comic.pages.count > 1
                    if many { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
                    for (i, page) in exporter.comic.pages.enumerated() {
                        try Task.checkCancellation()
                        guard let image = exporter.bitmap(page, scale: scale), let data = Exporter.png(image, dpi: scale * 72) else {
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
