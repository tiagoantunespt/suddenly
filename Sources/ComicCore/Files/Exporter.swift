import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes finished comics.
public struct Exporter {
    public enum Format: String, CaseIterable, Sendable {
        case pdf, png, cbz
        /// Two PDFs in a folder.
        case paperback
        /// The cover alone, for a book that was written somewhere else.
        case cover
        public var name: String {
            switch self {
            case .pdf: "PDF"
            case .png: "PNG images"
            case .cbz: "Comic archive (CBZ)"
            case .paperback: "Paperback, for Amazon"
            case .cover: "Book cover, for Amazon"
            }
        }
    }

    public enum Failure: LocalizedError {
        case couldNotDraw
        case couldNotWrite(String)
        public var errorDescription: String? {
            switch self {
            case .couldNotDraw: "A page was too large to draw. Try a lower resolution."
            case .couldNotWrite(let name): "\(name) couldn't be written. Check that the disk has space and that you can save there."
            }
        }
    }

    public var comic: Comic
    public var store: AssetStore

    public init(_ comic: Comic, store: AssetStore) {
        self.comic = comic
        self.store = store
    }

    /// `bleed` is how much more there is around the page than will be left of it, for a picture that runs off the edge of the paper.
    public func bitmap(_ page: Page, scale: CGFloat, bleed: CGFloat = 0) -> CGImage? {
        let size = CGSize(width: comic.size.width + bleed * 2, height: comic.size.height + bleed * 2)
        let w = Int((size.width * scale).rounded())
        let h = Int((size.height * scale).rounded())
        guard w > 0, h > 0, w * h < 200_000_000,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: CGFloat(w) / size.width, y: -CGFloat(h) / size.height)
        ctx.translateBy(x: bleed, y: bleed)
        let renderer = PageRenderer(comic, store: store)
        renderer.bleed = bleed
        renderer.draw(page, in: ctx, scale: scale)
        return ctx.makeImage()
    }

    /// Lettering and line art stay sharp at any size; pictures are placed at `dpi`.
    ///
    /// `bleed` is how much more there is around every page than will be left of it, for whoever prints it and cuts it.
    public func pdf(dpi: CGFloat = 300, bleed: CGFloat = 0, progress: (Double) -> Void = { _ in }) throws -> Data {
        let renderer = PageRenderer(comic, store: store)
        renderer.bleed = bleed
        let sheets = comic.pages.map { page in
            Sheet(trim: comic.bounds.offsetBy(dx: bleed, dy: bleed)) { ctx in
                ctx.translateBy(x: bleed, y: bleed)
                renderer.draw(page, in: ctx, scale: dpi / 72)
            }
        }
        return try Self.document(
            comic, CGSize(width: comic.size.width + bleed * 2, height: comic.size.height + bleed * 2), sheets, progress: progress)
    }

    /// A sheet of paper in a PDF, drawn from its top left corner. `trim` is what is left of it once it is cut.
    struct Sheet {
        var trim: CGRect
        var draw: (CGContext) -> Void
    }

    /// `comic` is what it says it is. Printers want files that say nothing about themselves, so theirs have nil.
    static func document(_ comic: Comic?, _ size: CGSize, _ sheets: [Sheet], progress: (Double) -> Void = { _ in }) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        var info: [CFString: Any] = [:]
        if let comic { info = [kCGPDFContextTitle: comic.title, kCGPDFContextCreator: "Suddenly"] }
        if let author = comic?.author, !author.isEmpty { info[kCGPDFContextAuthor] = author }
        guard let consumer = CGDataConsumer(data: data), let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary)
        else {
            throw Failure.couldNotDraw
        }
        for (i, sheet) in sheets.enumerated() {
            // Boxes are measured from the bottom.
            var trim = sheet.trim
            trim.origin.y = size.height - trim.maxY
            let marks = trim == box ? nil : [kCGPDFContextTrimBox: Data(bytes: &trim, count: MemoryLayout<CGRect>.size)] as CFDictionary
            ctx.beginPDFPage(marks)
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            sheet.draw(ctx)
            ctx.endPDFPage()
            progress(Double(i + 1) / Double(sheets.count))
        }
        ctx.closePDF()
        return data as Data
    }

    /// The number a page gets in a pile of files, so that they are in order and page 1 is where the story starts.
    public func number(_ i: Int) -> String { String(format: "%03d", comic.front == nil ? i + 1 : i) }

    /// A zip of page images that every comic reader opens.
    public func cbz(scale: CGFloat = 3, progress: (Double) -> Void = { _ in }) throws -> Data {
        var zip = ZipWriter()
        for (i, page) in comic.pages.enumerated() {
            guard let image = bitmap(page, scale: scale), let jpeg = Self.jpeg(image) else { throw Failure.couldNotDraw }
            zip.add(number(i) + ".jpg", jpeg)
            progress(Double(i + 1) / Double(comic.pages.count))
        }
        func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        var info = "<Title>\(safe(comic.title))</Title>"
        if let author = comic.author, !author.isEmpty { info += "<Writer>\(safe(author))</Writer>" }
        info += "<PageCount>\(comic.pages.count)</PageCount>"
        if comic.style.rightToLeft { info += "<Manga>YesAndRightToLeft</Manga>" }
        let covers = [(comic.front, "FrontCover"), (comic.back, "BackCover")].compactMap { i, kind in
            i.map { "<Page Image=\"\($0)\" Type=\"\(kind)\"/>" }
        }
        if !covers.isEmpty { info += "<Pages>\(covers.joined())</Pages>" }
        zip.add("ComicInfo.xml", Data("<?xml version=\"1.0\"?>\n<ComicInfo>\(info)</ComicInfo>\n".utf8))
        return zip.finish()
    }

    public static func png(_ image: CGImage) -> Data? { encode(image, .png, [:]) }
    /// As large in a book that it is put into as it was on its page.
    public static func png(_ image: CGImage, dpi: CGFloat) -> Data? {
        encode(image, .png, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi])
    }
    public static func jpeg(_ image: CGImage) -> Data? { encode(image, .jpeg, [kCGImageDestinationLossyCompressionQuality: 0.92]) }

    private static func encode(_ image: CGImage, _ type: UTType, _ options: [CFString: Any]) -> Data? {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, options as CFDictionary)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
}

