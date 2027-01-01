import ComicCore
import SwiftUI

struct Inspector: View {
    @ObservedObject var editor: Editor
    var choosePicture: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let b = editor.selectedBalloon {
                    BalloonPane(editor: editor, balloon: b)
                } else if let e = editor.selectedEffect {
                    EffectPane(editor: editor, effect: e)
                } else if let s = editor.selectedSticker {
                    StickerPane(editor: editor, sticker: s)
                } else if editor.selectedElements.count > 1 {
                    ManyPane(editor: editor)
                } else if let p = editor.selectedPanels.first {
                    PanelPane(editor: editor, panel: p, choosePicture: choosePicture)
                } else {
                    PagePane(editor: editor)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .controlSize(.small)
    }
}

// MARK: Parts

struct Part<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct Dial: View {
    var label: String
    var value: Double
    var range: ClosedRange<Double>
    var set: (Double) -> Void
    var body: some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 74, alignment: .leading)
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: set), in: range).labelsHidden()
                .accessibilityLabel(label)
        }
    }
}

/// A label and a pop-up menu, in line with the sliders around them.
struct Choice<Value: Hashable, Options: View>: View {
    var label: String
    @Binding var value: Value
    @ViewBuilder var options: Options
    var body: some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 74, alignment: .leading)
            Picker(label, selection: $value) { options }.labelsHidden().fixedSize()
        }
    }
}

/// The faces that suit comics, with everything else on this Mac one step further in.
struct FontMenu: View {
    var current: String
    var suited: [String]
    var set: (String) -> Void
    private static let others = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") && !$0.hasPrefix("Suddenly") }

    var body: some View {
        HStack(spacing: 8) {
            Text("Font").frame(width: 74, alignment: .leading)
            Menu(current) {
                ForEach(suited, id: \.self) { choice($0) }
                Divider()
                Menu("Other Fonts") { ForEach(Self.others, id: \.self) { choice($0) } }
            }.fixedSize().accessibilityLabel("Font").accessibilityValue(current)
        }
    }
    private func choice(_ f: String) -> some View { Toggle(f, isOn: Binding(get: { f == current }, set: { _ in set(f) })) }
}

struct InkWell: View {
    var label: String
    var ink: Ink?
    var allowsNone = false
    var set: (Ink?) -> Void
    @State private var open = false

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Button {
                open = true
            } label: {
                RoundedRectangle(cornerRadius: 4).fill(ink.map { Color(cgColor: $0.cgColor) } ?? .clear)
                    .overlay {
                        if ink == nil {
                            Path {
                                $0.move(to: CGPoint(x: 2, y: 16))
                                $0.addLine(to: CGPoint(x: 34, y: 2))
                            }.stroke(.red, lineWidth: 1.5)
                        }
                    }
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.primary.opacity(0.25)) }
                    .frame(width: 36, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(label)
            .popover(isPresented: $open, arrowEdge: .leading) {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 6), count: 6), spacing: 6) {
                        ForEach(Ink.palette, id: \.self) { c in
                            Button {
                                set(c)
                                open = false
                            } label: {
                                RoundedRectangle(cornerRadius: 5).fill(Color(cgColor: c.cgColor)).frame(width: 26, height: 26)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 5).strokeBorder(
                                            c == ink ? Color(nsColor: .pencil) : .primary.opacity(0.2), lineWidth: c == ink ? 2.5 : 1)
                                    }
                            }.buttonStyle(.plain)
                        }
                    }
                    HStack {
                        ColorPicker(
                            "Other color",
                            selection: Binding(
                                get: { Color(cgColor: (ink ?? .white).cgColor) },
                                set: { new in
                                    if let c = NSColor(new).usingColorSpace(.sRGB) {
                                        set(Ink(c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent))
                                    }
                                }))
                        if allowsNone {
                            Spacer()
                            Button("None") {
                                set(nil)
                                open = false
                            }
                        }
                    }
                }.padding(12)
            }
        }
    }
}

