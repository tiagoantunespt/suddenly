import CoreImage
import Foundation
import Metal

/// One picture to draw: which part of the page it covers and how it is inked.
public struct PictureJob: Equatable, Sendable {
    public var asset: String
    /// Where the whole picture lies on the page.
    public var placed: CGRect
    /// The part of the page to render.
    public var region: CGRect
    public var flipped = false
    public var look: Look
    public var strength: Double = 1
    /// Pixels per point.
    public var scale: CGFloat
    /// Only the subject, with everything else transparent.
    public var cutout = false
    /// White edge around a cut-out, in points.
    public var edge: Double = 0

    public init(asset: String, placed: CGRect, region: CGRect, flipped: Bool = false, look: Look, strength: Double = 1, scale: CGFloat, cutout: Bool = false, edge: Double = 0) {
        self.asset = asset; self.placed = placed; self.region = region; self.flipped = flipped
        self.look = look; self.strength = strength; self.scale = scale; self.cutout = cutout; self.edge = edge
    }

    public var key: String {
        func n(_ v: CGFloat) -> String { String(Int((v * 20).rounded())) }
        return [asset, n(placed.minX), n(placed.minY), n(placed.width), n(placed.height), n(region.minX), n(region.minY), n(region.width), n(region.height),
                flipped ? "f" : "", look.rawValue, n(strength), n(scale), cutout ? "c" : "", n(edge)].joined(separator: "|")
    }
}

/// Turns photographs into comic art on the GPU.
///
/// Inking happens after the picture has been cropped and sized for the page, so line weight and
/// dot size are the same in every panel however large the original photos were.
public final class Inker: @unchecked Sendable {
    public static let shared = Inker()

    private let context: CIContext
    private let kernels: [String: CIKernel]

