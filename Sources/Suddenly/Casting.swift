import AppKit
import ComicCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Gives everybody in a comic a face and a name, while it is being planned and later in its window.
@MainActor
final class Casting: ObservableObject {
    /// Several people in a photo that was meant for one of the cast.
    struct Choice: Equatable { var name: String, found: [Comic.Found] }

    let editor: Editor
    /// Whoever has been in a comic on this Mac before.
    @Published private(set) var people: [People.Person] = []
    /// Whose photo is being looked at. An empty name stands for everybody.
    @Published private(set) var reading: Set<String> = []
    @Published var choice: Choice?
    @Published private(set) var trouble: String?
    /// Whoever has just joined, and would like a name of their own.
    @Published var newcomer: String?

    init(_ editor: Editor) { self.editor = editor }

    /// The cast, with an actor for whoever has nobody to play them yet.
    var cast: [CastMember] {
        var c = editor.comic
        c.fillParts()
        return c.cast
    }
    /// A story can only do without so many.
    var canLose: Bool { editor.comic.cast.count > (editor.plan?.template.fewest ?? 0) }

    func look() { people = People().all() }
    /// People from earlier comics who aren’t in this one.
    var others: [People.Person] {
        let here = Set(editor.comic.cast.flatMap(\.photos))
        return people.filter { here.isDisjoint(with: $0.photos) }
    }

    // MARK: Photos

    /// Cuts everybody out of some photos. They are for somebody in particular, or for whoever they suit.
    func take(_ photos: [PictureSource], for name: String? = nil) {
        guard !photos.isEmpty else { return }
        let store = editor.store
        let key = name ?? ""
        trouble = nil
        choice = nil
        reading.insert(key)
        Task {
            let found = await Task.detached(priority: .userInitiated) { photos.map { Self.read($0, into: store) } }.value
            reading.remove(key)
            settle(found, for: name)
        }
    }

    /// Everybody in one photo. nil when it isn’t a picture at all.
    nonisolated private static func read(_ photo: PictureSource, into store: AssetStore) -> [Comic.Found]? {
        let desk = AssetStore()
        return photo.add(to: desk).flatMap { store.people(in: $0, on: desk) }
    }

    private func settle(_ photos: [[Comic.Found]?], for name: String?) {
        let good = photos.compactMap { $0 }.filter { !$0.isEmpty }
        guard !good.isEmpty else {
            trouble =
                photos.contains { $0 != nil }
                ? "Nobody stands out in that picture. Try one with less going on around them." : "That isn’t a picture Suddenly can read."
            return
        }
        guard let name, let m = editor.comic.member(name) else {
            // Whoever talks in the script is somebody they could be of.
            editor.recast("Add Photos") { c in
                c.introduce(c.strangers)
                for one in good { c.seat(one) }
            }
            return keep()
        }
        var theirs: [String] = []
        for one in good {
            let like = one.filter { $0.isPet == (m.build == .pet) }
            if one.count == 1 {
                theirs.append(one[0].asset)
            } else if like.count == 1 {
                theirs.append(like[0].asset)
            } else if choice == nil {
                choice = Choice(name: name, found: one)
            }
        }
        if !theirs.isEmpty { give(theirs, to: name) }
    }

    func pick(_ f: Comic.Found) {
        if let c = choice { give([f.asset], to: c.name) }
        choice = nil
    }
    func seatAll() {
        if let c = choice {
            editor.recast("Add Photos") { $0.seat(c.found) }
            keep()
        }
        choice = nil
    }

    private func give(_ photos: [String], to name: String) {
        change("Add Photo", name) { $0.photos = photos + $0.photos.filter { !photos.contains($0) } }
        keep()
    }
    func nextPhoto(_ name: String) { change("Change Photo", name) { if $0.photos.count > 1 { $0.photos.append($0.photos.removeFirst()) } } }
    func removePhoto(_ name: String) { change("Remove Photo", name) { if !$0.photos.isEmpty { $0.photos.removeFirst() } } }