/// A button showing a small drawing of what it does.
struct Tile<Content: View>: View {
    var name: String
    var on: Bool
    var showsName = true
    var action: () -> Void
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                content
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(
                            on ? Color(nsColor: .pencil) : .primary.opacity(hover ? 0.4 : 0.16), lineWidth: on ? 2.5 : 1)
                    }
                if showsName { Text(name).font(.caption).foregroundStyle(on ? .primary : .secondary).lineLimit(1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(name)
        .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One picture shown in one look.
struct LookThumb: View {
    var asset: String?
    var look: Look
    var store: AssetStore
    @State private var image: CGImage?
    private static let size = CGSize(width: 74, height: 56)
    private static var cache: [String: CGImage] = [:]
    private static let stock: (AssetStore, String) = {
        let s = AssetStore()
        return (s, s.add(SampleComic.swatch())!)
    }()

    var body: some View {
        // The picture lies over the tile, so it never makes the tile wider than its column.
        Rectangle().fill(.quaternary)
            .overlay { if let image { Image(image, scale: 2, label: Text("")).resizable().aspectRatio(contentMode: .fill) } }
            .frame(height: Self.size.height).clipped()
            .task(id: "\(asset ?? "")\(look.rawValue)") {
                let key = "\(asset ?? "")|\(look.rawValue)"
                if let hit = Self.cache[key] {
                    image = hit
                    return
                }
                let (s, id) = asset.map { (store, $0) } ?? Self.stock
                let look = look
                let box = CGRect(origin: .zero, size: Self.size)
                let done = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    let picture = Picture(asset: id, center: s.scene(id).focus)
                    return Inker.shared.render(
                        PictureJob(asset: id, placed: picture.placement(of: s.size(id), in: box), region: box, look: look, scale: 2),
                        from: s)
                }.value
                guard let done else { return }
                Self.cache[key] = done
                // The panel may have moved on to another picture in the meantime.
                if !Task.isCancelled { image = done }
            }
    }
}

struct LookPicker: View {
    var asset: String?
    var store: AssetStore
    var current: Look?
    var pick: (Look) -> Void
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 8) {
            ForEach(Look.allCases, id: \.self) { l in
                Tile(name: l.name, on: current == l, action: { pick(l) }) { LookThumb(asset: asset, look: l, store: store) }
            }
        }
    }
}

/// Draws with the comic renderer inside SwiftUI.
struct Drawing: View {
    var draw: (CGContext, CGSize) -> Void
    var body: some View { Canvas { c, size in c.withCGContext { draw($0, size) } } }
}

func sample(_ elements: [Element], _ ctx: CGContext, _ size: CGSize, _ k: CGFloat, told: Storybook? = nil) {
    var comic = Comic()
    comic.style.storybook = told
    ctx.translateBy(x: size.width / 2, y: size.height / 2)
    ctx.scaleBy(x: k, y: k)
    PageRenderer(comic, store: AssetStore()).drawElements(of: Page(elements: elements), in: ctx, scale: 2)
}

// MARK: Page

struct PagePane: View {
    @ObservedObject var editor: Editor
    private var c: Comic { editor.comic }

