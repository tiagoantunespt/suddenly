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
        public init(box: CGRect, mouth: CGPoint, name: String? = nil) {
            self.box = box
            self.mouth = mouth
            self.name = name
        }
    }

    public var faces: [Face]
    /// The part people look at first.
    public var subject: CGRect?
    /// How much each part of the picture matters, 0...1, as a `grid` x `grid` map read left to right and down.
    public var attention: [Float]

    public static let grid = 24

    public init(faces: [Face] = [], subject: CGRect? = nil, attention: [Float] = []) {
        self.faces = faces
        self.subject = subject
        self.attention = attention
    }

    /// The average attention inside a rectangle.
    public func attention(in r: CGRect) -> CGFloat {
        let n = Self.grid
        guard attention.count == n * n else { return 0 }
        let x0 = max(0, Int(r.minX * CGFloat(n)))
        let x1 = min(n - 1, Int(r.maxX * CGFloat(n)))
        let y0 = max(0, Int(r.minY * CGFloat(n)))
        let y1 = min(n - 1, Int(r.maxY * CGFloat(n)))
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
        guard
            let c = CGContext(
                data: &pixels, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return }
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
    private static let onIt = DispatchSpecificKey<Bool>()
    private static let eyes = {
        let q = DispatchQueue(label: "SceneReader", qos: .userInteractive, autoreleaseFrequency: .workItem)
        q.setSpecific(key: onIt, value: true)
        return q
    }()

    /// Vision does part of its work on the threads that Swift's tasks run on, one for every core. When all of them are waiting for Vision, it waits forever.
    /// So it is only ever asked from a thread of its own, about one picture at a time. That one is more urgent than any task, or it would have to wait for them too.
    static func looking<T>(_ look: @escaping () -> T) -> T {
        if DispatchQueue.getSpecific(key: onIt) != nil { return look() }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) let look = look
        nonisolated(unsafe) var seen: T?
        eyes.async {
            seen = look()
            done.signal()
        }
        done.wait()
        return seen!
    }

    public static func read(_ image: CGImage) -> SceneInfo { looking { info(image) } }
    /// A white-on-black mask of the subject, or nil when nothing stands out from the background.
    public static func subjectMask(_ image: CGImage) -> CGImage? { looking { mask(image) } }
    /// Everybody in a picture, each cut out on their own, from left to right: people, cats and dogs, or whatever stands out when there are none.
    /// Empty when nothing does.
    public static func figures(in image: CGImage) -> [Figure] { looking { everybody(image) } }

    private static func info(_ image: CGImage) -> SceneInfo {
        let faces = VNDetectFaceLandmarksRequest()
        let attention = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try? handler.perform([faces])
        try? handler.perform([attention])
        var info = SceneInfo()
        for f in faces.results ?? [] where f.confidence > 0.35 {
            let b = f.boundingBox
            let box = CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
            var mouth = CGPoint(x: box.midX, y: box.minY + box.height * 0.76)
            if let lips = f.landmarks?.outerLips?.normalizedPoints, !lips.isEmpty {
                let x = lips.map(\.x).reduce(0, +) / CGFloat(lips.count)
                let y = lips.map(\.y).reduce(0, +) / CGFloat(lips.count)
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
            func at(_ name: VNAnimalBodyPoseObservation.JointName) -> CGPoint? {
                joints[name].flatMap { $0.confidence > 0.3 ? CGPoint(x: $0.location.x, y: 1 - $0.location.y) : nil }
            }
            guard let nose = at(.nose), let eye = at(.leftEye) ?? at(.rightEye) else { return nil }
            let ears = [at(.leftEarTop), at(.rightEarTop)].compactMap { $0 }
            let top = ears.map(\.y).min() ?? (eye.y - abs(nose.y - eye.y) * 1.6)
            let reach = max(abs(nose.y - top), 0.04)
            let xs = [nose.x, eye.x, at(.rightEye)?.x ?? eye.x] + ears.map(\.x)
            let mid = (xs.min()! + xs.max()!) / 2
            let half = max((xs.max()! - xs.min()!) / 2, reach * 0.45) * 1.15
            return SceneInfo.Face(
                box: CGRect(x: mid - half, y: top, width: half * 2, height: reach * 1.4),
                mouth: CGPoint(x: nose.x, y: nose.y + reach * 0.16))
        }
    }

    private static func grid(_ map: CVPixelBuffer) -> [Float] {
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map), CVPixelBufferGetPixelFormatType(map) == kCVPixelFormatType_OneComponent32Float
        else { return [] }
        let w = CVPixelBufferGetWidth(map)
        let h = CVPixelBufferGetHeight(map)
        let row = CVPixelBufferGetBytesPerRow(map)
        let n = SceneInfo.grid
        var out = (0..<n * n).map { i in
            base.advanced(by: ((i / n) * h / n + h / n / 2) * row).assumingMemoryBound(to: Float.self)[(i % n) * w / n + w / n / 2]
        }
        if let top = out.max(), top > 0 { out = out.map { max(0, $0 / top) } }
        return out
    }

    private static func mask(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty,
            let buffer = try? found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler)
        else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(ci, from: ci.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
    }

    /// Somebody cut out of a picture.
    public struct Figure: @unchecked Sendable {
        public var image: CGImage
        public var isPet: Bool
        /// How much of the picture's height they take up.
        public var height: CGFloat
    }

    private static func everybody(_ image: CGImage) -> [Figure] {
        let handler = VNImageRequestHandler(cgImage: image)
        let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let things = VNGenerateForegroundInstanceMaskRequest()
        let people = VNGeneratePersonInstanceMaskRequest()
        for r in [things, people] as [VNRequest] { try? handler.perform([r]) }
        guard let all = things.results?.first, !all.allInstances.isEmpty else { return [] }
        func mask(_ o: VNInstanceMaskObservation, _ i: IndexSet) -> CIImage? {
            (try? o.generateScaledMaskForImage(forInstances: i, from: handler)).map { CIImage(cvPixelBuffer: $0) }
        }
        let context = CIContext()
        let parts = all.allInstances.compactMap { mask(all, [$0]) }.map { Shape($0, context) }.filter { $0.share > 0.004 }
        guard !parts.isEmpty else { return [] }
        let persons =
            (people.results?.first).map { o in
                o.allInstances.compactMap { mask(o, [$0]) }.map { Shape($0, context) }.filter { $0.share > 0.006 }
            } ?? []
        let pets = pets(handler, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        var out: [(shape: Shape, pet: Bool)] = []
        for part in parts {
            // One part can be several of them with their arms around each other.
            let inside = persons.filter { $0.overlap(part) > 0.5 }
            var near = pets.filter { part.overlap($0) > 0.5 }
            if near.isEmpty, !inside.isEmpty {
                // Something in somebody's arms is worth a closer look.
                let held = inside.reduce(part) { $0.minus($1, context) }.tidy(context)
                let b = held.box.insetBy(dx: -0.04, dy: -0.04).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                if held.share > part.share * 0.1,
                    let crop = image.cropping(
                        to: CGRect(
                            x: b.minX * size.width, y: b.minY * size.height, width: b.width * size.width, height: b.height * size.height
                        ).integral)
                {
                    near = Self.pets(VNImageRequestHandler(cgImage: crop), in: b).filter { held.overlap($0) > 0.4 }
                }
            }
            guard inside.count + near.count > 1 else {
                if inside.count + near.count == 1 || persons.isEmpty && pets.isEmpty { out.append((part, inside.isEmpty && !near.isEmpty)) }
                continue
            }
            var crowd = inside.map { (shape: $0.times(part, context), pet: false) }
            for box in near {
                let pet = part.within(box.insetBy(dx: -box.width * 0.04, dy: -box.height * 0.04), size, context)
                crowd.append((inside.reduce(pet) { $0.minus($1, context) }, true))
            }
            out += crowd.map { ($0.shape.tidy(context), $0.pet) }.filter { $0.0.share > 0.004 }
        }
        // Somebody far behind the others wasn't meant to be in it.
        let biggest = out.map(\.shape.share).max() ?? 0
        return out.filter { $0.shape.share > biggest * 0.06 }.sorted { $0.shape.box.midX < $1.shape.box.midX }.compactMap { f in
            f.shape.cut(from: image, context).map { Figure(image: $0, isPet: f.pet, height: f.shape.box.height) }
        }
    }

    /// Where the cats and dogs are, given that what the handler looks at is the part `at` of the picture.
    private static func pets(_ handler: VNImageRequestHandler, in at: CGRect) -> [CGRect] {
        let request = VNRecognizeAnimalsRequest()
        try? handler.perform([request])
        return (request.results ?? []).filter { $0.confidence > 0.5 }.map { o in
            let b = o.boundingBox
            return CGRect(
                x: at.minX + b.minX * at.width, y: at.minY + (1 - b.maxY) * at.height, width: b.width * at.width,
                height: b.height * at.height)
        }
    }

    /// The outline of somebody, and a small map of it to measure with.
    private struct Shape {
        static let grid = 96
        let mask: CIImage, map: [Float]

        init(_ mask: CIImage, _ context: CIContext) {
            self.mask = mask
            let n = Self.grid
            let e = mask.extent
            var px = [Float](repeating: 0, count: n * n)
            let small = mask.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY)).transformed(
                by: CGAffineTransform(scaleX: CGFloat(n) / e.width, y: CGFloat(n) / e.height))
            context.render(
                small, toBitmap: &px, rowBytes: n * 4, bounds: CGRect(x: 0, y: 0, width: n, height: n), format: .Rf, colorSpace: nil)
            map = px
        }

        var share: Float { map.reduce(0) { $0 + ($1 > 0.5 ? 1 : 0) } / Float(map.count) }
        /// Fractions of the picture, from the top left.
        var box: CGRect {
            let n = Self.grid
            let on = map.indices.filter { map[$0] > 0.5 }
            guard let top = on.first, let bottom = on.last, let left = on.map({ $0 % n }).min(), let right = on.map({ $0 % n }).max() else {
                return .zero
            }
            return CGRect(
                x: CGFloat(left) / CGFloat(n), y: CGFloat(top / n) / CGFloat(n), width: CGFloat(right - left + 1) / CGFloat(n),
                height: CGFloat(bottom / n - top / n + 1) / CGFloat(n))
        }

        /// How much of this lies inside the other.
        func overlap(_ o: Shape) -> Float {
            var mine: Float = 0
            var both: Float = 0
            for i in map.indices where map[i] > 0.5 {
                mine += 1
                if o.map[i] > 0.5 { both += 1 }
            }
            return mine > 0 ? both / mine : 0
        }
        /// How much of a box this covers, next to how much of anything it could.
        func overlap(_ b: CGRect) -> Float {
            let n = Self.grid
            var all: Float = 0
            var both: Float = 0
            for i in map.indices where b.contains(CGPoint(x: (CGFloat(i % n) + 0.5) / CGFloat(n), y: (CGFloat(i / n) + 0.5) / CGFloat(n))) {
                all += 1
                if map[i] > 0.5 { both += 1 }
            }
            return all > 0 ? both / all / 0.7 : 0
        }

        /// Without the scraps that lie about: a hand on somebody else's shoulder, a bit of the background.
        func tidy(_ c: CIContext) -> Shape {
            let n = Self.grid
            var piece = [Int](repeating: 0, count: n * n)
            var sizes = [0]
            for start in map.indices where map[start] > 0.4 && piece[start] == 0 {
                var stack = [start]
                var count = 0
                piece[start] = sizes.count
                while let i = stack.popLast() {
                    count += 1
                    let x = i % n
                    let y = i / n
                    for (u, v) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where u >= 0 && v >= 0 && u < n && v < n {
                        let k = v * n + u
                        if map[k] > 0.4, piece[k] == 0 {
                            piece[k] = sizes.count
                            stack.append(k)
                        }
                    }
                }
                sizes.append(count)
            }
            guard let most = sizes.max(), sizes.dropFirst().contains(where: { $0 * 5 < most }) else { return self }
            var keep = [UInt8](repeating: 0, count: n * n)
            for i in map.indices where piece[i] > 0 && sizes[piece[i]] * 5 >= most {
                for v in max(0, i / n - 2)...min(n - 1, i / n + 2) {
                    for u in max(0, i % n - 2)...min(n - 1, i % n + 2) { keep[v * n + u] = 255 }
                }
            }
            guard let data = CGDataProvider(data: Data(keep) as CFData),
                let small = CGImage(
                    width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n,
                    space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                    provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { return self }
            let e = mask.extent
            let big = CIImage(cgImage: small).clampedToExtent().transformed(
                by: CGAffineTransform(translationX: e.minX, y: e.minY).scaledBy(x: e.width / CGFloat(n), y: e.height / CGFloat(n))
            ).cropped(to: e)
            return Shape(mask.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: big]), c)
        }

        func times(_ o: Shape, _ c: CIContext) -> Shape {
            Shape(mask.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: o.mask]), c)
        }
        func minus(_ o: Shape, _ c: CIContext) -> Shape {
            let hole = o.mask.applyingFilter("CIColorInvert").cropped(to: mask.extent)
            return Shape(mask.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: hole]), c)
        }
        func within(_ b: CGRect, _ size: CGRect, _ c: CIContext) -> Shape {
            let e = mask.extent
            let r = CGRect(
                x: e.minX + b.minX * e.width, y: e.minY + (1 - b.maxY) * e.height, width: b.width * e.width, height: b.height * e.height)
            return Shape(mask.cropped(to: r).composited(over: CIImage(color: .black).cropped(to: e)), c)
        }

        /// Where the top of the photo cuts through somebody's hair, a head would end in a straight line. This rounds it off.
        private var rounded: CIImage? {
            let n = Self.grid
            let side = 768
            let k = CGFloat(side) / CGFloat(n)
            func runs(_ y: Int) -> [Range<Int>] {
                var out: [Range<Int>] = []
                var from: Int?
                for x in 0...n {
                    let on = x < n && map[y * n + x] > 0.5
                    if on, from == nil {
                        from = x
                    } else if !on, let start = from {
                        out.append(start..<x)
                        from = nil
                    }
                }
                return out
            }
            let top = Int((box.minY * CGFloat(n)).rounded())
            // A head gets wider fast from its top down. One that was cut through hardly does.
            let flat = runs(top).filter { r in
                let deep = min(n - 1, top + max(2, r.count / 6))
                return r.count >= n / 20 && (runs(deep).first { $0.overlaps(r) }).map { Double(r.count) > Double($0.count) * 0.78 } ?? true
            }
            guard !flat.isEmpty,
                let c = CGContext(
                    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                    space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return nil }
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            c.setFillColor(gray: 0, alpha: 1)
            for r in flat {
                // A corner of the photo is no edge of a head.
                let left = r.lowerBound > 0
                let right = r.upperBound < n
                let w = CGFloat(r.count) * k * (left && right ? 1 : 2)
                let h = min(w * 0.2, CGFloat(side) * 0.2)
                let dome = CGRect(
                    x: CGFloat(left ? r.lowerBound : r.lowerBound - r.count) * k, y: CGFloat(side) - (CGFloat(top) + 0.7) * k - h * 2,
                    width: w, height: h * 2
                ).insetBy(dx: -w * 0.03, dy: 0)
                c.saveGState()
                c.addRect(CGRect(x: dome.minX - k * 2, y: dome.midY, width: dome.width + k * 4, height: h + k * 2))
                c.clip()
                c.addRect(dome.insetBy(dx: -k * 2, dy: -k * 2))
                c.addEllipse(in: dome)
                c.fillPath(using: .evenOdd)
                c.restoreGState()
            }
            return c.makeImage().map { CIImage(cgImage: $0) }
        }

        /// Just them, on nothing, no bigger than a page could ever show.
        func cut(from image: CGImage, _ context: CIContext) -> CGImage? {
            let photo = CIImage(cgImage: image)
            let e = photo.extent
            let b = box
            let fit = mask.transformed(by: CGAffineTransform(translationX: -mask.extent.minX, y: -mask.extent.minY)).transformed(
                by: CGAffineTransform(scaleX: e.width / mask.extent.width, y: e.height / mask.extent.height))
            let whole =
                rounded.map {
                    fit.applyingFilter(
                        "CIMultiplyCompositing",
                        parameters: [
                            kCIInputBackgroundImageKey: $0.transformed(
                                by: CGAffineTransform(scaleX: e.width / $0.extent.width, y: e.height / $0.extent.height))
                        ])
                } ?? fit
            let pad = 1.5 / CGFloat(Self.grid)
            let r = CGRect(
                x: (b.minX - pad) * e.width, y: (1 - b.maxY - pad) * e.height, width: (b.width + pad * 2) * e.width,
                height: (b.height + pad * 2) * e.height
            ).intersection(e).integral
            guard r.width > 8, r.height > 8 else { return nil }
            let alone = photo.applyingFilter(
                "CIBlendWithMask",
                parameters: [kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: e), kCIInputMaskImageKey: whole]
            ).cropped(to: r)
            let k = min(1, 1800 / max(r.width, r.height))
            let out = k < 1 ? alone.transformed(by: CGAffineTransform(scaleX: k, y: k)) : alone
            return context.createCGImage(out, from: out.extent.integral, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
    }
}