    func swap(_ a: String, _ b: String) {
        editor.recast("Swap Photos") { c in
            guard let i = c.cast.firstIndex(where: { $0.name == a }), let k = c.cast.firstIndex(where: { $0.name == b }), i != k else {
                return
            }
            // What somebody looks like goes with their face.
            (c.cast[i].photos, c.cast[k].photos) = (c.cast[k].photos, c.cast[i].photos)
            (c.cast[i].look, c.cast[k].look) = (c.cast[k].look, c.cast[i].look)
            c.sheet = nil
        }
    }

    // MARK: Who they are

    private func change(_ what: String, _ name: String, merge: String? = nil, _ body: (inout CastMember) -> Void) {
        editor.recast(what, merge: merge) { c in
            guard let i = c.cast.firstIndex(where: { $0.name == name }) else { return }
            body(&c.cast[i])
            // A drawing of the old them is no use for the new.
            c.sheet = nil
        }
    }

    /// A name the script can have: in capitals, and nothing a letterer would trip over.
    static func name(from typed: String) -> String {
        let plain = typed.uppercased().map { "’'-.".contains($0) || $0.isLetter || $0.isNumber ? $0 : " " }
        return String(String(plain).split(separator: " ").joined(separator: " ").prefix(24)).trimmingCharacters(
            in: CharacterSet(charactersIn: " .-'’"))
    }

    /// Gives somebody another name wherever they turn up. Says so when it can’t be that one.
    @discardableResult
    func rename(_ old: String, to typed: String) -> Bool {
        let new = Self.name(from: typed)
        if newcomer == old { newcomer = nil }
        guard new != old else { return true }
        guard !new.isEmpty else { return false }
        guard editor.comic.member(new) == nil else {
            trouble = "There is a \(new.asName) already."
            return false
        }
        guard !["TITLE", "CAPTION", "SFX", "PAGE", "PANEL"].contains(new.split(separator: " ").first.map(String.init) ?? "") else {
            trouble = "\(new) means something else in a script. Try another name."
            return false
        }
        trouble = nil
        editor.recast("Rename") { $0.rename(old, to: new) }
        return true
    }

    func say(_ role: String, about name: String) {
        let role = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = editor.comic.member(name), m.role != role else { return }
        let taken = editor.comic.cast.compactMap { $0.name != name && $0.photos.isEmpty ? $0.player : nil }
        change("Change Part", name) {
            $0.role = role
            if !role.isEmpty { $0.player = .suited(to: role, but: taken) }
        }
    }
    func describe(_ name: String, _ look: String) { change("Describe", name, merge: "look-\(name)") { $0.look = look } }
    func play(_ name: String, _ p: Player) { change("Change Actor", name) { $0.player = p } }

    /// Brings in whoever talks in the script without being in the cast.
    func introduce() { editor.recast("Add Somebody") { $0.introduce($0.strangers) } }
    func add(_ role: String) {
        editor.recast("Add Somebody") { c in
            newcomer = c.join(CastMember(name: "", role: role))
            c.fillParts()
        }
    }
    func invite(_ p: People.Person) {
        let store = editor.store
        let untouched = (editor.plan?.template.roles ?? []).map(\.name)
        Task {
            let m = await Task.detached(priority: .userInitiated) {
                let m = People().member(p, into: store)
                for id in m.photos {
                    _ = store.scene(id)
                    _ = store.extent(id)
                }
                return m
            }.value
            editor.recast("Add Somebody") { $0.invite(m, for: untouched) }
        }
    }
    func remove(_ name: String) {
        if canLose {
            editor.recast("Remove From Cast") { c in
                c.cast.removeAll { $0.name == name }
                c.sheet = nil
            }
        }
    }

    // MARK: People

