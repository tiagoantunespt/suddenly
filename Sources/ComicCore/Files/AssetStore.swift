import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures in a comic: the original files, plus what has been worked out about them.
public final class AssetStore: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var files: [String: Data] = [:]
    private var images: [String: CGImage] = [:]
    private var scenes: [String: SceneInfo] = [:]
    private var named: [String: [SceneInfo.Face]] = [:]
    private var masks: [String: CGImage?] = [:]
    private var bare: [String: Bool] = [:]
    private var extents: [String: Extent] = [:]
    private var shapes: [String: [Bool]] = [:]
    private var tones: [String: Levels] = [:]
    private var drawings: [String: String] = [:]

    /// Pictures are worked on at up to this many pixels on the long side; the originals are kept untouched.
    public static let workingSize = 3200

    public init() {}

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// Adds a picture and returns its name, or nil if the data is not a picture. The same file is only ever stored once.
    @discardableResult
    public func add(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
            let type = CGImageSourceGetType(source) as String?, CGImageSourceCopyPropertiesAtIndex(source, 0, nil) != nil
        else { return nil }
        let hash = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
        let id = hash + "." + (UTType(type)?.preferredFilenameExtension ?? "img")
        locked { files[id] = data }
        return id
    }

    public func add(contentsOf url: URL) -> String? { (try? Data(contentsOf: url)).flatMap(add) }

    public func add(_ image: CGImage) -> String? {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, nil)
        return CGImageDestinationFinalize(d) ? add(out as Data) : nil
    }

    /// Something the app draws itself, added once however often it is asked for.
    func drawing(_ key: String, _ draw: () -> CGImage) -> String? {
        if let hit = locked({ drawings[key] }) { return hit }
        guard let id = add(draw()) else { return nil }
        locked { drawings[key] = id }
        return id
    }

    /// Takes over a picture from another comic, with what is known about it.
    public func adopt(_ id: String, from other: AssetStore) {
        if let d = other.data(id) { restore(id, d) }
        if let s = other.knownScene(id) { setScene(s, for: id) }
    }

    /// Whether somebody said who is who in this picture.
    public func knownFaces(_ id: String) -> Bool { namedFaces[id] != nil }

    func restore(_ id: String, _ data: Data) { locked { files[id] = data } }

    public func data(_ id: String) -> Data? { locked { files[id] } }
    public var ids: [String] { locked { Array(files.keys) } }

    /// The picture, turned the right way up.
    public func image(_ id: String) -> CGImage? {
        if let hit = locked({ images[id] }) { return hit }
        guard let data = data(id), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.workingSize, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        locked { images[id] = image }
        return image
    }

    /// The picture if it has already been opened. For drawing that must not wait.
    public func openedImage(_ id: String) -> CGImage? { locked { images[id] } }

    public func size(_ id: String) -> CGSize {
        if let i = locked({ images[id] }) { return CGSize(width: i.width, height: i.height) }
        guard let data = data(id), let s = CGImageSourceCreateWithData(data as CFData, nil),
            let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
            let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0
        else { return CGSize(width: 1, height: 1) }
        let turned = ((p[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    public func scene(_ id: String) -> SceneInfo {
        if let hit = locked({ scenes[id] }) { return hit }
        guard let image = image(id) else { return SceneInfo() }
        return SceneReader.looking { [self] in
            // Many may ask about the same picture at once, such as a preview of every look. The first one reads it for all.
            if let hit = locked({ scenes[id] }) { return hit }
            var found = SceneReader.read(image)
            found.addSubject(mask(id))
            locked {
                if let known = named[id] { found.faces = known }
                scenes[id] = found
            }
            return found
        }
    }

    /// Replaces what was read from a picture, for example with faces an AI found in a drawing.
    public func setScene(_ scene: SceneInfo, for id: String) {
        locked {
            scenes[id] = scene
            if scene.faces.contains(where: { $0.name != nil }) { named[id] = scene.faces }
        }
    }
    /// Faces somebody has put a name to. The rest can always be read from the picture again; these are saved with the comic.
    public var namedFaces: [String: [SceneInfo.Face]] { locked { named } }
    func restore(_ faces: [String: [SceneInfo.Face]]) { locked { named = faces } }
    public func knownScene(_ id: String) -> SceneInfo? { locked { scenes[id] } }

    public func mask(_ id: String) -> CGImage? {
        if let hit = locked({ masks[id] }) { return hit }
        guard let image = image(id) else { return nil }
        return SceneReader.looking { [self] in
            if let hit = locked({ masks[id] }) { return hit }
            let found = comesCutOut(id) ? image.transparency : SceneReader.subjectMask(image)
            locked { masks[id] = .some(found) }
            return found
        }
    }

    /// Whether a picture has no background to begin with.
    public func comesCutOut(_ id: String) -> Bool {
        if let hit = locked({ bare[id] }) { return hit }
        let found = image(id)?.isSeeThrough ?? false
        locked { bare[id] = found }
        return found
    }

    /// How far the subject of a picture reaches, and where the picture's own edge cuts it off. The whole picture when there is no subject.
    public struct Extent: Equatable, Sendable {
        public var box = CGRect(x: 0, y: 0, width: 1, height: 1)
        public var cutLeft = false, cutRight = false, cutBelow = false
        public init() {}
    }
    public func extent(_ id: String) -> Extent {
        if let hit = locked({ extents[id] }) { return hit }
        let found = mask(id).map(Extent.init) ?? Extent()
        locked { extents[id] = found }
        return found
    }

    /// Whether there is anything of a cut-out at a point of the page.
    public func covers(_ s: Sticker, _ p: CGPoint) -> Bool {
        let u = s.picturePoint(p, of: size(s.asset))
        let n = Self.shapeGrid
        guard u.x >= 0, u.y >= 0, u.x < 1, u.y < 1 else { return false }
        guard s.cutout else { return true }
        return shape(s.asset)[Int(u.y * CGFloat(n)) * n + Int(u.x * CGFloat(n))]
    }
    private static let shapeGrid = 64
    private func shape(_ id: String) -> [Bool] {
        if let hit = locked({ shapes[id] }) { return hit }
        let n = Self.shapeGrid
        var px = [UInt8](repeating: 255, count: n * n)
        if let mask = mask(id),
            let c = CGContext(
                data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        {
            c.interpolationQuality = .medium
            c.draw(mask, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        let found = px.map { $0 > 100 }
        locked { shapes[id] = found }
        return found
    }

    func levels(_ id: String) -> Levels {
        if let hit = locked({ tones[id] }) { return hit }
        guard let image = image(id) else { return Levels() }
        let found = Levels(image)
        locked { tones[id] = found }
        return found
    }
}

extension AssetStore.Extent {
    init(_ mask: CGImage) {
        self.init()
        let n = 96
        var px = [UInt8](repeating: 0, count: n * n)
        guard
            let c = CGContext(
                data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return }
        c.interpolationQuality = .medium
        c.draw(mask, in: CGRect(x: 0, y: 0, width: n, height: n))
        func on(_ x: Int, _ y: Int) -> Bool { px[y * n + x] > 110 }
        let xs = (0..<n).filter { x in (0..<n).contains { on(x, $0) } }
        let ys = (0..<n).filter { y in (0..<n).contains { on($0, y) } }
        guard let left = xs.first, let right = xs.last, let top = ys.first, let bottom = ys.last else { return }
        box = CGRect(
            x: CGFloat(left) / CGFloat(n), y: CGFloat(top) / CGFloat(n), width: CGFloat(right - left + 1) / CGFloat(n),
            height: CGFloat(bottom - top + 1) / CGFloat(n))
        // A few pixels at the edge are a sleeve or a tail. More than that, and the photo ends before they do.
        // So it does where they end in a straight line: nobody is that flat.
        func straight(_ along: ClosedRange<Int>, _ edge: (Int) -> Bool) -> Bool {
            var run = 0
            var best = 0
            for i in along {
                run = edge(i) ? run + 1 : 0
                best = max(best, run)
            }
            return Double(best) > Double(along.count) * 0.45
        }
        cutLeft = (0..<n).filter { on(0, $0) }.count > n / 16 || straight(top...bottom) { on(left, $0) || on(min(left + 1, n - 1), $0) }
        cutRight = (0..<n).filter { on(n - 1, $0) }.count > n / 16 || straight(top...bottom) { on(right, $0) || on(max(right - 1, 0), $0) }
        cutBelow =
            (0..<n).filter { on($0, n - 1) }.count > n / 16 || straight(left...right) { on($0, bottom) || on($0, max(bottom - 1, 0)) }
    }
}

extension CGImage {
    /// How solid each part of the picture is: white where there is something, black where there is nothing.
    var transparency: CGImage? {
        guard hasAlpha else { return nil }
        var px = [UInt8](repeating: 0, count: width * height)
        let drawn = px.withUnsafeMutableBytes { raw -> Bool in
            guard
                let c = CGContext(
                    data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            else { return false }
            c.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, let data = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data, decode: nil, shouldInterpolate: true,
            intent: .defaultIntent)
    }
    private var hasAlpha: Bool { [.first, .last, .premultipliedFirst, .premultipliedLast].contains(alphaInfo) }

    /// Many pictures could have holes in them. This says whether there are any worth speaking of.
    var isSeeThrough: Bool {
        guard hasAlpha else { return false }
        let n = 48
        var px = [UInt8](repeating: 0, count: n * n)
        guard
            let c = CGContext(
                data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        else { return false }
        c.draw(self, in: CGRect(x: 0, y: 0, width: n, height: n))
        return px.filter { $0 < 40 }.count > n * n / 25
    }
}