    var body: some View {
        if let role = editor.page.role {
            CoverPart(editor: editor, role: role)
        } else {
            Part(title: "Layout") {
                let all = LayoutTemplate.suited(to: c.size)
                let ratio = c.size.width / c.size.height
                let frame = c.frame(of: editor.page)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: ratio > 1.4 ? 3 : 5), spacing: 8) {
                    ForEach(all) { t in
                        Tile(
                            name: "\(t.name), \(t.count) panel\(t.count == 1 ? "" : "s")", on: false, showsName: false,
                            action: { editor.use(t) }
                        ) {
                            LayoutDiagram(root: t.make(size: frame.size, gutter: c.style.gutter), frame: frame, comic: c).aspectRatio(
                                ratio, contentMode: .fit)
                        }
                    }
                }
                HStack {
                    Button("Fit to Pictures") { editor.fitLayoutToPictures() }.help(
                        "Shape the panels so the pictures are cropped as little as possible")
                    Button("Fit, Slanted") { editor.fitLayoutToPictures(dynamic: true) }.help("The same, with slanted gutters")
                }.disabled(editor.page.root.panels.count < 2)
            }
        }
        Part(title: "Look") {
            LookPicker(asset: editor.page.root.panels.compactMap(\.picture?.asset).first, store: editor.store, current: c.style.look) { l in
                editor.change("Change Look") { $0.style.look = l }
            }
        }
        Part(title: "Lettering") {
            FontMenu(current: c.style.letteringFont, suited: LetteringFonts.families) { f in
                editor.change("Change Font") { $0.style.letteringFont = f }
            }
            Dial(label: "Size", value: c.style.letteringSize, range: 6...22) { v in
                editor.change("Lettering Size", merge: "lsize") { $0.style.letteringSize = v }
            }
            // Comic fonts have no small letters to switch to.
            if !LetteringFonts.hasAlternates(c.style.letteringFont) {
                Toggle(
                    "Capitals only",
                    isOn: Binding(get: { c.style.allCaps }, set: { v in editor.change("Capitals") { $0.style.allCaps = v } }))
            }
        }
        StorybookPart(editor: editor)
        Part(title: "Page") {
            Choice(label: "Size", value: Binding(get: { c.size }, set: { s in editor.resize(s) })) {
                ForEach(PageSize.all, id: \.self) { Text($0.name).tag($0) }
                if !PageSize.all.contains(c.size) { Text(c.size.name).tag(c.size) }
            }
            Dial(label: "Gutters", value: c.style.gutter, range: 0...28) { v in editor.restyle("Gutter Width", "gutter") { $0.gutter = v } }
            Dial(label: "Margin", value: c.style.margin, range: 0...64) { v in editor.restyle("Margin", "margin") { $0.margin = v } }
            Dial(label: "Borders", value: c.style.borderWidth, range: 0...7) { v in
                editor.restyle("Border Weight", "border") { $0.borderWidth = v }
            }
            InkWell(label: "Paper", ink: editor.page.paper ?? c.style.paper) { v in
                editor.change("Paper", merge: "paper") {
                    $0.style.paper = v ?? .paper
                    for i in $0.pages.indices { $0.pages[i].paper = nil }
                }
            }
            Toggle(
                "Reads right to left",
                isOn: Binding(get: { c.style.rightToLeft }, set: { v in editor.restyle("Reading Direction", "rtl") { $0.rightToLeft = v } })
            )
        }
    }
}

/// What the cover says, and a way to have it made once more.
private struct CoverPart: View {
    @ObservedObject var editor: Editor
    var role: Page.Role

    var body: some View {
        Part(title: role.name) {
            if role == .cover {
                line("Title", editor.comic.title == "Untitled" ? "" : editor.comic.title, "Untitled") { c, v in
                    c.title = v.isEmpty ? "Untitled" : v
                }
                line("By", editor.comic.author ?? "", "Who made it") { c, v in c.author = v.isEmpty ? nil : v }
                TitleStyles(editor: editor)
            }
            HStack {
                Button("Make It Anew") { editor.putOn(role) }.help("With the title, the people and the pictures there are now")
                Button("Export Cover…") {
                    if let window = editor.window { ExportPanel.show(for: editor, over: window, as: .cover) }
                }.help("The back, the spine and the front in one PDF, for a printed book")
            }
        }
    }

    private func line(_ label: String, _ text: String, _ hint: String, _ set: @escaping (inout Comic, String) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 34, alignment: .leading)
            TextField(
                label,
                text: Binding(get: { text }, set: { v in editor.change("Cover \(label)", merge: "cover-\(label)") { set(&$0, v) } }),
                prompt: Text(hint)
            ).labelsHidden().textFieldStyle(.roundedBorder).controlSize(.regular)
        }
    }
}

/// The title in every kind of letters.
private struct TitleStyles: View {
    @ObservedObject var editor: Editor

    var body: some View {
        TitleTiles(title: editor.comic.title, now: editor.comic.style.titles ?? .comic, across: 2) { editor.entitle(in: $0) }
    }
}

struct TitleTiles: View {
    var title: String, now: TitleStyle, across: Int
    var kinds = TitleStyle.allCases, height: CGFloat = 62
    var pick: (TitleStyle) -> Void

    var body: some View {
        let title = title.isEmpty || title == "Untitled" ? "The Title" : title
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: across), spacing: 8) {
            ForEach(kinds, id: \.self) { kind in
                Tile(name: kind.name, on: kind == now, action: { pick(kind) }) {
                    Drawing { ctx, size in
                        let room = CGSize(width: size.width - 16, height: size.height - 14)
                        sample(kind.sample(title, in: room).map(Element.effect), ctx, size, 1)
                    }.frame(height: height).background(Color(cgColor: Ink(hex: 0x2B3950).cgColor))
                }.help("Sets the title in these letters, light or dark, whichever suits the picture")
            }
        }
    }
}

/// Whether the words go under the pictures, and how they are set there.
private struct StorybookPart: View {
    @ObservedObject var editor: Editor