    /// Whoever is in an open comic is known from then on. Somebody in a plan only once there is a comic.
    private func keep() {
        guard editor.plan == nil else { return }
        let cast = editor.comic.cast
        let store = editor.store
        Task {
            await Task.detached(priority: .utility) { try? People().remember(cast, from: store) }.value
            look()
        }
    }
    func forget(_ p: People.Person) {
        try? People().forget(p.id)
        look()
    }
    func forgetEverybody() {
        try? People().forgetEverybody()
        look()
    }
}

// MARK: One of the cast

/// Somebody’s picture, inked the way the comic is.
struct Portrait: View {
    var member: CastMember, style: ComicStyle, card: Int, size: CGSize, store: AssetStore, air = 0.08
    @State private var image: CGImage?
    private final class Box {
        let image: CGImage
        init(_ i: CGImage) { image = i }
    }
    private static let kept: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 160
        return c
    }()

    private var key: String {
        "\(member.photos.first ?? member.player?.rawValue ?? "") \(style.look.rawValue) \(card % 7) \(Int(size.width))x\(Int(size.height)) \(air)"
    }

    var body: some View {
        let shown = image ?? Self.kept.object(forKey: key as NSString)?.image
        ZStack {
            Color(cgColor: Ink.yellow.cgColor).opacity(0.35)
            if let shown { Image(decorative: shown, scale: 2).resizable() }
        }
        .frame(width: size.width, height: size.height).clipped()
        .task(id: key) {
            if let hit = Self.kept.object(forKey: key as NSString) {
                image = hit.image
                return
            }
            let (m, style, card, size, store, air) = (member, style, card, size, store, air)
            let made = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                var c = Comic()
                c.style = style
                c.cast = [m]
                return c.portrait(of: m.name, size, card: card, air: air, store: store)
            }.value
            guard let made else { return }
            Self.kept.setObject(Box(made), forKey: key as NSString)
            if !Task.isCancelled { image = made }
        }
    }
}

/// One of the cast, as a card: their picture, their name, and who they are in the story.
struct CastCard: View {
    @ObservedObject var casting: Casting
    var member: CastMember, card: Int, width: CGFloat
    @State private var isOver = false
    @State private var hover = false
    @State private var picks = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var describes = false

    private var ink: Color { Color(cgColor: Ink.black.cgColor) }
    private var name: String { member.name }

