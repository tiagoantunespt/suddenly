import CoreGraphics
import Foundation

/// The document format: a folder with readable JSON and the original pictures.
///
///     My comic.suddenly/
///       comic.json
///       faces.json          who is who in the pictures, when that is known
///       published.json      which book on the web it is, once it has been published
///       images/3fa9….jpg
///       QuickLook/Thumbnail.png
public enum ComicPackage {
    public static let fileExtension = "suddenly"
    public static let typeIdentifier = "app.suddenly.comic"

    public enum Failure: LocalizedError {
        case notAComic
        case tooNew(Int)
        public var errorDescription: String? {
            switch self {
            case .notAComic: "This isn't a Suddenly comic, or its contents are damaged."
            case .tooNew: "This comic was made with a newer version of Suddenly."
            }
        }
        public var recoverySuggestion: String? {
            switch self {
            case .notAComic: "If it was copied from another disk, try copying it again."
            case .tooNew: "Update Suddenly, then open it again."
            }
        }
    }

    public static func encode(_ comic: Comic) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // A number gone wrong somewhere must never keep someone from saving their comic.
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        var comic = comic
        comic.formatVersion = comic.neededFormat
        return try e.encode(comic)
    }

    static func encode(_ p: Publication) throws -> Data { try tidy.encode(p) }
    static func faces(of comic: Comic, _ store: AssetStore) throws -> Data? {
        let used = comic.assetIDs
        let faces = store.namedFaces.filter { used.contains($0.key) }
        return faces.isEmpty ? nil : try tidy.encode(faces)
    }
    static func thumbnail(_ comic: Comic, _ store: AssetStore) -> Data? {
        comic.pages.first.flatMap { Exporter(comic, store: store).bitmap($0, scale: 1) }.flatMap(Exporter.png)
    }
    private static var tidy: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    public static func decode(_ data: Data) throws -> Comic {
        struct Version: Decodable { var formatVersion: Int }
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        if let v = try? d.decode(Version.self, from: data), v.formatVersion > Comic.newestFormat { throw Failure.tooNew(v.formatVersion) }
        do {
            var comic = try d.decode(Comic.self, from: data)
            comic.formatVersion = 1
            return comic
        } catch { throw Failure.notAComic }
    }

    /// The comic as a package. Given the package it was last read from or written to, only what has changed is replaced,
    /// so saving a comic full of photographs doesn't write them all again.
    public static func wrapper(
        _ comic: Comic, store: AssetStore, thumbnail: Data? = nil, publication: Publication? = nil, updating last: FileWrapper? = nil
    ) throws -> FileWrapper {
        let package = last?.isDirectory == true ? last! : FileWrapper(directoryWithFileWrappers: [:])
        func put(_ name: String, _ data: Data?, in folder: FileWrapper) {
            let old = folder.fileWrappers?[name]
            if let old, old.isRegularFile, let data, old.regularFileContents == data { return }
            if let old { folder.removeFileWrapper(old) }
            if let data { folder.addRegularFile(withContents: data, preferredFilename: name) }
        }
        func folder(_ name: String) -> FileWrapper {
            if let old = package.fileWrappers?[name] {
                if old.isDirectory { return old }
                package.removeFileWrapper(old)
            }
            let new = FileWrapper(directoryWithFileWrappers: [:])
            new.preferredFilename = name
            package.addFileWrapper(new)
            return new
        }
        put("comic.json", try encode(comic), in: package)

        let used = comic.assetIDs
        let images = folder("images")
        for (name, file) in images.fileWrappers ?? [:] where !used.contains(name) { images.removeFileWrapper(file) }
        // A picture is named after its contents, so one that is already there is the right one.
        for id in used where images.fileWrappers?[id] == nil { put(id, store.data(id), in: images) }

        put("faces.json", try faces(of: comic, store), in: package)
        if let publication { put("published.json", try encode(publication), in: package) }
        if let thumbnail { put("Thumbnail.png", thumbnail, in: folder("QuickLook")) }
        return package
    }

    public static func read(_ wrapper: FileWrapper) throws -> (Comic, AssetStore) {
        guard let items = wrapper.fileWrappers, let json = items["comic.json"]?.regularFileContents else { throw Failure.notAComic }
        let store = AssetStore()
        for (name, file) in items["images"]?.fileWrappers ?? [:] { if let data = file.regularFileContents { store.restore(name, data) } }
        if let data = items["faces.json"]?.regularFileContents,
            let faces = try? JSONDecoder().decode([String: [SceneInfo.Face]].self, from: data)
        {
            store.restore(faces)
        }
        return (try decode(json), store)
    }

    public static func publication(in wrapper: FileWrapper) -> Publication? {
        wrapper.fileWrappers?["published.json"]?.regularFileContents.flatMap { try? JSONDecoder().decode(Publication.self, from: $0) }
    }

    public static func read(_ url: URL) throws -> (Comic, AssetStore) { try read(FileWrapper(url: url)) }

    public static func write(_ comic: Comic, store: AssetStore, to url: URL) throws {
        try wrapper(comic, store: store, thumbnail: thumbnail(comic, store)).write(to: url, options: .atomic, originalContentsURL: nil)
    }
}
