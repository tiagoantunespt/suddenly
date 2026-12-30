import CoreGraphics
import CoreImage
import Foundation
import Vision

/// What is in a picture, as far as laying out a comic is concerned. Positions run 0...1 from the top left.
public struct SceneInfo: Codable, Equatable, Sendable {
    public struct Face: Codable, Equatable, Sendable {
        public var box: CGRect
        public var mouth: CGPoint
        /// Who it is, when that is known.
        public var name: String?
        public init(box: CGRect, mouth: CGPoint, name: String? = nil) { self.box = box; self.mouth = mouth; self.name = name }
    }

    public var faces: [Face]
    /// The part people look at first.
    public var subject: CGRect?
    /// How much each part of the picture matters, 0...1, as a `grid` x `grid` map read left to right and down.
    public var attention: [Float]

    public static let grid = 24

    public init(faces: [Face] = [], subject: CGRect? = nil, attention: [Float] = []) { self.faces = faces; self.subject = subject; self.attention = attention }

    /// The average attention inside a rectangle.
    public func attention(in r: CGRect) -> CGFloat {
        let n = Self.grid
        guard attention.count == n * n else { return 0 }
        let x0 = max(0, Int(r.minX * CGFloat(n))), x1 = min(n - 1, Int(r.maxX * CGFloat(n))), y0 = max(0, Int(r.minY * CGFloat(n))), y1 = min(n - 1, Int(r.maxY * CGFloat(n)))
        guard x0 <= x1, y0 <= y1 else { return 0 }
        var sum: Float = 0
        for y in y0...y1 { for x in x0...x1 { sum += attention[y * n + x] } }
        return CGFloat(sum) / CGFloat((x1 - x0 + 1) * (y1 - y0 + 1))
    }

    /// Raises the attention wherever there is a subject, even its less interesting parts.
    mutating func addSubject(_ mask: CGImage?) {
        let n = Self.grid
        guard let mask else { return }
        var pixels = [UInt8](repeating: 0, count: n * n)
        guard let c = CGContext(data: &pixels, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        c.interpolationQuality = .medium
        c.draw(mask, in: CGRect(x: 0, y: 0, width: n, height: n))
        if attention.count != n * n { attention = [Float](repeating: 0, count: n * n) }
        for i in attention.indices { attention[i] = min(1, attention[i] * 0.6 + Float(pixels[i]) / 255 * 0.5) }
    }

    /// The point to keep in view when a picture is cropped.
    public var focus: CGPoint {
        if !faces.isEmpty { return faces.dropFirst().reduce(faces[0].box) { $0.union($1.box) }.center }
        return subject?.center ?? CGPoint(x: 0.5, y: 0.45)
    }
}

/// Reads pictures with the Mac's own vision models. Nothing leaves the computer.
public enum SceneReader {
    public static func read(_ image: CGImage) -> SceneInfo {
        let faces = VNDetectFaceLandmarksRequest(), attention = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try? handler.perform([faces])
        try? handler.perform([attention])
        var info = SceneInfo()
        for f in faces.results ?? [] where f.confidence > 0.35 {
            let b = f.boundingBox, box = CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
            var mouth = CGPoint(x: box.midX, y: box.minY + box.height * 0.76)
            if let lips = f.landmarks?.outerLips?.normalizedPoints, !lips.isEmpty {
                let x = lips.map(\.x).reduce(0, +) / CGFloat(lips.count), y = lips.map(\.y).reduce(0, +) / CGFloat(lips.count)
                mouth = CGPoint(x: b.minX + x * b.width, y: 1 - (b.minY + y * b.height))
            }
            info.faces.append(.init(box: box, mouth: mouth))
        }
        if info.faces.isEmpty { info.faces = pets(handler) }
        info.faces.sort { $0.box.midX < $1.box.midX }
        if let map = attention.results?.first?.pixelBuffer { info.attention = grid(map) }
        if let boxes = attention.results?.first?.salientObjects, let first = boxes.first {
            let b = boxes.dropFirst().reduce(first.boundingBox) { $0.union($1.boundingBox) }
            info.subject = CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
        }
        return info
    }

    /// Cats and dogs talk too.
    private static func pets(_ handler: VNImageRequestHandler) -> [SceneInfo.Face] {
        let request = VNDetectAnimalBodyPoseRequest()
        try? handler.perform([request])
        return (request.results ?? []).compactMap { pet in
            guard let joints = try? pet.recognizedPoints(.head) else { return nil }
            func at(_ name: VNAnimalBodyPoseObservation.JointName) -> CGPoint? { joints[name].flatMap { $0.confidence > 0.3 ? CGPoint(x: $0.location.x, y: 1 - $0.location.y) : nil } }
            guard let nose = at(.nose), let eye = at(.leftEye) ?? at(.rightEye) else { return nil }
            let ears = [at(.leftEarTop), at(.rightEarTop)].compactMap { $0 }
            let top = ears.map(\.y).min() ?? (eye.y - abs(nose.y - eye.y) * 1.6), reach = max(abs(nose.y - top), 0.04)
            let xs = [nose.x, eye.x, at(.rightEye)?.x ?? eye.x] + ears.map(\.x), mid = (xs.min()! + xs.max()!) / 2, half = max((xs.max()! - xs.min()!) / 2, reach * 0.45) * 1.15
            return SceneInfo.Face(box: CGRect(x: mid - half, y: top, width: half * 2, height: reach * 1.4), mouth: CGPoint(x: nose.x, y: nose.y + reach * 0.16))
        }
    }

    private static func grid(_ map: CVPixelBuffer) -> [Float] {
        CVPixelBufferLockBaseAddress(map, .readOnly); defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map), CVPixelBufferGetPixelFormatType(map) == kCVPixelFormatType_OneComponent32Float else { return [] }
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map), row = CVPixelBufferGetBytesPerRow(map), n = SceneInfo.grid
        var out = (0..<n * n).map { i in
            base.advanced(by: ((i / n) * h / n + h / n / 2) * row).assumingMemoryBound(to: Float.self)[(i % n) * w / n + w / n / 2]
        }
        if let top = out.max(), top > 0 { out = out.map { max(0, $0 / top) } }
        return out
    }

    /// A white-on-black mask of the subject, or nil when nothing stands out from the background.
    public static func subjectMask(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty,
              let buffer = try? found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler) else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(ci, from: ci.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
    }
}
