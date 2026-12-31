import ComicCore
import CoreGraphics
import Foundation

let usage = """
    suddenly: make comics from the command line, or let an agent make them

      suddenly make <photos...> -o <file>     Lay photos out as a comic
      suddenly export <comic.suddenly> -o <file>
      suddenly look <photo> -o <file.png>     Show a photo in every look
      suddenly sample -o <file>               The comic that comes with the app

      suddenly connect                        Connect this Mac to your account on the web
      suddenly publish <comic.suddenly>       Put a comic on your shelf, or its new edition
      suddenly account                        Who is connected, and what is left of the plan
      suddenly disconnect

      suddenly mcp                            For agents: speaks the Model Context Protocol
      suddenly agent [<tool> <JSON>]          The same tools as commands. Without a tool it says how

    The output's extension picks the format: .suddenly, .pdf, .cbz or .png. With --paperback it is a folder.

    Options
      --look \(Look.allCases.dropFirst().map(\.rawValue).joined(separator: "|"))|original
      --size \(PageSize.all.map { $0.name.contains(" ") ? "\"\($0.name)\"" : $0.name }.joined(separator: "|"))
                            or a size of your own: "5.25 x 8 in", "14 x 21 cm"
      --script <file.txt>   Letter the pages from a script
      --layout <name>       Use one layout instead of fitting the photos
      --dynamic             Slanted gutters
      --storybook           The captions of the script under the pictures instead of inside them
      --covers              With a cover and a back cover
      --author <name>       Whose name goes on the cover
      --title-style \(TitleStyle.allCases.map(\.rawValue).joined(separator: "|"))
      --paperback           The two PDFs Amazon prints a book from: the pages, and one wide cover
      --book-pages <n>      Only the cover, in one wide PDF, for a printed book with so many pages
      --paper \(Volume.Paper.allCases.map(\.rawValue).joined(separator: "|"))
                            What that book is printed on (default cream; color and premium are for color inside)
      --page <n>|cover|back Which page to write as PNG (default 1)
      --scale <n>           Pixels per point for PNG and CBZ (default 2)
      --visibility public|link|private    Who can read a new book (default public)
      --server <address>    Connect to a server of your own
    """

// Whoever reads this through a pipe wants each line as it comes.
setlinebuf(stdout)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
var options: [String: String] = [:]
var files: [String] = []
let flags: Set<String> = ["--dynamic", "--storybook", "--covers", "--paperback"]
guard let command = args.first else {
    print(usage)
    exit(0)
}
if command == "mcp" { AgentServer.run() }
if command == "agent" {
    LetteringFonts.register()
    let said = await AgentServer.once(Array(args.dropFirst()))
    if said.worked {
        print(said.text)
        exit(0)
    } else {
        fail(said.text)
    }
}
args.removeFirst()
while !args.isEmpty {
    let a = args.removeFirst()
    if flags.contains(a) {
        options[a] = "yes"
    } else if a.hasPrefix("-") {
        guard !args.isEmpty else { fail("\(a) needs a value") }
        options[a] = args.removeFirst()
    } else {
        files.append(a)
    }
}
if ["connect", "publish", "account", "disconnect"].contains(command) {
    do { try await online(command, files, options) } catch { fail(error.localizedDescription) }
    exit(0)
}
guard let out = options["-o"].map({ URL(fileURLWithPath: $0) }) else {
    print(usage)
    exit(command == "help" ? 0 : 1)
}
let scale = options["--scale"].flatMap(Double.init).map { CGFloat($0) } ?? 2

func write(_ comic: Comic, _ store: AssetStore) throws {
    var comic = comic
    if let author = options["--author"] { comic.author = author }
    if let name = options["--title-style"] {
        guard let t = TitleStyle(rawValue: name) else { fail("Unknown title style \(name)") }
        comic.entitle(in: t, store: store)
    }
    if options["--covers"] != nil {
        if comic.front == nil { comic.putOn(.cover, store: store) }
        if comic.back == nil { comic.putOn(.back, store: store) }
    }
    if let n = options["--book-pages"] {
        guard let pages = Int(n), pages > 0 else { fail("How many pages is \(n)?") }
        let name = options["--paper"] ?? comic.volume?.paper.rawValue ?? "cream"
        guard let paper = Volume.Paper(rawValue: name) else { fail("Unknown paper \(name)") }
        let volume = Volume(pages: pages, paper: paper)
        try Wrap(comic, volume, store: store).pdf().write(to: out)
        return print("Wrote \(out.path): \(volume.described)\(volume.obstacle(comic.size).map { "\n\($0)" } ?? "")")
    }
    if options["--paperback"] != nil {
        try Paperback(comic, store: store).write(to: out)
        return print("Wrote Cover.pdf and Pages.pdf in \(out.path)\(Paperback.obstacle(comic).map { "\n\($0)" } ?? "")")
    }
    let e = Exporter(comic, store: store)
    switch out.pathExtension.lowercased() {
    case "pdf": try e.pdf().write(to: out)
    case "cbz": try e.cbz(scale: scale).write(to: out)
    case "suddenly": try ComicPackage.write(comic, store: store, to: out)
    default:
        let page = options["--page"] ?? "1"
        let story = comic.story
        guard
            let n = page == "cover"
                ? comic.front : page == "back" ? comic.back : Int(page).flatMap({ story.indices.contains($0 - 1) ? story[$0 - 1] : nil })
        else { fail("There is no page \(page); the comic has \(story.count).") }
        guard let image = e.bitmap(comic.pages[n], scale: scale), let png = Exporter.png(image, dpi: scale * 72) else {
            fail("The page could not be drawn.")
        }
        try png.write(to: out)
    }
    print("Wrote \(out.path)")
}