    var body: some View {
        VStack(spacing: 0) {
            Portrait(
                member: member, style: casting.editor.comic.style, card: card, size: CGSize(width: width, height: (width * 0.92).rounded()),
                store: casting.editor.store,
                air: member.photos.isEmpty ? 31 / (width * 0.92) : 0.08
            )  // Room for the label that asks for a photo
            .overlay {
                if casting.reading.contains(name) {
                    ZStack {
                        Color.white.opacity(0.7)
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .overlay { Rectangle().strokeBorder(isOver ? Color(nsColor: .pencil) : ink, lineWidth: isOver ? 4 : 2) }
            .overlay(alignment: .topLeading) { if member.photos.isEmpty { photoMenu.padding(7) } }
            .overlay(alignment: .topTrailing) { more.padding(7).opacity(hover || describes ? 1 : 0) }
            .overlay(alignment: .bottom) { NameTag(casting: casting, name: name, width: width - 14).offset(y: 11) }
            RoleField(role: member.role) { casting.say($0, about: name) }.padding(.top, 14).frame(width: width)
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .draggable("cast:\(name)")
        .onDrop(of: [.fileURL, .image, .utf8PlainText], isTargeted: $isOver) { drop($0) }
        .contextMenu { choices }
        .photosPicker(isPresented: $picks, selection: $picked, maxSelectionCount: 4, matching: .images)
        .onChange(of: picked) { _, items in
            Casting.load(items) { casting.take($0, for: name) }
            if !items.isEmpty { picked = [] }
        }
        .popover(
            isPresented: Binding(
                get: { casting.choice?.name == name }, set: { if !$0, casting.choice?.name == name { casting.choice = nil } })
        ) { WhoIsIt(casting: casting) }
        .popover(isPresented: $describes, arrowEdge: .bottom) { Description(casting: casting, name: name) }
        .accessibilityElement(children: .contain).accessibilityLabel(name.asName)
    }

    /// What everybody is here for, so it is never more than a click away.
    private var photoMenu: some View {
        Menu {
            photoChoices
        } label: {
            Label("Photo", systemImage: "plus")
        }
        .menuStyle(.button).buttonStyle(Sticky()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Add a photo of \(name.asName)")
    }

    private var more: some View {
        Menu {
            choices
        } label: {
            Image(systemName: "ellipsis").frame(height: 12)
        }
        .menuStyle(.button).buttonStyle(Sticky()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("More about \(name.asName)")
    }

    @ViewBuilder private var photoChoices: some View {
        Button("From a File…") {
            casting.take(PictureSource.choose("Choose a photo of \(name.asName). They are cut out of it."), for: name)
        }
        Button("From the Photos App…") { picks = true }
    }

    @ViewBuilder private var choices: some View {
        if member.photos.isEmpty {
            Menu("Add a Photo") { photoChoices }
        } else {
            Menu("Add Another Photo") { photoChoices }
            if member.photos.count > 1 { Button("Use Their Next Photo") { casting.nextPhoto(name) } }
            Button("Remove This Photo") { casting.removePhoto(name) }
        }
        let others = casting.editor.comic.cast.map(\.name).filter { $0 != name }
        if !others.isEmpty { Menu("Swap Photos With") { ForEach(others, id: \.self) { o in Button(o.asName) { casting.swap(name, o) } } } }
        Divider()
        if member.photos.isEmpty {
            Menu("Played By") {
                ForEach(Player.allCases, id: \.self) { p in
                    Toggle(p.name, isOn: Binding(get: { p == member.player }, set: { _ in casting.play(name, p) }))
                }
            }
        }
        Button("Describe Them…") { describes = true }
        if casting.editor.plan == nil { Button("Put on This Page") { casting.editor.enter(name) } }
        Divider()
        Button("Remove \(name.asName)") { casting.remove(name) }.disabled(!casting.canLose)
    }

    /// A photo is for them; somebody else’s card swaps the two.
    private func drop(_ items: [NSItemProvider]) -> Bool {
        guard let first = items.first else { return false }
        if !first.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
            !first.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        {
            _ = first.loadObject(ofClass: String.self) { s, _ in
                guard let s, s.hasPrefix("cast:") else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { casting.swap(String(s.dropFirst(5)), name) } }
            }
            return true
        }
        PictureSource.read(items) { casting.take($0, for: name) }
        return true
    }
}

extension Casting {
    /// Pictures chosen in the Photos app. It hands over those and nothing else.
    static func load(_ items: [PhotosPickerItem], then: @escaping @MainActor ([PictureSource]) -> Void) {
        guard !items.isEmpty else { return }
        Task { @MainActor in
            var all: [PictureSource] = []
            for i in items { if let d = try? await i.loadTransferable(type: Data.self) { all.append(.data(d)) } }
            then(all)
        }
    }
}

/// A small white label with a black edge, stuck onto a picture.
struct Sticky: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        let ink = Color(cgColor: Ink.black.cgColor)
        c.label.font(.custom(LetteringFonts.defaultFamily, size: 12).weight(.bold)).foregroundStyle(ink)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(c.isPressed ? Color(cgColor: Ink.yellow.cgColor) : .white).overlay(Rectangle().strokeBorder(ink, lineWidth: 1.5))
            .contentShape(Rectangle())
    }
}

/// Somebody’s name in a caption box, to be written over.
private struct NameTag: View {
    @ObservedObject var casting: Casting
    var name: String, width: CGFloat
    @State private var typed = ""
    @FocusState private var isOn: Bool

    var body: some View {
        let ink = Color(cgColor: Ink.black.cgColor)
        TextField("Name", text: $typed).textFieldStyle(.plain).multilineTextAlignment(.center)
            .font(.custom(LetteringFonts.defaultFamily, size: 14).weight(.bold)).foregroundStyle(ink).tint(Color(nsColor: .pencil))
            .environment(\.colorScheme, .light)
            .focused($isOn).onSubmit { isOn = false }
            .fixedSize().frame(minWidth: 34, maxWidth: width - 16)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color(cgColor: Ink.yellow.cgColor)).overlay(Rectangle().strokeBorder(ink, lineWidth: isOn ? 2.5 : 1.8))
            .accessibilityLabel("Name")
            .onAppear {
                typed = name
                if casting.newcomer == name { isOn = true }
            }
            .onChange(of: name) { _, n in typed = n }
            .onChange(of: typed) { _, t in
                let up = String(t.uppercased().prefix(24))
                if t != up { typed = up }
            }
            .onChange(of: isOn) { _, on in if !on, !casting.rename(name, to: typed) { typed = name } }
            .onDisappear { if isOn { casting.rename(name, to: typed) } }
    }
}

/// Who somebody is in the story, in a few words.
private struct RoleField: View {
    var role: String, set: (String) -> Void
    @State private var typed = ""
    @FocusState private var isOn: Bool
    var body: some View {
        TextField("Who are they?", text: $typed).textFieldStyle(.plain).multilineTextAlignment(.center).font(.callout).foregroundStyle(
            isOn ? .primary : .secondary
        )
        .focused($isOn).onSubmit { isOn = false }
        .accessibilityLabel("Who they are in the story")
        .onAppear { typed = role }.onChange(of: role) { _, r in typed = r }
        .onChange(of: isOn) { _, on in if !on { set(typed) } }
        .onDisappear { if isOn { set(typed) } }
    }
}

/// A photo with several people in it, and one part to give away.
private struct WhoIsIt: View {
    @ObservedObject var casting: Casting
    var body: some View {
        if let c = casting.choice {
            VStack(alignment: .leading, spacing: 12) {
                Text("Which one is \(c.name.asName)?").font(.headline)
                HStack(spacing: 10) {
                    ForEach(Array(c.found.prefix(6).enumerated()), id: \.offset) { i, f in
                        Button {
                            casting.pick(f)
                        } label: {
                            Group {
                                if let im = casting.editor.store.image(f.asset) {
                                    Image(decorative: im, scale: 1).resizable().scaledToFit()
                                }
                            }
                            .padding(6).frame(width: 96, height: 120).background(Color(cgColor: Ink.yellow.cgColor)).overlay(
                                Rectangle().strokeBorder(Color(cgColor: Ink.black.cgColor), lineWidth: 2)
                            ).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Number \(i + 1) from the left")
                    }
                }
                Button("They’re All in the Story") { casting.seatAll() }.help("Everybody in the photo gets a part")
            }
            .padding(16)
        }
    }
}

/// What somebody looks like, for whoever has only words to go by.
struct Description: View {
    @ObservedObject var casting: Casting
    var name: String
    var body: some View {
        let m = casting.editor.comic.member(name)
        VStack(alignment: .leading, spacing: 8) {
            Text("What does \(name.asName) look like?").font(.headline)
            QuietText(
                text: Binding(get: { m?.look ?? "" }, set: { casting.describe(name, $0) }),
                example: "Red curls, round glasses, always the same green coat.", label: "What \(name.asName) looks like"
            )
            .frame(width: 300, height: 84).padding(5).background(Color(nsColor: .textBackgroundColor)).overlay(
                Rectangle().strokeBorder(.primary.opacity(0.25)))
            Text(
                m?.photos.isEmpty == false
                    ? "The photo shows most of it. This is for what it doesn’t."
                    : casting.editor.plan?.book != nil ? "Every picture goes by this." : "Whoever draws the comic goes by this."
            ).font(.callout).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

/// One more, of whatever kind.
struct AddCard: View {
    @ObservedObject var casting: Casting
    var width: CGFloat
    @State private var hover = false
    var body: some View {
        VStack(spacing: 0) {
            Menu {
                AddChoices(casting: casting)
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                    Text(casting.editor.comic.cast.isEmpty ? "Somebody" : "Somebody else")
                }
                .foregroundStyle(hover ? .primary : .secondary)
                .frame(width: width, height: (width * 0.92).rounded())
                .background(.primary.opacity(hover ? 0.05 : 0.001)).overlay(
                    Rectangle().strokeBorder(Color.rule.opacity(hover ? 0.7 : 0.35), style: StrokeStyle(lineWidth: 1.6, dash: [6, 5]))
                ).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).onHover { hover = $0 }.accessibilityLabel("Add somebody")
            Spacer(minLength: 0)
        }
        .frame(width: width)
    }
}

struct AddChoices: View {
    @ObservedObject var casting: Casting
    var body: some View {
        Button("A Grown-Up") { casting.add("a friend") }
        Button("A Child") { casting.add("a child") }
        Button("A Dog") { casting.add("a dog") }
        Button("A Cat") { casting.add("a cat") }
        Button("A Robot") { casting.add("a robot") }
        Divider()
        Button("From a Photo…") {
            casting.take(PictureSource.choose("Choose photos of whoever is in it. Everybody is cut out and gets a part."))
        }
    }
}

/// People from earlier comics, ready to be in another one.
struct KnownPeople: View {
    @ObservedObject var casting: Casting
    @State private var asks = false

    var body: some View {
        let others = casting.others
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("From your other comics").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(others) { p in Button("Forget \(p.name.asName)") { casting.forget(p) } }
                        Divider()
                        Button("Forget Everybody…") { asks = true }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize().accessibilityLabel("Forget people")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(others.prefix(24)) { p in Face(person: p) { casting.invite(p) } } }
                }
            }
            .confirmationDialog("Forget everybody?", isPresented: $asks) {
                Button("Forget Everybody", role: .destructive) { casting.forgetEverybody() }
            } message: {
                Text("Their photos are deleted from this list. Comics they are in stay as they are.")
            }
        }
    }

    private struct Face: View {
        var person: People.Person, action: () -> Void
        @State private var image: NSImage?
        @State private var hover = false
        var body: some View {
            Button(action: action) {
                HStack(spacing: 7) {
                    Group { if let image { Image(nsImage: image).resizable().scaledToFill() } else { Color.clear } }
                        .frame(width: 34, height: 34, alignment: .top).background(Color(cgColor: Ink.yellow.cgColor)).clipped().overlay(
                            Rectangle().strokeBorder(Color(cgColor: Ink.black.cgColor), lineWidth: 1.5))
                    Text(person.name.asName).lineLimit(1).padding(.trailing, 4)
                }
                .background(.primary.opacity(hover ? 0.08 : 0.001)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help("Put \(person.name.asName) in this one").accessibilityLabel(
                "Add \(person.name.asName)"
            )
            .task(id: person.photos.first) {
                let p = person
                image = await Task.detached(priority: .utility) { () -> NSImage? in
                    guard let d = People().portrait(p), let s = CGImageSourceCreateWithData(d as CFData, nil),
                        let small = CGImageSourceCreateThumbnailAtIndex(
                            s, 0,
                            [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary)
                    else { return nil }
                    return NSImage(cgImage: small, size: .zero)
                }.value
            }
        }
    }
}

/// Everybody on cards, as many beside each other as fit.
struct CastCards: View {
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    var width: CGFloat, across: Int
    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(width), spacing: 12, alignment: .top), count: across), alignment: .leading,
            spacing: 16
        ) {
            ForEach(Array(casting.cast.enumerated()), id: \.element.name) { i, m in
                CastCard(casting: casting, member: m, card: i, width: width)
            }
            if editor.comic.cast.count < 12 { AddCard(casting: casting, width: width) }
        }
    }
}