/// Just enough zip to make a comic archive: files stored as they are.
struct ZipWriter {
    private var body = Data(), directory = Data(), count: UInt16 = 0

    private static let table: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }

    mutating func add(_ name: String, _ data: Data) {
        let offset = UInt32(body.count)
        let n = Data(name.utf8)
        let size = UInt32(data.count)
        var common = Data()
        common.le16(20)
        common.le16(0x0800)
        common.le16(0)
        common.le16(0)
        common.le16(0x5C21)
        common.le32(Self.crc(data))
        common.le32(size)
        common.le32(size)
        common.le16(UInt16(n.count))
        common.le16(0)
        body.le32(0x0403_4B50)
        body.append(common)
        body.append(n)
        body.append(data)
        directory.le32(0x0201_4B50)
        directory.le16(20)
        directory.append(common)
        directory.le16(0)
        directory.le16(0)
        directory.le16(0)
        directory.le32(0)
        directory.le32(offset)
        directory.append(n)
        count += 1
    }

    mutating func finish() -> Data {
        var out = body
        out.append(directory)
        out.le32(0x0605_4B50)
        out.le16(0)
        out.le16(0)
        out.le16(count)
        out.le16(count)
        out.le32(UInt32(directory.count))
        out.le32(UInt32(body.count))
        out.le16(0)
        return out
    }
}

extension Data {
    fileprivate mutating func le16(_ v: UInt16) {
        append(UInt8(v & 255))
        append(UInt8(v >> 8))
    }
    fileprivate mutating func le32(_ v: UInt32) {
        le16(UInt16(v & 0xFFFF))
        le16(UInt16(v >> 16))
    }
}
