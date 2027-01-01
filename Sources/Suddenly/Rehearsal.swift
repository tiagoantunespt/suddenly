#if DEBUG
import AppKit
import ComicCore

/// Plays a list of steps against the real interface, so it can be checked without anyone at the keyboard.
/// Debug builds only: set SUDDENLY_REHEARSAL to a file of steps. See scripts/rehearse.sh.
private final class Drag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard, draggingLocation: NSPoint, draggingDestinationWindow: NSWindow?
    init(_ board: NSPasteboard, _ place: NSPoint, _ window: NSWindow) {
        draggingPasteboard = board
        draggingLocation = place
        draggingDestinationWindow = window
    }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default, animatesToDestination = false, numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
}

@MainActor
enum Rehearsal {
    private static var failures = 0
    static let isOn = ProcessInfo.processInfo.environment["SUDDENLY_REHEARSAL"] != nil

    static func startIfAsked() -> Bool {
        guard let path = ProcessInfo.processInfo.environment["SUDDENLY_REHEARSAL"],
            let raw = try? String(contentsOfFile: path, encoding: .utf8)
        else { return false }
        let text = raw.replacingOccurrences(of: "$OUT", with: ProcessInfo.processInfo.environment["OUT"] ?? NSTemporaryDirectory())
        // So a run that gets stuck still shows how far it came, and one that throws stops there and then.
        setvbuf(stdout, nil, _IOLBF, 0)
        UserDefaults.standard.register(defaults: ["NSApplicationCrashOnExceptions": true])
        Task {
            for line in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) })
            where !line.isEmpty && !line.hasPrefix("#") {
                do { try await perform(line) } catch {
                    failures += 1
                    print("FAIL  \(line)\n      \(error.localizedDescription)")
                }
            }
            print(failures == 0 ? "All steps passed." : "\(failures) step(s) failed.")
            exit(failures == 0 ? 0 : 1)
        }
        return true
    }

    struct Problem: LocalizedError {
        var errorDescription: String?
        init(_ s: String) { errorDescription = s }
    }

    private static var controller: ComicWindowController? {
        NSDocumentController.shared.documents.last?.windowControllers.first as? ComicWindowController
    }
    private static func front() throws -> ComicWindowController {
        guard let c = controller else { throw Problem("no comic is open") }
        return c
    }
    /// The comic somebody would be looking at: the one being planned, or the one in the last window.
    private static func now() -> Editor {
        if let w = try? top(), w !== Welcome.window, let c = controller { return c.editor }
        return Guide.shared.editor
    }
    private static func settle(_ s: Double = 0.12) async { try? await Task.sleep(for: .seconds(s)) }

    private static func perform(_ line: String) async throws {
        let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let verb = parts[0]
        let rest = String(line.dropFirst(verb.count)).trimmingCharacters(in: .whitespaces)
        let numbers = parts.dropFirst().compactMap(Double.init)
        switch verb {
        case "welcome": Welcome.show()
        case "sample": Welcome.openSample()
        case "blank": Welcome.blank(PageSize.all.first { $0.name == rest } ?? .comicBook)
        case "pictures": Welcome.start(with: rest.components(separatedBy: "|").map { .file(URL(fileURLWithPath: $0)) })
        case "open": _ = try await NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: rest), display: true)
        case "save", "autosave":
            let d = try front().document as! NSDocument
            let start = CACurrentMediaTime()
            if verb == "save" {
                try await d.save(to: URL(fileURLWithPath: rest), ofType: ComicPackage.typeIdentifier, for: .saveAsOperation)
            } else {
                try await d.save(to: d.fileURL!, ofType: ComicPackage.typeIdentifier, for: .autosaveInPlaceOperation)
            }
            print(String(format: "      took %.0f ms", (CACurrentMediaTime() - start) * 1000))
        case "wait": await settle(numbers.first ?? 0.5)
        case "idle":
            for _ in 0..<200 {
                await settle(0.05)
                if let e = controller?.editor, !e.isWorking, e.beingDressed == 0, !e.pictures.isBusy {
                    await settle(0.2)
                    if !e.isWorking, e.beingDressed == 0, !e.pictures.isBusy { return }
                }
            }
            throw Problem("still busy after ten seconds")
        case "size":
            let w = try front().window!
            w.setContentSize(NSSize(width: numbers[0], height: numbers[1]))
        case "click", "drag": try await pointer(verb, numbers, Set(parts))
        case "type":
            for c in rest {
                try key(String(c), 0)
                await settle(0.004)
            }
        case "key":
            let codes: [String: (String, UInt16)] = [
                "return": ("\r", 36), "escape": ("\u{1b}", 53), "tab": ("\t", 48), "delete": ("\u{7f}", 51), "space": (" ", 49),
                "left": ("\u{F702}", 123), "right": ("\u{F703}", 124), "up": ("\u{F700}", 126), "down": ("\u{F701}", 125),
            ]
            guard let k = codes[parts[1]] else { throw Problem("unknown key \(parts[1])") }
            let held: [String: NSEvent.ModifierFlags] = ["command": .command, "option": .option, "shift": .shift]
            try key(k.0, k.1, .init(parts.compactMap { held[$0] }))
            await settle()
        case "write": try front().editor.write(.init(idea: rest))
        case "draw": try front().editor.draw(.allEmpty, style: .clear, reletter: true)
        case "match": try front().editor.matchPictures()
        case "script": now().change("Script") { $0.script = rest.replacingOccurrences(of: "\\n", with: "\n") }
        case "appearance": NSApp.appearance = NSAppearance(named: rest == "light" ? .aqua : .darkAqua)
        case "awake": awaken()
        case "settings": SettingsWindow.show(SettingsWindow.Pane(rawValue: rest))
        case "tap":
            try await tap(numbers)
            await settle(0.3)
        case "windows":
            for w in NSApp.windows where w.isVisible {
                print("      \(type(of: w)) “\(w.title)” \(Int(w.frame.width))×\(Int(w.frame.height)) level \(w.level.rawValue)")
            }
        case "export":
            let o = ExportPanel.Options()
            let url = URL(fileURLWithPath: rest)
            o.format = Exporter.Format.allCases.first { $0.rawValue == url.pathExtension } ?? .png
            o.fine = 0
            o.reveal = false
            o.volume = try front().editor.comic.volume ?? Volume(pages: 354)
            ExportPanel.export(try front().editor, o, to: url)
        case "link": Links.open(URL(string: rest)!)
        case "agent":
            print(
                "      "
                    + (try await agent(parts[1], parts.dropFirst(2).joined(separator: " "))).replacingOccurrences(
                        of: "\n", with: "\n      "))
        case "undo": now().undo?.undo()
        case "redo": now().undo?.redo()
        case "story":
            guard let t = StoryTemplate.named(parts[1]) else { throw Problem("no such story") }
            Guide.shared.pick(t)
        case "step":
            guard let s = Guide.Step.allCases.first(where: { "\($0)" == rest }) else { throw Problem("no such step") }
            Guide.shared.go(s)
        case "idea": Guide.shared.change("Change Idea", merge: "idea") { $1.idea = rest }
        case "typeset": try typeset(to: URL(fileURLWithPath: rest))
        case "book", "read":
            // “book ferry.pdf” opens one to have pictures made for it. “read” waits until whoever reads it is done.
            if verb == "book" { Guide.shared.open(book: URL(fileURLWithPath: rest)) }
            for _ in 0..<400 {
                await settle(0.05)
                if !Guide.shared.editor.isWorking { return }
            }
            throw Problem("still reading after twenty seconds")
        case "warning":
            // What somebody gets to read before a book goes to Suddenly, to OpenRouter or to a server of their own.
            guard let book = Guide.shared.plan.book?.text else { throw Problem("there is no book") }
            let desk: AI.Desk =
                rest == "plan" ? .plan(left: 3) : rest == "router" ? .router("anthropic/claude-sonnet-5.6") : .own("10.0.0.7")
            let (text, button) = AI.warning(before: book, for: desk, judged: rest == "router")
            print("      \(text.replacingOccurrences(of: "\n\n", with: "\n      "))\n      [\(button)]")
        case "alert":
            guard let b = try alert().buttons.first(where: { $0.title == rest }) else {
                throw Problem("its buttons are \(try alert().buttons.map(\.title))")
            }
            b.performClick(nil)
        case "choose":
            // “choose 2” ticks or unticks the second scene, and “choose cover 2” takes the second idea for the cover.
            let isCover = parts[1] == "cover"
            let id = try suggestion(numbers, cover: isCover)
            Guide.shared.change("Choose") { _, p in
                if isCover { p.book?.cover = id } else { p.book?.chosen.formSymmetricDifference([id]) }
            }
        case "point": Guide.shared.pointedScene = try suggestion(numbers, cover: false)
        case "way", "reader":
            // Who does it: “way drawn” for the pictures, “reader agent” for reading a book.
            if verb == "way" { Guide.shared.way = Guide.Way(rawValue: rest) } else { Guide.shared.reader = Guide.Reader(rawValue: rest) }
            if rest == "agent" { Guide.shared.callAgent() }
        case "suggest": Guide.shared.haveItRead()
        case "titles":
            // “titles classic” sets the title on the cover like a book’s.
            guard let kind = TitleStyle(rawValue: rest) else { throw Problem("no such letters") }
            try front().editor.entitle(in: kind)
        case "tell":
            // “tell storybook” or “tell comic”, for the comic being planned or the one that is open.
            if now().plan == nil {
                try front().editor.tellStories(rest == "storybook")
            } else {
                Guide.shared.tellStories(rest == "storybook")
            }
        case "stage":
            let start = CACurrentMediaTime()
            while Guide.shared.onStage != Guide.shared.scene {
                guard CACurrentMediaTime() - start < 5 else { throw Problem("nothing on the stage after five seconds") }
                await settle(0.02)
            }
            print(String(format: "      on the stage after %.0f ms", (CACurrentMediaTime() - start) * 1000))
        case "actor":
            // “actor man dad.png” writes one of the drawn actors to a file, as a photo of somebody whose background is gone.
            guard let who = Player(rawValue: parts[1]), let data = Exporter.png(who.picture(height: 900)) else {
                throw Problem("no such actor")
            }
            try data.write(to: URL(fileURLWithPath: parts.dropFirst(2).joined(separator: " ")))
        case "faces":
            // “faces DAD: a.jpg|b.jpg” is for him, without a name they are for whoever they suit.
            let to = rest.firstIndex(of: ":").map { String(rest[..<$0]) }
            let files = rest.dropFirst(to.map { $0.count + 1 } ?? 0).trimmingCharacters(in: .whitespaces)
            let casting = now().plan == nil ? try front().casting : Guide.shared.casting
            casting.take(files.components(separatedBy: "|").map { .file(URL(fileURLWithPath: $0)) }, for: to)
            for _ in 0..<400 {
                await settle(0.05)
                if casting.reading.isEmpty { break }
            }
        case "close":
            let d = try front().document as! NSDocument
            d.updateChangeCount(.changeCleared)
            d.close()
        case "drop":
            // Positions are on the page, like clicks. Uses a pasteboard of its own, never the person’s.
            let w = try front().window!
            let canvas = try canvas(in: w)
            let board = NSPasteboard.withUniqueName()
            let names = rest.components(separatedBy: " ").dropFirst(2).joined(separator: " ")
            board.writeObjects(
                names.hasPrefix("cast:")
                    ? [names as NSString] : names.components(separatedBy: "|").map { URL(fileURLWithPath: $0) as NSURL })
            let drag = Drag(
                board, canvas.convert(NSPoint(x: numbers[0] + CanvasView.margin, y: numbers[1] + CanvasView.margin), to: nil), w)
            guard canvas.draggingEntered(drag) == .copy, canvas.performDragOperation(drag) else { throw Problem("the drop was refused") }
            canvas.draggingEnded(drag)
            board.releaseGlobally()
        case "drop-in":
            // “drop-in ferry.pdf” lets go of files over the window in front, wherever it takes them.
            let w = try top()
            let board = NSPasteboard.withUniqueName()
            board.writeObjects(rest.components(separatedBy: "|").map { URL(fileURLWithPath: $0) as NSURL })
            func taker(_ v: NSView) -> NSView? {
                if !v.registeredDraggedTypes.isEmpty { return v }
                for s in v.subviews { if let t = taker(s) { return t } }
                return nil
            }
            guard let v = w.contentView.flatMap(taker) else { throw Problem("nothing here takes files") }
            let drag = Drag(board, v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), w)
            let into = v.draggingEntered(drag)
            guard into != [], v.prepareForDragOperation(drag), v.performDragOperation(drag) else {
                throw Problem("the drop was refused by \(type(of: v)), \(into.rawValue)")
            }
            v.concludeDragOperation(drag)
            v.draggingEnded(drag)
            await settle(0.3)
            board.releaseGlobally()
        case "dock":
            // “dock ferry.pdf|notes.pdf” lets go of files over the icon in the Dock.
            NSApp.delegate?.application?(NSApp, open: rest.components(separatedBy: "|").map { URL(fileURLWithPath: $0) })
        case "printout":
            let op = try (front().document as! NSDocument).printOperation(withSettings: [:])
            op.printInfo.jobDisposition = .save
            op.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = URL(fileURLWithPath: rest)
            op.showsPrintPanel = false
            op.showsProgressPanel = false
            guard op.run() else { throw Problem("printing failed") }
        case "tool": try front().editor.tool = Tool(rawValue: rest) ?? .select
        case "menu": try menu(rest)
        case "direct":
            // “direct close”, “direct beach night” or “direct DAD+MIA”, for the selected panels.
            if let shot = Staging.Shot(rawValue: rest) {
                try front().editor.direct(shot: shot)
            } else if let place = Place(rawValue: parts[1]) {
                try front().editor.direct(setting: .init(place, night: parts.contains("night")))
            } else {
                try front().editor.direct(who: rest == "nobody" ? [] : rest.components(separatedBy: "+"))
            }
        case "shot": try shoot(rest, of: top())
        case "shot-popover": try shoot(rest, of: popover())
        case "shot-alert":
            guard let w = NSApp.windows.compactMap(\.attachedSheet).first else { throw Problem("nothing is asked") }
            try shoot(rest, of: w)
        case "expect": try expect(parts[1], parts.dropFirst(2).joined(separator: " "))
        case "monkey": try await monkey(UInt64(numbers[0]), Int(numbers[1]))
        case "print": print(rest)
        case "print-notice": print("      the app says: \(now().notice ?? "nothing")")
        default: throw Problem("unknown step")
        }
        await settle()
        if !verb.hasPrefix("shot") && verb != "print" { print("ok    \(line)") }
    }

    /// The scene or the cover with this number among what was suggested.
    private static func suggestion(_ numbers: [Double], cover: Bool) throws -> UUID {
        guard let ideas = Guide.shared.plan.book?.ideas else { throw Problem("there is no book") }
        let all = cover ? ideas.covers.map(\.id) : ideas.scenes.map(\.id)
        guard let n = numbers.first.map({ Int($0) - 1 }), all.indices.contains(n) else { throw Problem("there are \(all.count) of them") }
        return all[n]
    }

    /// The question that is waiting for an answer.
    private static func alert() throws -> (words: String, buttons: [NSButton]) {
        guard let w = NSApp.windows.compactMap(\.attachedSheet).first, let v = w.contentView else { throw Problem("nothing is asked") }
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let parts = all(v)
        return (
            parts.compactMap { $0 as? NSTextField }.map(\.stringValue).filter { !$0.isEmpty }.joined(separator: " "),
            parts.compactMap { $0 as? NSButton }
        )
    }

    /// Writes a small book the way writing apps do: a title page, then three chapters with a head and a number on every page.
    private static func typeset(to url: URL) throws {
        let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Easter", "Christmas", "May Day"]
        let chapters = [1: "The Empty Harbour", 5: "Fog", 8: "What the Rope Remembered"]
        var box = CGRect(x: 0, y: 0, width: 396, height: 612)
        let info = [kCGPDFContextTitle: "The Last Ferry", kCGPDFContextAuthor: "Ana Reis"] as CFDictionary
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, info) else { throw Problem("cannot write \(url.path)") }
        func text(_ s: String, _ size: CGFloat, in r: CGRect, centered: Bool = false) {
            let p = NSMutableParagraphStyle()
            p.alignment = centered ? .center : .justified
            p.lineSpacing = 2.5
            p.firstLineHeadIndent = centered ? 0 : 14
            p.hyphenationFactor = centered ? 0 : 1
            let font = NSFont(name: "Baskerville", size: size) ?? .systemFont(ofSize: size)
            let set = CTFramesetterCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .paragraphStyle: p]))
            CTFrameDraw(CTFramesetterCreateFrame(set, CFRange(), CGPath(rect: r, transform: nil), nil), ctx)
        }
        ctx.beginPDFPage(nil)
        text("The Last Ferry", 30, in: CGRect(x: 40, y: 330, width: 316, height: 60), centered: true)
        text("Ana Reis", 15, in: CGRect(x: 40, y: 270, width: 316, height: 30), centered: true)
        ctx.endPDFPage()
        for (i, day) in days.enumerated() {
            let n = i + 1
            ctx.beginPDFPage(nil)
            let isFirst = chapters[n] != nil
            if let name = chapters[n] {
                text(
                    "Chapter \(["One", "Two", "Three"][chapters.keys.filter { $0 < n }.count])", 13,
                    in: CGRect(x: 54, y: 488, width: 288, height: 24), centered: true)
                text(name, 20, in: CGRect(x: 54, y: 452, width: 288, height: 32), centered: true)
            } else {
                text(n % 2 == 0 ? "Ana Reis" : "The Last Ferry", 9, in: CGRect(x: 54, y: 556, width: 288, height: 16), centered: true)
            }
            let told =
                [
                    "On \(day) the harbour was empty when Marta came down with the keys. She counted the boats, as she had every morning for thirty years, and there was one too few. The rope was still there, and it was dry.",
                    "“He took it,” said her brother, who never took anything but his time, and he sat down on the wall to look at the place where the boat had been.",
                    "Behind the lighthouse the fog was coming in, and nobody rang the bell for it. The ferry lay where it always lay, with one lamp burning in the wheelhouse that nobody had lit.",
                    "Marta put the keys back into her coat. After \(day) she would go to look for him herself, if it took her all winter and every ferry there was.",
                ] + (isFirst ? [] : ["“You’ll need the small boat,” her brother said. “And a coat that isn’t yours.”"])
            text(told.joined(separator: "\n"), 12, in: CGRect(x: 54, y: 70, width: 288, height: isFirst ? 360 : 470))
            text("\(n)", 9, in: CGRect(x: 54, y: 34, width: 288, height: 16), centered: true)
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    /// Does what an agent would: starts the helper inside the app, asks it for one thing and waits. Meanwhile the app goes on, as it has to.
    private static func agent(_ tool: String, _ arguments: String) async throws -> String {
        let p = Process()
        let into = Pipe()
        let out = Pipe()
        p.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/suddenly")
        p.arguments = ["mcp"]
        p.standardInput = into
        p.standardOutput = out
        try p.run()
        for m in [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"codex","version":"1"}}}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments.isEmpty ? "{}" : arguments)}}"#,
        ] { into.fileHandleForWriting.write(Data((m + "\n").utf8)) }
        for try await line in out.fileHandleForReading.bytes.lines {
            guard let m = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], m["id"] as? Int == 2 else { continue }
            try into.fileHandleForWriting.close()
            guard let r = m["result"] as? [String: Any], let text = (r["content"] as? [[String: Any]])?.first?["text"] as? String else {
                throw Problem(line)
            }
            if r["isError"] as? Bool == true { throw Problem(text) }
            return text
        }
        throw Problem("the helper said nothing")
    }

    /// Positions are on the page, in points.
    private static func pointer(_ verb: String, _ n: [Double], _ words: Set<String>) async throws {
        let w = try front().window!
        let canvas = try canvas(in: w)
        func place(_ x: Double, _ y: Double) -> NSPoint {
            canvas.convert(NSPoint(x: x + CanvasView.margin, y: y + CanvasView.margin), to: nil)
        }
        var flags: NSEvent.ModifierFlags = []
        if words.contains("shift") { flags.insert(.shift) }
        if words.contains("option") { flags.insert(.option) }
        func send(_ t: NSEvent.EventType, _ p: NSPoint, _ clicks: Int = 1) throws {
            guard
                let e = NSEvent.mouseEvent(
                    with: t, location: p, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
            else { throw Problem("no event") }
            w.sendEvent(e)
        }
        let a = place(n[0], n[1])
        try send(.leftMouseDown, a)
        if verb == "drag" {
            let b = place(n[2], n[3])
            let steps = n.count > 4 ? Int(n[4]) : 12
            var times: [Double] = []
            let began = CACurrentMediaTime()
            for i in 1...steps {
                // There and back again, for the long ones.
                let t = steps > 12 ? abs(sin(CGFloat(i) / 25)) : CGFloat(i) / CGFloat(steps)
                let start = CACurrentMediaTime()
                try send(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                canvas.displayIfNeeded()
                times.append((CACurrentMediaTime() - start) * 1000)
                await settle(0.008)
            }
            try send(.leftMouseUp, b)
            if words.contains("quietly") { return }
            times.sort()
            // Rests of 8 ms between steps cap this at 125.
            print(
                String(
                    format: "      each step took %.1f ms, the slowest %.1f ms; %.0f steps a second", times[times.count / 2], times.last!,
                    Double(steps) / (CACurrentMediaTime() - began)))
        } else {
            try send(.leftMouseUp, a)
            if words.contains("twice") {
                try send(.leftMouseDown, a, 2)
                try send(.leftMouseUp, a, 2)
            }
        }
    }

    /// Uses the app at random, then checks what must hold whatever anyone does: every page can still be laid out,
    /// undoing everything gives back the comic it started with, redoing everything gives back the result, and saving keeps all of it.
    private static func monkey(_ seed: UInt64, _ count: Int) async throws {
        var dice = Dice(seed)
        var recent: [String] = []
        let e = try front().editor
        let first = e.comic
        let canvas = try canvas(in: front().window!)
        let casting = try front().casting
        let commands = [
            "Edit>Duplicate", "Edit>Delete", "Edit>Select All", "Page>Add Page", "Page>Duplicate Page", "Page>Delete Page",
            "Page>Next Page", "Page>Previous Page", "Page>Fit Layout to Pictures", "Page>Add Cover", "Page>Add Back Cover",
            "Page>Tell It Like a Storybook",
            "Page>Fit Layout, Slanted", "Page>Split Panel Top and Bottom", "Page>Split Panel Left and Right", "Page>Remove Panel",
            "Arrange>Bring to Front", "Arrange>Send to Back", "Arrange>Join Balloons",
            "Arrange>Separate Balloons", "Tools>Letter This Page from Script", "Tools>Letter All Pages from Script",
            "Tools>Build Pages from Script", "View>Zoom In", "View>Zoom Out", "View>Fit Page in Window", "View>Pages", "View>Script",
            "View>Cast",
        ]
        let keys: [(String, UInt16)] = [
            ("\t", 48), ("\u{19}", 48), ("\u{7f}", 51), ("\r", 36), ("\u{1b}", 53), ("\u{F702}", 123), ("\u{F703}", 124), ("\u{F700}", 126),
            ("\u{F701}", 125), ("\u{F72C}", 116), ("\u{F72D}", 121),
        ]
        let words = ["Zap", "What now?", "I…", "no NO *no*", "Åh, señor!", "🙂", " ", "supercalifragilisticexpialidocious", "10%"]
        func roll(_ n: Int) -> Int { Int(dice.next() * Double(n)) }
        func pick<T>(_ all: [T]) -> T { all[roll(all.count)] }
        func some(_ r: ClosedRange<Double>) -> Double { r.lowerBound + dice.next() * (r.upperBound - r.lowerBound) }
        // Mostly on the page, sometimes just off it, and often exactly on something.
        // Only where it can be seen: at the window’s edge AppKit waits for a real button to come up.
        func spot() -> [Double] {
            let seen = canvas.visibleRect.insetBy(dx: 12, dy: 12).offsetBy(dx: -CanvasView.margin, dy: -CanvasView.margin)
            for _ in 0..<40 {
                var p = CGPoint(x: some(-25...e.comic.size.width + 25), y: some(-25...e.comic.size.height + 25))
                if roll(3) == 0, !e.page.elements.isEmpty { p = pick(e.page.elements).center }
                if seen.contains(p) { return [p.x, p.y] }
            }
            return [seen.midX, seen.midY]
        }
        func tweak() -> String {
            switch roll(22) {
            case 0:
                let l = pick(Look.allCases)
                e.editPanels("Change Look") { $0.look = l }
                return "panel look \(l)"
            case 1:
                let v = some(0...log(6))
                e.editPanels("Zoom Picture", merge: "zoom") { $0.picture?.zoom = exp(v) }
                return "zoom"
            case 2:
                e.editPanels("Flip Picture") { $0.picture?.flipped.toggle() }
                return "flip"
            case 3:
                e.editPanels("Break the Border") { $0.popsOut.toggle() }
                return "break the border"
            case 4:
                e.editPanels("Bleed") { $0.bleeds.toggle() }
                return "bleed"
            case 5:
                let k = pick(Backdrop.Kind.allCases)
                e.editPanels("Background") { $0.backdrop.kind = k }
                return "backdrop \(k)"
            case 6:
                let k = pick(Balloon.Kind.allCases)
                e.editBalloon("Change Balloon") { $0.kind = k }
                return "balloon \(k)"
            case 7:
                let v = some(0.5...3)
                e.editBalloon("Lettering Size", merge: "bscale") { $0.scale = v }
                return "balloon scale"
            case 8:
                let b = some(-1...1)
                let w = some(0.4...2.2)
                e.editBalloon("Tail") {
                    for i in $0.tails.indices {
                        $0.tails[i].bend = b
                        $0.tails[i].width = w
                    }
                }
                return "tail"
            case 9:
                e.editBalloon("Add Tail") { $0.tails.append(Tail(tip: CGPoint(x: $0.center.x + 14, y: $0.center.y + 58))) }
                return "add tail"
            case 10:
                let s = pick(SoundEffect.Shape.allCases)
                let a = some(0...1.4)
                e.editEffect("Warp") {
                    $0.shape = s
                    $0.amount = a
                }
                return "warp \(s) \(a)"
            case 11:
                let v = some(log(10)...log(320))
                let r = some(-1.57...1.57)
                e.editEffect("Size", merge: "esize") {
                    $0.size = exp(v)
                    $0.rotation = r
                }
                return "effect size"
            case 12:
                let d = some(0...24)
                let o = some(0...10)
                e.editEffect("Depth", merge: "depth") {
                    $0.depth = d
                    $0.outlineWidth = o
                }
                return "effect depth"
            case 13:
                let v = some(6...22)
                e.change("Lettering Size", merge: "lsize") { $0.style.letteringSize = v }
                return "lettering size"
            case 14:
                let l = pick(Look.allCases)
                e.change("Change Look") { $0.style.look = l }
                return "look \(l)"
            case 15:
                let t = pick(words)
                if roll(2) == 0 { e.change("Cover Title") { $0.title = t } } else { e.change("Cover By") { $0.author = t } }
                return "the cover says \(t)"
            case 16:
                let v = some(9...40)
                e.restyle("Lettering Size", "booksize") { $0.storybook?.size = v }
                return "book size \(v)"
            case 17:
                let v = some(Comic.roomForWords)
                if e.page.words != nil { e.reshape("Room for Words", merge: "room") { $0.words = v } }
                return "room \(v)"
            case 18:
                let on = e.page.words == nil
                if e.page.role == nil { e.makeRoomForWords(on) }
                return "words on this page: \(on)"
            case 19:
                let t = pick(TitleStyle.allCases)
                e.entitle(in: t)
                return "titles \(t)"
            case 20:
                let v = some(-0.08...0.6)
                let c = roll(2) == 0
                e.editEffect("Letter Spacing", merge: "spacing") {
                    $0.spacing = v
                    $0.allCaps = c
                    $0.glows = !c
                }
                return "spacing \(v)"
            default:
                guard e.comic.pages.count > 1 else { return "nothing" }
                let a = roll(e.comic.pages.count)
                let b = roll(e.comic.pages.count + 1)
                e.movePage(a, before: b)
                return "move page \(a) before \(b)"
            }
        }
        func people() -> String {
            let cast = e.comic.cast.map(\.name)
            guard cast.count > 1 else {
                if roll(2) == 0 {
                    casting.introduce()
                    return "whoever talks joins"
                }
                let r = pick(["dad", "daughter", "dog", "robot"])
                casting.add(r)
                return "add a \(r)"
            }
            let who = pick(cast)
            let other = pick(cast)
            switch roll(16) {
            case 0:
                casting.remove(who)
                return "remove \(who)"
            case 1:
                let p = pick(Player.allCases)
                casting.play(who, p)
                return "\(p) plays \(who)"
            case 2:
                let n = pick(["Zoë", "Mr. O’Neil", "Bo", other])
                casting.rename(who, to: n)
                return "rename \(who) \(n)"
            case 3:
                casting.swap(who, other)
                return "swap \(who) and \(other)"
            case 4:
                casting.describe(who, pick(words))
                return "describe \(who)"
            case 5, 6:
                let s = pick(Staging.Shot.allCases)
                e.direct(shot: s)
                return "direct \(s)"
            case 7, 8:
                let p = pick(Place.allCases)
                let n = roll(2) == 0
                e.direct(setting: .init(p, night: n))
                return "direct \(p)\(n ? " by night" : "")"
            case 9, 10:
                let all = Array(Set([who, other]))
                e.direct(who: roll(4) == 0 ? [] : all)
                return "direct \(all.joined(separator: "+"))"
            case 11, 12, 13:
                e.stageCast()
                return "place the cast"
            default:
                let at = spot()
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                board.writeObjects(["cast:\(who)" as NSString])
                let drag = Drag(
                    board, canvas.convert(NSPoint(x: at[0] + CanvasView.margin, y: at[1] + CanvasView.margin), to: nil), canvas.window!)
                if canvas.draggingEntered(drag) == .copy { _ = canvas.performDragOperation(drag) }
                canvas.draggingEnded(drag)
                return "drop \(who) at \(at)"
            }
        }
        func check() throws {
            for (i, page) in e.comic.pages.enumerated() {
                let homes = Set(page.root.panels.map(\.id))
                for case .sticker(let s) in page.elements {
                    if let h = s.within, !homes.contains(h) {
                        throw Problem("\(s.who ?? "somebody") on page \(i + 1) stands in a panel that is gone")
                    }
                }
                let l = e.comic.layout(page)
                guard !l.panels.isEmpty || page.root.panels.isEmpty else { throw Problem("page \(i + 1) lost its panels") }
                for p in l.panels {
                    let b = p.bounds
                    guard b.width.isFinite, b.height.isFinite, b.minX.isFinite, b.minY.isFinite, b.width > 0, b.height > 0 else {
                        throw Problem("page \(i + 1) has a panel at \(b)")
                    }
                }
                for x in page.elements {
                    guard x.center.x.isFinite, x.center.y.isFinite else { throw Problem("something on page \(i + 1) is nowhere") }
                }
                guard Set(page.root.panels.map(\.id)).count == page.root.panels.count,
                    Set(page.elements.map(\.id)).count == page.elements.count
                else { throw Problem("page \(i + 1) has twins") }
            }
            guard e.comic.pages.indices.contains(e.pageIndex) else {
                throw Problem("page \(e.pageIndex + 1) of \(e.comic.pages.count) is open")
            }
            var bound = e.comic
            bound.bind()
            guard bound == e.comic, !e.comic.story.isEmpty else {
                throw Problem("the covers are out of place: \(e.comic.pages.map { $0.role?.rawValue ?? "page" })")
            }
        }
        var singles = 0
        var joined: [String] = []
        for i in 0..<count {
            var did = ""
            let before = e.comic
            let page = e.pageIndex
            do {
                switch roll(100) {
                case 0..<17:
                    let p = spot()
                    let how = pick(["", "", "", "shift", "twice", "twice"])
                    did = "click \(p) \(how)"
                    try await pointer("click", p, [how])
                case 17..<35:
                    let p = spot() + spot() + [5]
                    let how = pick(["", "", "shift", "option"])
                    did = "drag \(p) \(how)"
                    try await pointer("drag", p, [how, "quietly"])
                case 35..<42:
                    e.tool = pick(Tool.allCases)
                    did = "tool \(e.tool)"
                case 42..<53:
                    let k = pick(keys)
                    did = "key \(k.1)"
                    try key(k.0, k.1, roll(4) == 0 ? .shift : [])
                case 53..<57:
                    if e.typing != nil {
                        let w = pick(words)
                        did = "type \(w)"
                        for c in w { try key(String(c), 0) }
                    }
                case 57..<68: did = tweak()
                case 68..<80: did = people()
                case 80..<91:
                    did = pick(commands)
                    try menu(did)
                case 91..<97:
                    did = "undo"
                    if e.undo?.canUndo == true { e.undo?.undo() }
                default:
                    did = "redo"
                    if e.undo?.canRedo == true { e.undo?.redo() }
                }
            } catch is Problem {}  // A command that isn’t available just now.
            recent.append(did)
            if recent.count > 8 { recent.removeFirst() }
            if e.comic.pages.count > 12 { e.deletePage(roll(e.comic.pages.count)) }
            await pause()
            // Double-clicking an empty panel asks for a picture.
            if let w = canvas.window, let s = w.attachedSheet {
                w.endSheet(s, returnCode: .cancel)
                await pause()
            }
            if i % 25 == 0 { canvas.displayIfNeeded() }
            // Now and then, one step back and one forth. Work in the background would get in between, so not then.
            let after = e.comic
            if after != before, !e.isWorking, e.beingDressed == 0, roll(3) == 0, !did.hasPrefix("undo"), !did.hasPrefix("redo") {
                e.undo?.undo()
                await pause()
                let undone = e.comic
                e.undo?.redo()
                await pause()
                guard e.comic == after else {
                    throw Problem(
                        "after \(i + 1) actions, undo and redo of “\(did)” on page \(page + 1) don’t give the same comic back\(difference(after, e.comic))"
                    )
                }
                if undone == before { singles += 1 } else { joined.append(did) }
            }
            do { try check() } catch {
                throw Problem("after \(i + 1) actions, \(error.localizedDescription). The last ones: \(recent.joined(separator: ", "))")
            }
        }
        e.typing = nil
        for _ in 0..<100 {
            await settle(0.05)
            if !e.isWorking, e.beingDressed == 0 { break }
        }
        await pause()
        let last = e.comic
        var back = 0
        var forth = 0
        while e.undo?.canUndo == true, back < 20_000 {
            e.undo?.undo()
            back += 1
            if back % 50 == 0 { await settle(0.001) }
        }
        guard e.comic == first else {
            throw Problem("undoing all \(back) steps doesn’t give the first comic back\(difference(first, e.comic))")
        }
        // As many as were undone: a session that ends with an undo of its own has more to redo than that.
        while e.undo?.canRedo == true, forth < back {
            e.undo?.redo()
            forth += 1
            if forth % 50 == 0 { await settle(0.001) }
        }
        guard forth == back, e.comic == last else {
            throw Problem("undoing \(back) steps and redoing \(forth) doesn’t give the result back\(difference(last, e.comic))")
        }
        print(
            "      \(singles) single steps gave back the comic of just before, \(joined.count) went further: \(joined.joined(separator: " | "))"
        )
        let read = try ComicPackage.read(ComicPackage.wrapper(last, store: e.store)).0
        guard read == last else { throw Problem("saving changes the comic\(difference(last, read))") }
        print(
            "      \(count) actions, \(back) steps back and \(forth) forth; \(last.pages.count) pages, \(last.pages.reduce(0) { $0 + $1.root.panels.count }) panels, \(last.pages.reduce(0) { $0 + $1.elements.count }) balloons and effects"
        )
    }

    /// Lets an event go by, as there always is between two things a person does. The undo manager goes by those.
    private static func pause() async {
        if let e = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
            context: nil, subtype: 0, data1: 0, data2: 0)
        {
            NSApp.postEvent(e, atStart: false)
        }
        await settle(0.004)
    }

    /// The first place where two comics differ.
    private static func difference(_ a: Comic, _ b: Comic) -> String {
        if a.pages.count != b.pages.count { return ": \(a.pages.count) pages became \(b.pages.count)" }
        if a.style != b.style { return ": the style changed" }
        if a.script != b.script { return ": the script changed" }
        for (i, (x, y)) in zip(a.pages, b.pages).enumerated() where x != y {
            if x.root != y.root { return ": the panels of page \(i + 1) changed" }
            for (p, q) in zip(x.elements, y.elements) where p != q { return ": page \(i + 1) had \(p), now \(q)" }
            return ": page \(i + 1) changed"
        }
        return ": \(a.title), \(a.size) became \(b.title), \(b.size)"
    }

    private static func canvas(in w: NSWindow) throws -> CanvasView {
        func find(_ v: NSView) -> CanvasView? { v as? CanvasView ?? v.subviews.lazy.compactMap(find).first }
        guard let c = w.contentView.flatMap(find) else { throw Problem("no canvas") }
        return c
    }

    private static func key(_ s: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws {
        let w = try top()
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let e = NSEvent.keyEvent(
                    with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false,
                    keyCode: code)
            else { continue }
            // Shortcuts like the one for a button are asked for in another way.
            if flags.contains(.command) {
                if t == .keyDown, !w.performKeyEquivalent(with: e) { throw Problem("nothing answers to that") }
            } else {
                w.sendEvent(e)
            }
        }
    }

    private static func menu(_ path: String) throws {
        var menu = NSApp.mainMenu!
        var item: NSMenuItem?
        for t in path.components(separatedBy: ">") {
            guard let i = menu.items.first(where: { $0.title == t || $0.submenu?.title == t }) else { throw Problem("no menu item \(t)") }
            item = i
            if let s = i.submenu { menu = s }
        }
        guard let item, let action = item.action else { throw Problem("not a command") }
        let w = try front()
        if let v = w as NSMenuItemValidation?, w.responds(to: action), !v.validateMenuItem(item) {
            throw Problem("the command is disabled")
        }
        var r: NSResponder? = w.window?.firstResponder
        while let x = r {
            if x.responds(to: action) {
                x.perform(action, with: item)
                return
            }
            r = x.nextResponder
        }
        if let d = w.document as? NSDocument, d.responds(to: action) {
            d.perform(action, with: item)
            return
        }
        if let um = w.editor.undo {
            if path.hasSuffix("Undo") {
                um.undo()
                return
            }
            if path.hasSuffix("Redo") {
                um.redo()
                return
            }
        }
        guard NSApp.sendAction(action, to: item.target, from: item) else { throw Problem("nothing handled it") }
    }

    /// What a person would be looking at: a sheet, the reader, or the comic itself.
    private static func top() throws -> NSWindow {
        guard let w = NSApp.orderedWindows.first(where: { $0.isVisible && $0.frame.width > 100 }) else { throw Problem("no window") }
        return w
    }

    /// Clicks a point of the top window by way of the event queue, like a real click.
    /// Counted in points from its top left corner; negative numbers count from the bottom right.
    private static func tap(_ n: [Double]) async throws {
        let w = try top()
        let n = [n[0] < 0 ? w.frame.width + n[0] : n[0], n[1] < 0 ? w.frame.height + n[1] : n[1]]
        func event(_ t: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: t, location: NSPoint(x: n[0], y: w.frame.height - n[1]), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { throw Problem("no click") }
        guard (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] == nil else {
            return try await press(w, down, up)
        }
        NSApp.postEvent(down, atStart: false)
        NSApp.postEvent(up, atStart: false)
    }

    /// On a Mac that is locked, a click from the queue takes the window away, and no button ever feels one. So buttons are pressed the way the
    /// keyboard does it, and everything else gets its click right here.
    private static func press(_ w: NSWindow, _ down: NSEvent, _ up: NSEvent) async throws {
        awaken()
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let frame = w.contentView?.superview
        if let b = frame?.hitTest(down.locationInWindow) as? NSButton, b.action == nil {
            b.performClick(nil)
            return
        }
        // What the keyboard goes to when it goes to a button that isn't a view of its own.
        let focus = frame.map(all)?.filter {
            "\(type(of: $0))".contains("KeyViewProxy") && $0.convert($0.bounds, to: nil).contains(down.locationInWindow)
        }
        if let v = focus?.min(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }), w.makeFirstResponder(v) {
            await settle(0.1)
            try key(" ", 49)
            return
        }
        // Some wait in the queue for the end of a click, so that has to be there first.
        NSApp.postEvent(up, atStart: false)
        w.sendEvent(down)
        if let rest = NSApp.nextEvent(matching: .leftMouseUp, until: nil, inMode: .default, dequeue: true) { w.sendEvent(rest) }
    }

    private static func refresh(_ v: NSView) {
        v.layoutSubtreeIfNeeded()
        v.displayIfNeeded()
        v.subviews.forEach(refresh)
    }

    /// Draws windows the way they look while somebody uses them, for pictures of the app, without taking the screen from whoever is at it.
    private static func awaken() {
        let yes = imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)
        for name in ["_hasActiveAppearance", "_hasKeyAppearance", "_hasMainAppearance", "isKeyWindow", "isMainWindow"] {
            if let m = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) { method_setImplementation(m, yes) }
        }
        for w in NSApp.windows where w.isVisible {
            for n in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] {
                NotificationCenter.default.post(name: n, object: w)
            }
            w.contentView?.superview?.needsDisplay = true
            w.display()
        }
    }

    /// What has popped up over the window, if anything has.
    private static func popover() throws -> NSWindow {
        guard let w = NSApp.windows.first(where: { $0.isVisible && "\(type(of: $0))".contains("Popover") }) else {
            throw Problem("nothing has popped up")
        }
        return w
    }

    private static func shoot(_ path: String, of w: NSWindow) throws {
        w.displayIfNeeded()
        // With the display asleep nothing reaches the screen, so the window draws itself into a picture. Glass and shadows are missing from those.
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
            guard let v = w.contentView?.superview,
                let ctx = CGContext(
                    data: nil, width: Int(v.bounds.width) * 2, height: Int(v.bounds.height) * 2, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw Problem("nothing to draw") }
            ctx.scaleBy(x: 2, y: 2)
            ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
            ctx.fill(v.bounds)
            refresh(v)
            func draw(_ part: NSView, _ seen: CGRect, on paper: Bool) {
                let place = part.convert(seen, to: v)
                if paper {
                    ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
                    ctx.fill(place)
                }
                if let r = part.bitmapImageRepForCachingDisplay(in: seen) {
                    part.cacheDisplay(in: seen, to: r)
                    if let i = r.cgImage { ctx.draw(i, in: place) }
                }
            }
            draw(v, v.bounds, on: false)
            // What sits in glass has to be drawn once more by itself.
            func glass(_ x: NSView) {
                for y in x.subviews {
                    if "\(type(of: y))".contains("Glass"), let inside = y.subviews.first {
                        draw(inside, inside.bounds, on: true)
                        scrolling(inside)
                    } else {
                        glass(y)
                    }
                }
            }
            // And so has what scrolls in there.
            func scrolling(_ x: NSView) {
                if let s = x as? NSScrollView, let d = s.documentView {
                    draw(d, d.convert(s.contentView.bounds, from: s.contentView).intersection(d.bounds), on: false)
                } else {
                    x.subviews.forEach(scrolling)
                }
            }
            glass(v)
            guard let png = ctx.makeImage().flatMap(Exporter.png) else { throw Problem("nothing drawn") }
            try png.write(to: URL(fileURLWithPath: path))
            return
        }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { throw Problem("cannot capture") }
        let parent = w
        guard
            let image = unsafeBitCast(f, to: Capture.self)(.null, 1 << 3, UInt32(parent.windowNumber), 1 << 0 | 1 << 3)?
                .takeRetainedValue(), let png = Exporter.png(image)
        else { throw Problem("nothing captured") }
        try png.write(to: URL(fileURLWithPath: path))
    }

    private static func expect(_ what: String, _ value: String) throws {
        if what == "windows" {
            let n = NSApp.windows.filter { $0.isVisible && $0.frame.width > 100 }.count
            guard "\(n)" == value else { throw Problem("there are \(n) windows") }
            return
        }
        if what == "documents" {
            let n = NSDocumentController.shared.documents.count
            guard "\(n)" == value else { throw Problem("there are \(n) documents") }
            return
        }
        if what == "visited" {
            guard let last = Browser.visited.last?.absoluteString, last.contains(value) else {
                throw Problem("the browser was sent to \(Browser.visited.last?.absoluteString ?? "nowhere")")
            }
            return
        }
        if what == "connected" {
            let is_ = Account.shared.connection == nil ? "no" : "yes"
            guard is_ == value else { throw Problem("connected: \(is_)") }
            return
        }
        if what == "agents" {
            let on = KnownAgent.allCases.filter(AgentSetup.standard.isConnected).map(\.rawValue).joined(separator: " ")
            guard (on.isEmpty ? "none" : on) == value else { throw Problem("connected agents: \(on)") }
            return
        }
        if what == "clipboard" {
            let t = NSPasteboard.app.string(forType: .string) ?? "nothing"
            guard t.hasPrefix(value) else { throw Problem("the clipboard has: \(t.prefix(200))") }
            return
        }
        if what == "reading" {
            // Asks the reader’s layers where the panel ended up, the right way up.
            guard let v = NSApp.windows.compactMap({ $0.contentView as? ReaderView }).first(where: { $0.window?.isVisible == true }) else {
                throw Problem("the reader isn’t open")
            }
            let r = v.inView
            guard "\(Int(r.midX / v.pageSize.width * 3)),\(Int(r.midY / v.pageSize.height * 3))" == value else {
                throw Problem("the reader shows \(r)")
            }
            return
        }
        if what == "asked" {
            let words = try alert().words
            guard words.contains(value) else { throw Problem("it asks: \(words)") }
            return
        }
        if what == "request" {
            // What an agent was sent, by a link or to be pasted.
            let sent = NSPasteboard.app.string(forType: .string) ?? ""
            let link = Browser.visited.last?.absoluteString.removingPercentEncoding ?? ""
            guard sent.contains(value) || link.contains(value) else { throw Problem("it was asked: \(sent.isEmpty ? link : sent)") }
            return
        }
        let e = now()
        let page = e.page
        let book = e.plan?.book
        let found: String =
            switch what {
            case "step": "\(Guide.shared.step)"
            case "book": book?.file.lastPathComponent ?? "none"
            case "scenes": "\(book?.ideas.scenes.count ?? 0)"
            // By their numbers, as they are listed.
            case "chosen":
                book.map { b in
                    b.ideas.scenes.indices.filter { b.chosen.contains(b.ideas.scenes[$0].id) }.map { "\($0 + 1)" }.joined(separator: " ")
                }
                    ?? "nothing"
            case "doubts": "\(book?.ideas.scenes.filter { !$0.doubts.isEmpty }.count ?? 0)"
            case "covers": "\(book?.ideas.covers.count ?? 0)"
            case "cover": book?.ideas.covers.firstIndex { $0.id == book?.cover }.map { "\($0 + 1)" } ?? "none"
            case "style": "\(e.plan?.style ?? e.comic.drawnIn ?? .clear)"
            case "sheets": Guide.shared.sheets.joined(separator: ", ")
            case "note": page.root.panels.first?.note ?? ""
            case "size": e.comic.size.inches
            case "story": Guide.shared.plan.isChosen ? Guide.shared.plan.template.id : "none"
            case "cast": e.comic.cast.isEmpty ? "nobody" : e.comic.cast.map(\.name).joined(separator: " ")
            case "faces": "\(e.comic.cast.filter { !$0.photos.isEmpty }.count)"
            case "figures": "\(page.root.panels.reduce(0) { $0 + page.figures(in: $1.id).count })"
            case "pages": "\(e.comic.pages.count)"
            case "page": "\(e.pageIndex + 1)"
            // The way people count: “Page 1 of 4”, “Cover”.
            case "place": e.pageLabel
            // What stands under the pictures of a storybook.
            case "told": e.comic.told(on: page)?.text ?? "nothing"
            case "storybook": e.comic.style.storybook == nil ? "no" : "yes"
            case "author": e.comic.author ?? "nobody"
            case "titles": (e.comic.style.titles ?? .comic).rawValue
            // The fonts on this page, from the first element to the last.
            case "fonts":
                page.elements.compactMap { x -> String? in
                    switch x {
                    case .effect(let s): s.font
                    case .balloon(let b): b.font ?? e.comic.style.letteringFont
                    case .sticker: nil
                    }
                }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.joined(separator: ", ")
            // Whether the big letters on this page are light or dark, from the first to the last.
            case "ink":
                page.elements.compactMap { if case .effect(let x) = $0 { x.top.luminance > 0.5 ? "light" : "dark" } else { nil } }
                    .reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.joined(separator: ", ")
            case "volume": e.comic.volume.map { "\($0.pages) \($0.paper.rawValue)" } ?? "none"
            case "panels": "\(page.root.panels.count)"
            case "pictures": "\(page.root.panels.filter { $0.picture != nil }.count)"
            case "elements": "\(page.elements.count)"
            case "who": e.selectedSticker?.who ?? "nobody"
            // From left to right.
            case "standing":
                page.root.panels.map { p in
                    page.figures(in: p.id).sorted { $0.center.x < $1.center.x }.compactMap(\.who).joined(separator: "+")
                }.map { $0.isEmpty ? "-" : $0 }.joined(separator: " ")
            case "selection":
                switch e.selection {
                case .none: "none"
                case .panels(let i): "panels \(i.count)"
                case .elements(let i): "elements \(i.count)"
                }
            case "words": e.selectedBalloon?.text ?? e.selectedEffect?.text ?? "nothing selected"
            case "typing": e.typing == nil ? "no" : "yes"
            case "tails": "\(e.selectedBalloon?.tails.count ?? -1)"
            case "notice": e.notice ?? "none"
            case "title": e.comic.title
            case "work": e.work?.title ?? "none"
            case "window": try front().window?.title ?? ""
            case "look": e.comic.style.look.rawValue
            case "script": e.comic.script.components(separatedBy: "\n").first ?? ""
            case "sidebar": "\(e.sidebar)"
            case "asset": e.selectedPanels.first?.picture == nil ? "no" : "yes"
            default: "?"
            }
        guard found == value else { throw Problem("\(what) is \(found), not \(value)") }
    }
}
#endif