/// The cast the way an image model drew them. Whatever it draws later is made to match.
struct DrawnCast: View {
    @ObservedObject var editor: Editor
    @State private var asks = false
    var body: some View {
        if let s = editor.comic.sheet, let image = editor.store.image(s.asset) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("As they are drawn").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Draw Again…") { asks = true }.buttonStyle(.borderless).disabled(editor.work != nil || !AI.shared.canGenerate)
                }
                Image(decorative: image, scale: 1).resizable().scaledToFit().overlay(
                    Rectangle().strokeBorder(Color(cgColor: Ink.black.cgColor), lineWidth: 2)
                )
                .accessibilityLabel("\(s.names.map(\.asName).formatted()), drawn next to each other")
            }
            .confirmationDialog("Draw the cast again?", isPresented: $asks) {
                Button("Draw Again") { editor.drawCast() }
            } message: {
                Text("It is one picture. Panels you have drawn from now on go by it, and the ones you have stay as they are.")
            }
        }
    }
}

/// Whoever talks in the script without being in the cast, and a way to change that.
struct Strangers: View {
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    var body: some View {
        let who = editor.comic.strangers
        if !who.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("\(who.map(\.asName).formatted()) \(who.count == 1 ? "talks" : "talk") in the script.").fixedSize(
                    horizontal: false, vertical: true)
                Button(who.count == 1 ? "Add \(who[0].asName)" : "Add Them") { casting.introduce() }
            }
        }
    }
}

