import Foundation

/// A comic on disk that somebody else may have open: the app, an agent, the command line.
///
/// Everything goes through file coordination. Before a change, an open window saves what it has;
/// after it, the window hears about it and takes the change in as something that can be undone.
public enum ComicFile {
    /// Who changed a comic last and what they did, so the app can say so. It sits on the folder as an
    /// extended attribute, not in the comic, and goes away with the next save.
    public struct Mark: Codable, Equatable, Sendable {
        public var by: String, what: String
        public init(by: String, what: String) {
            self.by = by
            self.what = what
        }
    }

    public struct Contents {
        public var comic: Comic
        public let store: AssetStore
        public var publication: Publication?
    }

    public enum Failure: LocalizedError, Equatable {
        case missing(String)
        case busy(String)
        public var errorDescription: String? {
            switch self {
            case .missing(let name): "There is no comic at \(name)."
            case .busy(let name): "“\(name)” is busy in Suddenly. Try again in a moment."
            }
        }
    }

    /// Where comics go when nobody says where: Suddenly, in Pictures.
    public static var folder: URL {
        if let path = ProcessInfo.processInfo.environment["SUDDENLY_COMICS"], !path.isEmpty { return URL(fileURLWithPath: path) }
        return URL.picturesDirectory.appendingPathComponent("Suddenly")
    }

    /// A file for something of this name that isn't taken yet.
    public static func free(_ title: String, _ type: String = ComicPackage.fileExtension, in folder: URL = Self.folder) -> URL {
        var name = String(title.map { "/:\\\n\r\t".contains($0) ? "-" : $0 }.prefix(80)).trimmingCharacters(
            in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        if name.isEmpty { name = "Untitled" }
        for n in 1... {
            var url = folder.appendingPathComponent(n == 1 ? name : "\(name) \(n)")
            if !type.isEmpty { url.appendPathExtension(type) }
            if !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        fatalError()
    }

    public static func create(_ comic: Comic, store: AssetStore, at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ComicPackage.write(comic, store: store, to: url)
    }

    public static func read(_ url: URL) throws -> Contents { try coordinated(url, writing: false) { try open($0) } }

    private static func open(_ url: URL) throws -> Contents {
        guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.missing(url.path) }
        let package = try FileWrapper(url: url, options: .immediate)
        let (comic, store) = try ComicPackage.read(package)
        return Contents(comic: comic, store: store, publication: ComicPackage.publication(in: package))
    }

    /// Reads, changes and writes a comic in one go, with nobody able to get in between.
    public static func edit<T>(_ url: URL, by who: String, _ what: String, _ body: (inout Contents) throws -> T) throws -> T {
        try coordinated(url, writing: true) { url in
            var now = try open(url)
            let before = now
            let result = try body(&now)
            guard now.comic != before.comic || now.publication != before.publication || now.store.namedFaces != before.store.namedFaces
            else { return result }
            try write(now, over: before.comic, at: url, Mark(by: who, what: what))
            return result
        }
    }

    /// Changes the files that changed and leaves the rest alone. The comic itself goes last, so a crash halfway leaves the old one whole.
    private static func write(_ new: Contents, over old: Comic, at url: URL, _ mark: Mark) throws {
        let fm = FileManager.default
        let images = url.appendingPathComponent("images")
        let look = url.appendingPathComponent("QuickLook")
        try fm.createDirectory(at: images, withIntermediateDirectories: true)
        for id in new.comic.assetIDs {
            let file = images.appendingPathComponent(id)
            if !fm.fileExists(atPath: file.path), let data = new.store.data(id) { try data.write(to: file, options: .atomic) }
        }
        let faces = url.appendingPathComponent("faces.json")
        if let data = try ComicPackage.faces(of: new.comic, new.store) {
            try data.write(to: faces, options: .atomic)
        } else {
            try? fm.removeItem(at: faces)
        }
        if let p = new.publication { try ComicPackage.encode(p).write(to: url.appendingPathComponent("published.json"), options: .atomic) }
        if new.comic.pages.first != old.pages.first || new.comic.style != old.style, let png = ComicPackage.thumbnail(new.comic, new.store)
        {
            try fm.createDirectory(at: look, withIntermediateDirectories: true)
            try png.write(to: look.appendingPathComponent("Thumbnail.png"), options: .atomic)
        }
        if let data = try? JSONEncoder().encode(mark) {
            _ = data.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, 0) }
        }
        try ComicPackage.encode(new.comic).write(to: url.appendingPathComponent("comic.json"), options: .atomic)
    }

    private static let attribute = "app.suddenly.changed"

    public static func mark(on url: URL) -> Mark? {
        var data = Data(count: 1024)
        let n = data.withUnsafeMutableBytes { getxattr(url.path, attribute, $0.baseAddress, $0.count, 0, 0) }
        return n > 0 ? try? JSONDecoder().decode(Mark.self, from: data.prefix(n)) : nil
    }

    private static func coordinated<T>(_ url: URL, writing: Bool, _ body: (URL) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator()
        // A window with a dialog open can't save. Nobody should have to wait for that forever.
        let limit = DispatchWorkItem { coordinator.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: limit)
        defer { limit.cancel() }
        var problem: NSError?
        var result: Result<T, Error>?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &problem) { u in result = Result { try body(u) } }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &problem) { u in result = Result { try body(u) } }
        }
        if let result { return try result.get() }
        if problem?.code == NSUserCancelledError { throw Failure.busy(url.deletingPathExtension().lastPathComponent) }
        throw problem ?? Failure.missing(url.path)
    }
}

extension Comic {
    /// What both sides did since `base`. Pages the other side left alone keep what was done to them here.
    public func merging(_ theirs: Comic, since base: Comic) -> Comic {
        guard self != base else { return theirs }
        var out = theirs
        func keep<V: Equatable>(_ path: WritableKeyPath<Comic, V>) {
            if theirs[keyPath: path] == base[keyPath: path] { out[keyPath: path] = self[keyPath: path] }
        }
        keep(\.size)
        keep(\.style)
        keep(\.script)
        keep(\.cast)
        keep(\.drawn)
        keep(\.drawnIn)
        keep(\.sheet)
        keep(\.volume)
        func byID(_ p: [Page]) -> [UUID: Page] { Dictionary(p.map { ($0.id, $0) }) { a, _ in a } }
        let was = byID(base.pages)
        let mine = byID(pages)
        out.pages = theirs.pages.compactMap { p in p == was[p.id] ? mine[p.id] : p }
        for (i, p) in pages.enumerated() where was[p.id] == nil {
            // One cover is enough, if both of us thought of it.
            if p.role != nil, out.pages.contains(where: { $0.role == p.role }) { continue }
            out.pages.insert(p, at: min(i, out.pages.count))
        }
        guard !out.pages.isEmpty else { return theirs }
        out.bind()
        // Last, since they go on the cover, whoever's it is by now.
        keep(\.title)
        keep(\.author)
        return out
    }
}