    var body: some View {
        let story = editor.comic.style.storybook
        Part(title: "Storybook") {
            Toggle("Words under the pictures", isOn: Binding(get: { story != nil }, set: { editor.tellStories($0) })).help(
                "What the captions say goes under the pictures, the way a picture book has it")
            if let story {
                FontMenu(current: story.font, suited: LetteringFonts.bookFamilies) { f in
                    editor.restyle("Change Font", "bookfont") { $0.storybook?.font = f }
                }
                Dial(label: "Size", value: story.size, range: 9...40) { v in
                    editor.restyle("Lettering Size", "booksize") { $0.storybook?.size = v }
                }
                if editor.page.role == nil {
                    if let room = editor.page.words {
                        Dial(label: "Room", value: room, range: Comic.roomForWords) { v in
                            editor.reshape("Room for Words", merge: "room") { $0.words = v }
                        }
                    }
                    Toggle(
                        "Words on this page", isOn: Binding(get: { editor.page.words != nil }, set: { editor.makeRoomForWords($0) })
                    ).help("Without them, the pictures have the whole page")
                }
            }
        }
    }
}

extension Editor {
    /// Keeps room for words under the pictures of this page, or gives it back to them.
    func makeRoomForWords(_ on: Bool) {
        let told = comic.told(on: page)?.id
        reshape(on ? "Make Room for Words" : "Take the Words Out") { page in
            if !on { page.elements.removeAll { $0.id == told } }
            page.words = on ? Comic.roomForWords.lowerBound : nil
        }
    }

    /// Style changes that move panels take the balloons with them on every page.
    func restyle(_ name: String, _ key: String, _ body: (inout ComicStyle) -> Void) {
        change(name, merge: key) { c in c.reshape(store: store) { body(&$0.style) } }
    }
    func resize(_ size: PageSize) { change("Page Size") { c in c.reshape(store: store) { $0.size = size } } }
}

struct LayoutDiagram: View {
    var root: PanelNode
    var frame: CGRect
    var comic: Comic
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / comic.size.width
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            ctx.scaleBy(x: k, y: k)
            for p in PageLayout(
                root, frame: frame, page: comic.bounds, gutter: max(comic.style.gutter, 16), rightToLeft: comic.style.rightToLeft
            ).panels {
                ctx.fill(Path(p.outline.path), with: .color(Color(cgColor: Ink(hex: 0xBFE3F0).cgColor)))
                ctx.stroke(Path(p.outline.path), with: .color(Color(cgColor: Ink(hex: 0x2B2933).cgColor)), lineWidth: 1.1 / k)
            }
        }
    }
}

// MARK: Panel

struct PanelPane: View {
    @ObservedObject var editor: Editor
    var panel: Panel
    var choosePicture: () -> Void

