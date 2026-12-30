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
    private var tones: [String: Levels] = [:]

    /// Pictures are worked on at up to this many pixels on the long side; the originals are kept untouched.
    public static let workingSize = 3200

    public init() {}

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    /// Adds a picture and returns its name, or nil if the data is not a picture. The same file is only ever stored once.
    @discardableResult
    public func add(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source) as String?, CGImageSourceCopyPropertiesAtIndex(source, 0, nil) != nil else { return nil }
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
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Self.workingSize, kCGImageSourceShouldCacheImmediately: true]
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
              let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else { return CGSize(width: 1, height: 1) }
        let turned = ((p[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    public func scene(_ id: String) -> SceneInfo {
        if let hit = locked({ scenes[id] }) { return hit }
        guard let image = image(id) else { return SceneInfo() }
        var found = SceneReader.read(image)
        found.addSubject(mask(id))
        locked { if let known = named[id] { found.faces = known }; scenes[id] = found }
        return found
    }

    /// Replaces what was read from a picture, for example with faces an AI found in a drawing.
    public func setScene(_ scene: SceneInfo, for id: String) { locked { scenes[id] = scene; if scene.faces.contains(where: { $0.name != nil }) { named[id] = scene.faces } } }
    /// Faces somebody has put a name to. The rest can always be read from the picture again; these are saved with the comic.
    public var namedFaces: [String: [SceneInfo.Face]] { locked { named } }
    func restore(_ faces: [String: [SceneInfo.Face]]) { locked { named = faces } }
    public func knownScene(_ id: String) -> SceneInfo? { locked { scenes[id] } }

    public func mask(_ id: String) -> CGImage? {
        if let hit = locked({ masks[id] }) { return hit }
        guard let image = image(id) else { return nil }
        let found = SceneReader.subjectMask(image)
        locked { masks[id] = .some(found) }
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