do {
    switch command {
    case "make":
        var comic = Comic(title: out.deletingPathExtension().lastPathComponent)
        if let name = options["--size"] {
            guard let s = PageSize(named: name) else { fail("Unknown size \(name)") }
            comic.size = s
        }
        if let name = options["--look"] {
            guard let l = Look(rawValue: name) else { fail("Unknown look \(name)") }
            comic.style.look = l
        }
        if options["--storybook"] != nil { comic.style.tellStories(on: comic.size) }
        let store = AssetStore()
        let ids = files.compactMap { path -> String? in
            let id = store.add(contentsOf: URL(fileURLWithPath: path))
            if id == nil { FileHandle.standardError.write(Data("Skipped \(path): not a picture\n".utf8)) }
            return id
        }
        let script = try options["--script"].map { Script(parsing: try String(contentsOfFile: $0, encoding: .utf8)) }
        if ids.isEmpty && script == nil { fail("Give me at least one photo or a script.") }
        if let name = options["--layout"] {
            guard let t = LayoutTemplate.suited(to: comic.size).first(where: { $0.name.lowercased() == name.lowercased() }) else {
                fail("Unknown layout \(name)")
            }
            var page = Page(root: t.make(size: comic.frame.size, gutter: comic.style.gutter))
            for (p, id) in zip(comic.layout(page).panels, ids) {
                page.root.updatePanel(p.id) { $0.picture = SmartLayout.framed(id, in: p, store: store) }
            }
            comic.pages = [page]
        } else if !ids.isEmpty {
            comic.pages = SmartLayout.pages(from: ids, comic: comic, store: store, dynamic: options["--dynamic"] != nil)
        } else if let script {
            comic.pages = script.pages.map { PageBuilder.page(for: $0, comic: comic) }
        }
        if let script {
            comic.script = script.text
            for i in comic.pages.indices where script.pages.indices.contains(i) {
                comic.pages[i] = AutoLetterer(comic, store: store).letter(comic.pages[i], with: script.pages[i])
            }
        }
        try write(comic, store)
    case "export":
        guard let file = files.first else { fail("Which comic?") }
        let (comic, store) = try ComicPackage.read(URL(fileURLWithPath: file))
        try write(comic, store)
    case "look":
        guard let file = files.first else { fail("Which photo?") }
        let store = AssetStore()
        guard let id = store.add(contentsOf: URL(fileURLWithPath: file)) else { fail("\(file) is not a picture") }
        var comic = Comic(size: PageSize(name: "Sheet", width: 1230, height: 840))
        comic.style.margin = 12
        func thirds(_ axis: Cut.Axis, _ each: () -> PanelNode) -> PanelNode {
            .cut(Cut(axis, 1 / 3, 1 / 3), each(), .cut(Cut(axis, 0.5, 0.5), each(), each()))
        }
        var page = Page(root: thirds(.across) { thirds(.down) { .panel(Panel()) } })
        for (p, look) in zip(comic.layout(page).panels, Look.allCases) {
            page.root.updatePanel(p.id) {
                $0.picture = SmartLayout.framed(id, in: p, store: store)
                $0.look = look
            }
            var label = Balloon(kind: .caption, text: look.name, center: .zero)
            let size = BalloonText(label, style: comic.style).body
            label.center = CGPoint(x: p.bounds.minX + 7 + size.width / 2, y: p.bounds.minY + 7 + size.height / 2)
            page.elements.append(.balloon(label))
        }
        comic.pages = [page]
        try write(comic, store)
    case "sample":
        var (comic, store) = SampleComic.make()
        if let name = options["--look"] {
            guard let l = Look(rawValue: name) else { fail("Unknown look \(name)") }
            comic.style.look = l
        }
        try write(comic, store)
    default: print(usage)
    }
} catch { fail(error.localizedDescription) }