    var body: some View {
        Part(title: editor.selectedPanels.count > 1 ? "\(editor.selectedPanels.count) Panels" : "Picture") {
            HStack {
                Button(panel.picture == nil ? "Choose…" : "Replace…", action: choosePicture)
                Button {
                    NSApp.sendAction(#selector(ComicWindowController.openAssistant(_:)), to: nil, from: nil)
                } label: {
                    Label("Draw with AI", systemImage: "sparkles")
                }
            }
            if let p = panel.picture {
                Dial(label: "Zoom", value: log(p.zoom), range: 0...log(6)) { v in
                    editor.editPanels("Zoom Picture", merge: "zoom-\(panel.id)") { $0.picture?.zoom = exp(v) }
                }
                Toggle(
                    "Flip left to right",
                    isOn: Binding(get: { p.flipped }, set: { v in editor.editPanels("Flip Picture") { $0.picture?.flipped = v } }))
                Toggle(
                    "Subject breaks the border",
                    isOn: Binding(get: { panel.popsOut }, set: { v in editor.editPanels("Break the Border") { $0.popsOut = v } })
                )
                .help("Lifts whoever is in the picture out of the panel")
            }
        }
        if !editor.comic.cast.isEmpty { ScenePart(editor: editor, panel: panel) }
        if let p = panel.picture {
            Part(title: "Look") {
                LookPicker(asset: p.asset, store: editor.store, current: panel.look ?? editor.comic.style.look) { l in
                    editor.editPanels("Change Look") { $0.look = l == editor.comic.style.look ? nil : l }
                }
                if (panel.look ?? editor.comic.style.look) != .original {
                    Dial(label: "Strength", value: panel.lookStrength, range: 0.2...1.6) { v in
                        editor.editPanels("Look Strength", merge: "strength") { $0.lookStrength = v }
                    }
                }
            }
        }
        if panel.picture == nil || panel.popsOut {
            Part(title: "Background") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(Backdrop.Kind.allCases, id: \.self) { k in
                        Tile(
                            name: [
                                "blank": "None", "flat": "Flat", "fade": "Fade", "dots": "Dots", "speed": "Speed lines", "burst": "Burst",
                            ][k.rawValue]!, on: panel.backdrop.kind == k,
                            action: { editor.editPanels("Background") { $0.backdrop.kind = k } }
                        ) {
                            Drawing { ctx, size in
                                var c = Comic(size: PageSize(name: "", width: 74, height: 50))
                                c.style.margin = 0
                                ctx.scaleBy(x: size.width / 74, y: size.height / 50)
                                var b = panel.backdrop
                                b.kind = k
                                PageRenderer(c, store: AssetStore()).draw(
                                    Page(root: .panel(Panel(id: Self.steady, backdrop: b, border: .none))), in: ctx, scale: 2)
                            }.frame(height: 50)
                        }
                    }
                }
                if panel.backdrop.kind != .blank {
                    InkWell(label: "Color", ink: panel.backdrop.front) { v in
                        editor.editPanels("Background Color", merge: "front") { $0.backdrop.front = v ?? .cyan }
                    }
                    if panel.backdrop.kind != .flat {
                        InkWell(label: "Behind", ink: panel.backdrop.back) { v in
                            editor.editPanels("Background Color", merge: "back") { $0.backdrop.back = v ?? .white }
                        }
                    }
                }
            }
        }
        Part(title: "Panel") {
            Choice(label: "Border", value: Binding(get: { panel.border }, set: { v in editor.editPanels("Border") { $0.border = v } })) {
                Text("Ruled").tag(Panel.Border.ink)
                Text("Brush").tag(Panel.Border.brush)
                Text("None").tag(Panel.Border.none)
            }.pickerStyle(.segmented)
            Toggle("Runs off the page", isOn: Binding(get: { panel.bleeds }, set: { v in editor.editPanels("Bleed") { $0.bleeds = v } }))
                .help("Extends the panel to the paper’s edge wherever it touches the margin")
            HStack {
                Button {
                    editor.splitSelected(.across)
                } label: {
                    Label("Top and Bottom", systemImage: "rectangle.split.1x2")
                }
                Button {
                    editor.splitSelected(.down)
                } label: {
                    Label("Sides", systemImage: "rectangle.split.2x1")
                }
            }.help("Split this panel in two").disabled(editor.selectedPanels.count != 1)
        }
        Part(title: "What Happens Here") {
            TextField(
                "Describe the panel",
                text: Binding(
                    get: { panel.note }, set: { v in editor.editPanels("Description", merge: "note-\(panel.id)") { $0.note = v } }),
                axis: .vertical
            )
            .lineLimit(2...6).textFieldStyle(.roundedBorder).controlSize(.regular)
            Text("Used when AI draws this panel. It is never printed.").font(.caption).foregroundStyle(.secondary)
        }
    }
    static let steady = UUID(uuidString: "5DDE0001-0000-4000-8000-000000000001")!
}

// MARK: Balloon

struct BalloonPane: View {
    @ObservedObject var editor: Editor
    var balloon: Balloon