/// What went wrong, or what is going on.
struct CastingNews: View {
    @ObservedObject var casting: Casting
    var body: some View {
        if casting.reading.contains("") {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text("Cutting everybody out")
            }.font(.callout)
        } else if let t = casting.trouble {
            Text(t).font(.callout).foregroundStyle(Color(nsColor: .effectCue)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Typing

/// Several lines to type in. Undoing them is up to the comic, like everything else in it.
struct QuietText: NSViewRepresentable {
    @Binding var text: String
    var example = "", label = "", font = NSFont.systemFont(ofSize: 13), color = NSColor.labelColor, starts = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let view = Page(frame: .zero)
        view.autoresizingMask = [.width]
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = false
        view.font = font
        view.textColor = color
        view.insertionPointColor = color
        view.textContainerInset = .zero
        view.setAccessibilityLabel(label)
        view.example = example
        view.delegate = context.coordinator
        view.string = text
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        if starts {
            DispatchQueue.main.async { [weak view] in
                if let view, view.window?.firstResponder is NSWindow || view.window?.firstResponder == nil {
                    view.window?.makeFirstResponder(view)
                }
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let view = scroll.documentView as! Page
        context.coordinator.parent = self
        if view.example != example {
            view.example = example
            view.needsDisplay = true
        }
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            view.needsDisplay = true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: QuietText
        init(_ p: QuietText) { parent = p }
        func textDidChange(_ n: Notification) { if let v = n.object as? NSTextView, !v.hasMarkedText() { parent.text = v.string } }
        /// Tab goes on to the next field.
        func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
            if s == #selector(NSResponder.insertTab(_:)) {
                v.window?.selectNextKeyView(nil)
                return true
            }
            if s == #selector(NSResponder.insertBacktab(_:)) {
                v.window?.selectPreviousKeyView(nil)
                return true
            }
            return false
        }
    }

    private final class Page: NSTextView {
        var example = ""
        override func draw(_ r: NSRect) {
            super.draw(r)
            guard string.isEmpty, !example.isEmpty else { return }
            let at = CGPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0), y: textContainerInset.height)
            (example as NSString).draw(
                with: CGRect(origin: at, size: CGSize(width: bounds.width - at.x * 2, height: bounds.height)),
                options: [.usesLineFragmentOrigin],
                attributes: [.font: font as Any, .foregroundColor: (textColor ?? .labelColor).withAlphaComponent(0.42)])
        }
    }
}
