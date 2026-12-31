import ComicCore
import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    enum Tab { case pages, script, cast }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Sidebar", selection: $editor.sidebar) {
                Text("Pages").tag(Tab.pages)
                Text("Script").tag(Tab.script)
                Text("Cast").tag(Tab.cast)
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 12).padding(.vertical, 8)
            switch editor.sidebar {
            case .pages: PageList(editor: editor)
            case .script: ScriptPane(editor: editor)
            case .cast: CastPane(editor: editor, casting: casting)
            }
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
                Button {
                    editor.addPage()
                } label: {
                    Label("Add Page", systemImage: "plus")
                }
                Spacer()
                Menu {
                    if editor.comic.front == nil { Button("Add Cover") { editor.putOn(.cover) } }
                    if editor.comic.back == nil { Button("Add Back Cover") { editor.putOn(.back) } }
                    if editor.comic.front == nil || editor.comic.back == nil { Divider() }
                    Button("Duplicate Page") { editor.duplicatePage() }
                    Button("Delete Page", role: .destructive) { editor.deletePage() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuIndicator(.hidden).fixedSize().accessibilityLabel("More page actions")
            }
            .buttonStyle(.borderless).menuStyle(.borderlessButton)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.bar)
        }
        .onAppear { thumbs.refresh(editor.comic, editor.store) }
        .onChange(of: editor.comic) { _, c in thumbs.refresh(c, editor.store) }
    }

    private func row(_ i: Int, _ page: Page) -> some View {
        let on = i == editor.pageIndex
        let ratio = editor.comic.size.width / editor.comic.size.height
        return Button {
            editor.pageIndex = i
        } label: {
            VStack(spacing: 5) {
                Group { if let t = thumbs.images[page.id] { Image(nsImage: t).resizable() } else { Rectangle().fill(.white) } }
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: ratio > 1.4 ? 170 : 118, maxHeight: 190)
                    .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                    .overlay { if on { Rectangle().inset(by: -3).stroke(Color(nsColor: .pencil), lineWidth: 2.5) } }
                Text(editor.comic.storyPage(i).map { "\($0 + 1)" } ?? editor.comic.name(of: i))
                    .font(.callout.monospacedDigit()).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if target == i { Capsule().fill(Color(nsColor: .pencil)).frame(height: 3).padding(.horizontal, 20) } }
        .draggable("page:\(i)")
        .dropDestination(for: String.self) { items, _ in
            drop(items, i)
        } isTargeted: {
            target = $0 ? i : (target == i ? nil : target)
        }
        .contextMenu {
            Button("Duplicate Page") {
                editor.pageIndex = i
                editor.duplicatePage()
            }
            Button("Delete Page") { editor.deletePage(i) }
        }
        .accessibilityLabel(editor.comic.name(of: i)).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func drop(_ items: [String], _ to: Int) -> Bool {
        target = nil
        guard let s = items.first, s.hasPrefix("page:"), let from = Int(s.dropFirst(5)), editor.comic.pages.indices.contains(from) else {
            return false
        }
        editor.movePage(from, before: to)
        return true
    }
}

/// Everybody in the comic. Their cards can be dragged onto the page.
struct CastPane: View {
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    @State private var isOver = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                let room = g.size.width - 28
                let across = max(1, Int((room + 12) / 128))
                let width = ((room - 12 * CGFloat(across - 1)) / CGFloat(across)).rounded(.down)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if editor.comic.cast.isEmpty {
                            Text(
                                "Add whoever is in your comic. Drop photos here, and everybody is cut out of them. Then drag them onto the page."
                            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        CastingNews(casting: casting)
                        Strangers(editor: editor, casting: casting)
                        CastCards(editor: editor, casting: casting, width: max(80, width), across: across)
                        DrawnCast(editor: editor)
                        KnownPeople(casting: casting)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !editor.comic.cast.isEmpty {
                Button {
                    editor.stageCast()
                } label: {
                    Text(
                        editor.selectedPanels.isEmpty
                            ? "Place in Empty Panels" : editor.selectedPanels.count == 1 ? "Place in This Panel" : "Place in These Panels"
                    ).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(12).background(.bar)
                .help("Places everybody the way the script has it, in front of drawn places")
            }
        }
        .overlay { if isOver { Rectangle().strokeBorder(Color(nsColor: .pencil), lineWidth: 3).allowsHitTesting(false) } }
        .onDrop(of: [.fileURL, .image], isTargeted: $isOver) { items in
            PictureSource.read(items) { casting.take($0) }
            return true
        }
        .onAppear { casting.look() }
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
                    Text(Self.example).font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(.tertiary).padding(.horizontal, 14).padding(
                        .top, 6
                    ).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if script.lineCount > 0 || !script.pages.isEmpty {
                    let words = [
                        (script.pages.count, "page"), (script.pages.reduce(0) { $0 + $1.panels.count }, "panel"),
                        (script.lineCount, "line"),
                    ].map { "\($0) \($1)\($0 == 1 ? "" : "s")" }
                    Text(words.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                    let story = editor.comic.story.map { editor.comic.pages[$0] }
                    if script.pages.count > story.count || story.allSatisfy({ $0.elements.isEmpty && $0.isEmpty }) {
                        Button {
                            editor.buildPagesFromScript()
                        } label: {
                            Text("Build Pages").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                            .help("Lay out a page for every page in the script and place its words")
                    } else {
                        Button {
                            editor.letterPages()
                        } label: {
                            Text("Letter Pages").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                            .help("Place the script’s words on the pages, replacing the balloons that are there")
                    }
                } else if editor.comic.script.isEmpty {
                    Button {
                        editor.change("Edit Script") { $0.script = Self.example + "\n" }
                    } label: {
                        Text("Start from This Example").frame(maxWidth: .infinity)
                    }
                }
                Button {
                    NSApp.sendAction(#selector(ComicWindowController.openAssistant(_:)), to: nil, from: nil)
                } label: {
                    Label("Write with AI", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
            }
            .controlSize(.large).padding(12).background(.bar)
        }
    }
}