    var body: some View {
        Part(title: "Balloon") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Balloon.Kind.allCases, id: \.self) { k in
                    Tile(
                        name: k.name, on: balloon.kind == k,
                        action: {
                            editor.editBalloon("Change Balloon") {
                                $0.kind = k
                                if !k.isSaid {
                                    $0.tails = []
                                    $0.joinedTo = nil
                                } else if $0.tails.isEmpty && $0.joinedTo == nil {
                                    $0.tails = [Tail(tip: editor.voice(near: $0.center))]
                                }
                            }
                        }
                    ) {
                        Drawing { ctx, size in
                            var b = Balloon(
                                id: PanelPane.steady, kind: k, text: !k.isSaid ? "Later…" : k == .shout ? "Hey!" : "Hm.",
                                center: CGPoint(x: 0, y: k.isSaid ? -7 : 0))
                            if k.isSaid { b.tails = [Tail(tip: CGPoint(x: 9, y: 23), bend: -0.3)] }
                            // In a storybook these are set like the rest of its words.
                            var told = editor.comic.style.storybook
                            told?.size = 14
                            sample([.balloon(b)], ctx, size, k == .shout ? 0.82 : 1.0, told: told)
                        }.frame(height: 54).background(Color(cgColor: Ink(hex: 0xBFE3F0).cgColor))
                    }
                }
            }
        }
        Part(title: "Words") {
            TextField(
                "Words",
                text: Binding(
                    get: { balloon.text }, set: { v in editor.editBalloon("Typing", merge: "typing-\(balloon.id)") { $0.text = v } }),
                axis: .vertical
            )
            .lineLimit(2...8).textFieldStyle(.roundedBorder).controlSize(.regular)
            Text(verbatim: "Put *stars* around a word to stress it.").font(.caption).foregroundStyle(.secondary)
            Dial(label: "Size", value: balloon.scale, range: 0.5...3) { v in
                editor.editBalloon("Lettering Size", merge: "bscale") { $0.scale = v }
            }
            Button("Best Shape for the Words") { editor.editBalloon("Best Shape") { $0.width = nil } }.disabled(balloon.width == nil)
        }
        if balloon.kind.isSaid {
            Part(title: "Tail") {
                if let t = balloon.tails.first {
                    Dial(label: "Curve", value: t.bend, range: -1...1) { v in
                        editor.editBalloon("Tail Curve", merge: "bend") { for i in $0.tails.indices { $0.tails[i].bend = v } }
                    }
                    Dial(label: "Width", value: t.width, range: 0.4...2.2) { v in
                        editor.editBalloon("Tail Width", merge: "twidth") { for i in $0.tails.indices { $0.tails[i].width = v } }
                    }
                }
                HStack {
                    Button("Add Tail") {
                        editor.editBalloon("Add Tail") {
                            $0.tails.append(Tail(tip: CGPoint(x: $0.center.x + ($0.tails.isEmpty ? 14 : -34), y: $0.center.y + 58)))
                        }
                    }
                    Button("Remove Tail") { editor.editBalloon("Remove Tail") { _ = $0.tails.popLast() } }.disabled(balloon.tails.isEmpty)
                }
                if editor.isJoined { Button("Separate from Joined Balloon") { editor.separateSelection() } }
            }
        }
        Part(title: "Colors") {
            // Plain words have nothing behind them unless somebody wants that.
            let plain = balloon.kind == .plain
            InkWell(label: "Fill", ink: balloon.fill ?? (plain ? nil : balloon.defaultFill), allowsNone: plain) { v in
                editor.editBalloon("Balloon Color", merge: "bfill") { $0.fill = v }
            }
            InkWell(label: "Lettering", ink: balloon.textColor ?? .black) { v in
                editor.editBalloon("Lettering Color", merge: "btext") { $0.textColor = v }
            }
        }
    }
}

// MARK: Sound effect

struct EffectPane: View {
    @ObservedObject var editor: Editor
    var effect: SoundEffect

