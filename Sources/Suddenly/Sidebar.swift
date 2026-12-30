import ComicCore
import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @ObservedObject var editor: Editor
    enum Tab { case pages, script }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Sidebar", selection: $editor.sidebar) { Text("Pages").tag(Tab.pages); Text("Script").tag(Tab.script) }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 12).padding(.vertical, 8)
            if editor.sidebar == .pages { PageList(editor: editor) } else { ScriptPane(editor: editor) }
        }
    }
}

struct PageList: View {
    @ObservedObject var editor: Editor
    @StateObject private var thumbs = PageThumbs()
    @State private var target: Int?

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(editor.comic.pages.enumerated()), id: \.element.id) { i, page in
                        row(i, page).id(page.id)
                    }
                    Color.clear.frame(height: 40).dropDestination(for: String.self) { items, _ in drop(items, editor.comic.pages.count) }
                }
                .padding(.vertical, 6)
            }
            .onChange(of: editor.pageIndex) { _, _ in withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo(editor.page.id) } }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { editor.addPage() } label: { Label("Add Page", systemImage: "plus") }
                Spacer()
                Menu {
                    Button("Duplicate Page") { editor.duplicatePage() }
                    Button("Delete Page", role: .destructive) { editor.deletePage() }
                } label: { Image(systemName: "ellipsis.circle") }.menuIndicator(.hidden).fixedSize().accessibilityLabel("More page actions")
            }
            .buttonStyle(.borderless).menuStyle(.borderlessButton)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.bar)
        }
        .onAppear { thumbs.refresh(editor.comic, editor.store) }
        .onChange(of: editor.comic) { _, c in thumbs.refresh(c, editor.store) }
    }

    private func row(_ i: Int, _ page: Page) -> some View {
        let on = i == editor.pageIndex, ratio = editor.comic.size.width / editor.comic.size.height
        return Button { editor.pageIndex = i } label: {
            VStack(spacing: 5) {
                Group { if let t = thumbs.images[page.id] { Image(nsImage: t).resizable() } else { Rectangle().fill(.white) } }
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: ratio > 1.4 ? 170 : 118, maxHeight: 190)
                    .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                    .overlay { if on { Rectangle().inset(by: -3).stroke(Color(nsColor: .pencil), lineWidth: 2.5) } }
                Text("\(i + 1)").font(.callout.monospacedDigit()).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if target == i { Capsule().fill(Color(nsColor: .pencil)).frame(height: 3).padding(.horizontal, 20) } }
        .draggable("page:\(i)")
        .dropDestination(for: String.self) { items, _ in drop(items, i) } isTargeted: { target = $0 ? i : (target == i ? nil : target) }
        .contextMenu {
            Button("Duplicate Page") { editor.pageIndex = i; editor.duplicatePage() }
            Button("Delete Page") { editor.deletePage(i) }
        }
        .accessibilityLabel("Page \(i + 1)").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func drop(_ items: [String], _ to: Int) -> Bool {
        target = nil
        guard let s = items.first, s.hasPrefix("page:"), let from = Int(s.dropFirst(5)), editor.comic.pages.indices.contains(from) else { return false }
        editor.movePage(from, before: to); return true
    }
}

struct ScriptPane: View {
    @ObservedObject var editor: Editor
    static let example = """
    PAGE 1

    PANEL 1: Night. A lighthouse in the rain.
    CAPTION: The light had been dark for nine years.

    PANEL 2: Ana looks up, soaked.
    ANA: Then who is *that*?
    SFX: KRAKOOM
    """

    var body: some View {
        let script = Script(parsing: editor.comic.script)
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                ScriptEditor(editor: editor)
                if editor.comic.script.isEmpty {
                    Text(Self.example).font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(.tertiary).padding(.horizontal, 14).padding(.top, 6).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if script.lineCount > 0 || !script.pages.isEmpty {
                    let words = [(script.pages.count, "page"), (script.pages.reduce(0) { $0 + $1.panels.count }, "panel"), (script.lineCount, "line")].map { "\($0) \($1)\($0 == 1 ? "" : "s")" }
                    Text(words.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                    if script.pages.count > editor.comic.pages.count || editor.comic.pages.allSatisfy({ $0.elements.isEmpty && $0.root.panels.allSatisfy { $0.picture == nil } }) {
                        Button { editor.buildPagesFromScript() } label: { Text("Build Pages").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                            .help("Lay out a page for every page in the script and place its words")
                    } else {
                        Button { editor.letterPages() } label: { Text("Letter Pages").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                            .help("Place the script’s words on the pages, replacing the balloons that are there")
                    }
                } else if editor.comic.script.isEmpty {
                    Button { editor.change("Edit Script") { $0.script = Self.example + "\n" } } label: { Text("Start from This Example").frame(maxWidth: .infinity) }
                }
                Button { NSApp.sendAction(#selector(ComicWindowController.openAssistant(_:)), to: nil, from: nil) } label: { Label("Write with AI", systemImage: "sparkles").frame(maxWidth: .infinity) }
            }
            .controlSize(.large).padding(12).background(.bar)
        }
    }
}