    private init() {
        let options: [CIContextOption: Any] = [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false, .name: "Suddenly inks"]
        context = MTLCreateSystemDefaultDevice().map { CIContext(mtlDevice: $0, options: options) } ?? CIContext(options: options)
        let compiled = (try? CIKernel.kernels(withMetalString: Self.source)) ?? []
        kernels = Dictionary(compiled.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// False if this Mac could not compile the inks; pictures are then drawn untouched.
    public var isReady: Bool { kernels.count == 2 }

    /// `levels` are those of the picture itself, unless it has to match another one.
    public func render(_ job: PictureJob, from store: AssetStore, levels: Levels? = nil) -> CGImage? {
        guard let image = store.image(job.asset), job.region.width > 0.5, job.region.height > 0.5 else { return nil }
        let s = job.scale, out = CGRect(x: 0, y: 0, width: (job.region.width * s).rounded(.up), height: (job.region.height * s).rounded(.up))
        guard out.width * out.height < 120_000_000 else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let sx = job.placed.width / w * s, sy = job.placed.height / h * s
        let x = (job.placed.minX - job.region.minX) * s, y = (job.region.maxY - job.placed.maxY) * s
        let place = job.flipped ? CGAffineTransform(a: -sx, b: 0, c: 0, d: sy, tx: x + job.placed.width * s, ty: y)
                                : CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: x, ty: y)
        func seat(_ i: CGImage) -> CIImage {
            var c = CIImage(cgImage: i)
            if i.width != image.width || i.height != image.height { c = c.transformed(by: CGAffineTransform(scaleX: w / CGFloat(i.width), y: h / CGFloat(i.height))) }
            return c.transformed(by: place, highQualityDownsample: true)
        }
        var picture = ink(seat(image).clampedToExtent(), job, levels: levels ?? store.levels(job.asset), size: out)
        if job.cutout {
            guard let mask = store.mask(job.asset) else { return nil }
            let shape = seat(mask).cropped(to: out)
            let clear = CIImage(color: .clear).cropped(to: out)
            picture = picture.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: shape])
            if job.edge > 0 {
                let rim = shape.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: job.edge * s])
                    .applyingGaussianBlur(sigma: 0.8 * s).applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 6, kCIInputBrightnessKey: 0.1]).cropped(to: out)
                let white = CIImage(color: .white).cropped(to: out)
                let backing = white.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: rim])
                picture = picture.composited(over: backing)
            }
        }
        return context.createCGImage(picture, from: out, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    private func ink(_ image: CIImage, _ job: PictureJob, levels: Levels, size: CGRect) -> CIImage {
        guard job.look != .original, let flatten = kernels["flatten"], let press = kernels["press"] as? CIColorKernel else { return image.cropped(to: size) }
        let s = job.scale, strength = max(0, job.strength)
        let detail: CGFloat = switch job.look { case .pop: 3.4; case .noir: 2.2; case .manga: 2.0; default: 2.5 }
        let radius = max(1.5, detail * s * (0.45 + 0.55 * strength))
        let area = size.insetBy(dx: -radius * 2 - 8, dy: -radius * 2 - 8)
        guard let flat = flatten.apply(extent: area, roiCallback: { _, r in r.insetBy(dx: -radius - 2, dy: -radius - 2) }, arguments: [image, radius]) else { return image.cropped(to: size) }
        let sigma = max(0.55, 0.62 * s)
        let soft = flat.clampedToExtent()
        let fine = soft.applyingGaussianBlur(sigma: sigma * 0.8), wide = soft.applyingGaussianBlur(sigma: sigma * 1.9)
        let code: Float = switch job.look { case .original: 0; case .ink: 1; case .newsprint: 2; case .pop: 3; case .noir: 4; case .manga: 5 }
        let pitch: CGFloat = switch job.look { case .pop: 5.2; case .newsprint: 2.9; case .manga: 2.5; case .noir: 2.8; default: 3.1 }
        // Dots are locked to the page, not to the picture, so they never crawl.
        let phase = CIVector(x: job.region.minX * s, y: -job.region.maxY * s)
        return press.apply(extent: size, arguments: [flat, fine, wide, CIVector(x: CGFloat(code), y: strength, z: max(2.2, pitch * s), w: s), phase,
                                                     CIVector(x: levels.low, y: levels.high, z: levels.gamma)]) ?? image.cropped(to: size)
    }

    private static let source = """
    #include <metal_stdlib>
    #include <CoreImage/CoreImage.h>
    using namespace metal;

    // Smooths areas while keeping edges: each pixel takes the mean of its calmest neighbourhood.
    [[stitchable]] float4 flatten(coreimage::sampler src, float radius, coreimage::destination dest) {
        float2 at = dest.coord();
        float stride = max(radius / 6.0, 0.75);
        float3 sum = float3(0.0); float total = 0.0;
        for (int q = 0; q < 8; q++) {
            float a = float(q) * 0.7853981634;
            float2 ax = float2(cos(a), sin(a)), ay = float2(-ax.y, ax.x);
            float3 m = float3(0.0), v = float3(0.0); float n = 0.0;
            for (int i = 0; i <= 6; i++) {
                for (int j = -2; j <= 2; j++) {
                    float2 o = ax * float(i) * stride + ay * float(j) * stride * (0.22 + 0.16 * float(i));
                    float3 c = src.sample(src.transform(at + o)).rgb;
                    float w = exp(-float(i * i) / 26.0);
                    m += c * w; v += c * c * w; n += w;
                }
            }
            m /= n; v = abs(v / n - m * m);
            float k = 1.0 / (1.0 + pow(420.0 * (v.r + v.g + v.b), 3.0));
            sum += m * k; total += k;
        }
        return float4(sum / max(total, 1e-6), 1.0);
    }

    static float screen(float2 p, float pitch, float angle, float cover) {
        float c = cos(angle), s = sin(angle);
        float2 cell = fract(float2(c * p.x - s * p.y, s * p.x + c * p.y) / pitch) - 0.5;
        float r = sqrt(clamp(cover, 0.0, 1.0)) * 0.72, soft = 0.75 / pitch;
        return cover <= 0.01 ? 0.0 : 1.0 - smoothstep(r - soft, r + soft, length(cell));
    }

    static float gray(float3 c) { return dot(c, float3(0.299, 0.587, 0.114)); }

    static float3 leveled(float3 c, float3 levels) {
        return pow(clamp((c - levels.x) / max(levels.y - levels.x, 0.05), 0.0, 1.0), float3(levels.z));
    }

    [[stitchable]] float4 press(coreimage::sample_t flat, coreimage::sample_t fine, coreimage::sample_t wide,
                                float4 set, float2 phase, float3 levels, coreimage::destination dest) {
        int look = int(set.x + 0.5); float strength = set.y, pitch = set.z;
        float2 p = dest.coord() + phase;
        float3 c = leveled(flat.rgb, levels);
        float l = gray(c);
        float f = gray(leveled(fine.rgb, levels)), w = gray(leveled(wide.rgb, levels));

        // Ink lines: where the fine picture is darker than its surroundings. Deep shadow fills in solid.
        float gain = look == 5 ? 15.0 : look == 4 ? 20.0 : 17.0;
        float edge = f * (1.0 + gain) - w * gain;
        float level = look == 4 ? 0.36 : look == 5 ? 0.24 : look == 3 ? 0.13 : 0.17;
        float line = edge >= level ? 1.0 : clamp(1.0 + tanh(5.5 * (edge - level)), 0.0, 1.0);
        line = smoothstep(0.18, 0.62, line);
        line = mix(1.0, line, clamp(strength, 0.0, 1.0));
        float3 black = float3(0.075, 0.065, 0.10);

        if (look == 1 || look == 2) {
            // Stepped tones in stronger color.
            float steps = 5.0, x = l * steps, stepped = (floor(x) + smoothstep(0.32, 0.68, fract(x))) / steps;
            float toned = mix(l, max(stepped, 0.06), clamp(strength, 0.0, 1.0) * 0.85);
            float3 hue = c * (toned / max(l, 0.04));
            float g = gray(hue);
            hue = clamp(mix(float3(g), hue, 1.0 + 0.42 * strength), 0.0, 1.0);
            hue = clamp(hue * 1.06 + 0.02, 0.0, 1.0);
            if (look == 1) {
                float shade = clamp((0.56 - l) * 1.25, 0.0, 0.5) * clamp(strength, 0.0, 1.4);
                float3 art = mix(hue, hue * float3(0.56, 0.54, 0.70), screen(p, pitch, 0.7853982, shade));
                return float4(mix(black, art, line), 1.0);
            }
            float3 paper = float3(0.957, 0.922, 0.855), ink = float3(1.0) - hue;
            float k = min(ink.r, min(ink.g, ink.b)) * 0.55; ink = clamp((ink - k) / max(1.0 - k, 0.1), 0.0, 1.0);
            float3 art = paper;
            art *= mix(float3(1.0), float3(1.0, 0.90, 0.16), screen(p, pitch, 0.0, ink.b * 0.92));
            art *= mix(float3(1.0), float3(0.93, 0.24, 0.50), screen(p + float2(pitch * 0.18, 0.0), pitch, 1.3089969, ink.g * 0.90));
            art *= mix(float3(1.0), float3(0.10, 0.62, 0.88), screen(p + float2(0.0, pitch * 0.15), pitch, 0.2617994, ink.r * 0.90));
            art *= mix(float3(1.0), float3(0.20, 0.18, 0.24), screen(p, pitch, 0.7853982, k));
            return float4(mix(black, art, line), 1.0);
        }
        if (look == 3) {
            float3 tones[4] = { float3(0.11, 0.11, 0.36), float3(0.92, 0.17, 0.36), float3(1.0, 0.80, 0.13), float3(1.0, 0.975, 0.93) };
            float x = clamp(l * 1.12 - 0.03, 0.0, 0.999) * 3.0; int i = int(x);
            float t = smoothstep(0.12, 0.88, x - float(i));
            float3 art = mix(tones[i + 1], tones[i], screen(p, pitch, 0.7853982, 1.0 - t));
            return float4(mix(tones[0] * 0.55, art, line), 1.0);
        }
        if (look == 4) {
            float lit = smoothstep(0.50, 0.54, l);
            float mid = screen(p, pitch, 0.7853982, clamp((0.60 - l) * 1.7, 0.0, 0.85));
            float3 art = mix(float3(0.985), float3(0.40, 0.41, 0.46), mid * (1.0 - lit * 0.7));
            return float4(mix(black * 0.8, art, line), 1.0);
        }
        float tone = l < 0.24 ? 0.72 : l < 0.42 ? 0.38 : l < 0.62 ? 0.14 : 0.0;
        float3 art = mix(float3(1.0), float3(0.16, 0.15, 0.19), screen(p, pitch, 0.7853982, tone * clamp(strength, 0.0, 1.3)));
        return float4(mix(black, art, line), 1.0);
    }
    """
}

/// How dark and light a picture is, so a dim snapshot and a bright one ink the same way.
public struct Levels: Codable, Equatable, Sendable {
    public var low = 0.0, high = 1.0, gamma = 1.0

    public init() {}

    public init(_ image: CGImage) {
        let n = 48
        var px = [UInt8](repeating: 0, count: n * n)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let sorted = px.sorted().map { Double($0) / 255 }
        low = min(sorted[Int(Double(sorted.count) * 0.02)], 0.25)
        high = max(sorted[Int(Double(sorted.count) * 0.98)], 0.55)
        let middle = max(0.03, min(0.97, (sorted[sorted.count / 2] - low) / (high - low)))
        gamma = max(0.55, min(1.5, log(0.54) / log(middle)))
    }
}