    var body: some View {
        let isTitle = effect.isSetLikeABook
        Part(title: isTitle ? "Letters" : "Sound Effect") {
            TextField(
                isTitle ? "Words" : "Sound",
                text: Binding(get: { effect.text }, set: { v in editor.editEffect("Typing", merge: "typing-\(effect.id)") { $0.text = v } })
            ).textFieldStyle(.roundedBorder).controlSize(.regular)
            if isTitle {
                Toggle(
                    "Capitals only",
                    isOn: Binding(get: { effect.allCaps ?? true }, set: { v in editor.editEffect("Capitals") { $0.allCaps = v } }))
                Toggle("Bold", isOn: Binding(get: { effect.bold ?? true }, set: { v in editor.editEffect("Bold") { $0.bold = v } }))
            } else {
                presets
            }
        }
        Part(title: "Shape") {
            Choice(label: "Warp", value: Binding(get: { effect.shape }, set: { v in editor.editEffect("Warp") { $0.shape = v } })) {
                ForEach(SoundEffect.Shape.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            if effect.shape != .straight {
                Dial(label: "Amount", value: effect.amount, range: 0...1.4) { v in
                    editor.editEffect("Warp Amount", merge: "amount") { $0.amount = v }
                }
            }
            Dial(label: "Size", value: log(effect.size), range: log(10)...log(320)) { v in
                editor.editEffect("Size", merge: "esize") {
                    let k = exp(v) / $0.size
                    $0.size *= k
                    $0.depth *= k
                    $0.outlineWidth *= k
                }
            }
            Dial(label: "Angle", value: effect.rotation, range: -.pi / 2 ... .pi / 2) { v in
                editor.editEffect("Angle", merge: "angle") { $0.rotation = abs(v) < 0.02 ? 0 : v }
            }
            Dial(label: "Depth", value: effect.depth, range: 0...24) { v in editor.editEffect("Depth", merge: "depth") { $0.depth = v } }
            Dial(label: "Outline", value: effect.outlineWidth, range: 0...10) { v in
                editor.editEffect("Outline", merge: "outline") { $0.outlineWidth = v }
            }
            if isTitle {
                Dial(label: "Spacing", value: effect.spacing ?? 0, range: -0.08...0.6) { v in
                    editor.editEffect("Letter Spacing", merge: "spacing") { $0.spacing = abs(v) < 0.01 ? 0 : v }
                }
            }
            FontMenu(current: effect.font, suited: isTitle ? LetteringFonts.titleFamilies : LetteringFonts.effectFamilies) { v in
                editor.editEffect("Font") { $0.font = v }
            }
        }
        Part(title: "Colors") {
            InkWell(label: "Top", ink: effect.top) { v in editor.editEffect("Color", merge: "etop") { $0.top = v ?? .yellow } }
            InkWell(label: "Bottom", ink: effect.bottom) { v in editor.editEffect("Color", merge: "ebottom") { $0.bottom = v ?? .orange } }
            InkWell(label: "Outline", ink: effect.outline) { v in editor.editEffect("Color", merge: "eline") { $0.outline = v ?? .black } }
            InkWell(label: "Halo", ink: effect.halo, allowsNone: true) { v in editor.editEffect("Color", merge: "ehalo") { $0.halo = v } }
            if isTitle, effect.halo != nil {
                Toggle(
                    "Halo fades away",
                    isOn: Binding(get: { effect.glows ?? false }, set: { v in editor.editEffect("Halo") { $0.glows = v } })
                )
            }
            InkWell(label: "Burst behind", ink: effect.burst, allowsNone: true) { v in
                editor.editEffect("Color", merge: "eburst") { $0.burst = v }
            }
        }
    }

    private var presets: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(EffectPreset.all) { p in
                Tile(name: p.sample.capitalized, on: false, showsName: false, action: { apply(p) }) {
                    Drawing { ctx, size in
                        var e = p.effect()
                        e.id = PanelPane.steady
                        let r = EffectArt(e).reach(e)
                        sample(
                            [.effect(e)], ctx, size,
                            min((size.width - 8) / r.width, (size.height - 8) / (r.height + r.width * abs(sin(e.rotation)) * 0.6)))
                    }.frame(height: 50).background(Color(cgColor: Ink(hex: 0xE9EEF1).cgColor))
                }
            }
        }
    }

    private func apply(_ p: EffectPreset) {
        editor.editEffect("Effect Style") { e in
            var n = p.effect(e.text, at: e.center)
            let k = e.size / n.size
            n.id = e.id
            n.size = e.size
            n.depth *= k
            n.outlineWidth *= k
            e = n
        }
    }
}

// MARK: Cut-outs and groups

/// Who is in a panel, how close they are and where it is, without drawing anything.
struct ScenePart: View {
    @ObservedObject var editor: Editor
    var panel: Panel

    var body: some View {
        let there = editor.page.figures(in: panel.id).compactMap(\.who)
        Part(title: "Who’s Here") {
            Flow(spacing: 6) {
                ForEach(editor.comic.cast, id: \.name) { m in
                    Chip(m.name.asName, on: there.contains(m.name)) {
                        editor.direct(who: there.contains(m.name) ? there.filter { $0 != m.name } : there + [m.name])
                    }
                }
            }
            HStack {
                Menu("Where") {
                    ForEach(Place.allCases, id: \.self) { p in Button(p.name) { editor.direct(setting: .init(p)) } }
                    Divider()
                    Menu("At Night") {
                        ForEach(Place.allCases, id: \.self) { p in Button(p.name) { editor.direct(setting: .init(p, night: true)) } }
                    }
                }
                Menu("How Close") {
                    Button("Close Up") { editor.direct(shot: .close) }
                    Button("From the Waist") { editor.direct(shot: .medium) }
                    Button("Head to Toe") { editor.direct(shot: .full) }
                    Button("From Far Away") { editor.direct(shot: .wide) }
                }.disabled(there.isEmpty)
            }.fixedSize()
        }
    }
}

struct StickerPane: View {
    @ObservedObject var editor: Editor
    var sticker: Sticker

    private func play(_ player: Player, _ mood: Player.Mood) { show(editor.store.drawing(of: player, mood)) }

    /// Another picture of the same person, as tall as the one before and in the same place.
    private func show(_ asset: String?) {
        guard let asset, asset != sticker.asset else { return }
        let store = editor.store
        let was = store.extent(sticker.asset).box
        let now = store.extent(asset).box
        let a = store.size(sticker.asset)
        let b = store.size(asset)
        let tall = sticker.width / a.width * a.height * was.height
        let wide = tall / max(b.height * now.height, 1) * b.width
        let at = sticker.pagePoint(CGPoint(x: was.midX, y: was.midY), of: a)
        editor.editSticker("Change Picture") { s in
            s.asset = asset
            s.width = wide
            s.center = .zero
            let off = s.pagePoint(CGPoint(x: now.midX, y: now.midY), of: b)
            s.center = CGPoint(x: at.x - off.x, y: at.y - off.y)
        }
    }

    var body: some View {
        let who = sticker.who.flatMap(editor.comic.member)
        Part(title: sticker.who?.asName ?? "Cut-out") {
            if let who {
                if who.photos.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(Array(who.photos.enumerated()), id: \.element) { i, id in
                            Button {
                                show(id)
                            } label: {
                                Group { if let im = editor.store.image(id) { Image(decorative: im, scale: 1).resizable().scaledToFit() } }
                                    .padding(3).frame(width: 46, height: 56)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 5).strokeBorder(
                                            id == sticker.asset ? Color(nsColor: .pencil) : .primary.opacity(0.16),
                                            lineWidth: id == sticker.asset ? 2.5 : 1)
                                    }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel("Photo \(i + 1)")
                        }
                    }
                } else if who.photos.isEmpty, let player = who.player {
                    Menu("Expression") {
                        ForEach(Player.Mood.allCases, id: \.self) { m in Button(m.rawValue.capitalized) { play(player, m) } }
                    }.fixedSize()
                }
            }
            Toggle("Stands in the panel", isOn: Binding(get: { sticker.within != nil }, set: { editor.stand($0) })).help(
                "They are part of its picture and end where it ends")
            Toggle(
                "Flip left to right", isOn: Binding(get: { sticker.flipped }, set: { v in editor.editSticker("Flip") { $0.flipped = v } }))
            if !editor.store.comesCutOut(sticker.asset) {
                Toggle(
                    "Cut the subject out",
                    isOn: Binding(get: { sticker.cutout }, set: { v in editor.editSticker("Cut Out") { $0.cutout = v } }))
            }
            if sticker.cutout, sticker.within == nil {
                Dial(label: "White edge", value: sticker.edge, range: 0...14) { v in
                    editor.editSticker("Edge", merge: "edge") { $0.edge = v }
                }
            }
            Dial(label: "Size", value: log(sticker.width), range: log(20)...log(1200)) { v in
                editor.editSticker("Size", merge: "ssize") { $0.width = exp(v) }
            }
            Dial(label: "Angle", value: sticker.rotation, range: -.pi ... .pi) { v in
                editor.editSticker("Angle", merge: "sangle") { $0.rotation = abs(v) < 0.03 ? 0 : v }
            }
        }
        Part(title: "Look") {
            LookPicker(asset: sticker.asset, store: editor.store, current: sticker.look ?? editor.comic.style.look) { l in
                editor.editSticker("Change Look") { $0.look = l == editor.comic.style.look ? nil : l }
            }
        }
    }
}

struct ManyPane: View {
    @ObservedObject var editor: Editor
    var body: some View {
        Part(title: "\(editor.selectedElements.count) Items") {
            if editor.canJoin {
                Button("Join Balloons") { editor.joinSelection() }
                Text("Joined balloons read as one speaker carrying on.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Duplicate") { editor.duplicateSelection() }
                Button("Delete") { editor.deleteSelection() }
            }
        }
    }
}
