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
    /// Pen line around a cut-out, in points.
    public var line: Double = 0
    /// The panel or cut-out it is for. The same photo can be in many places at once.
    public var owner: UUID?

    public init(
        asset: String, placed: CGRect, region: CGRect, flipped: Bool = false, look: Look, strength: Double = 1, scale: CGFloat,
        cutout: Bool = false, edge: Double = 0, line: Double = 0, owner: UUID? = nil
    ) {
        self.asset = asset
        self.placed = placed
        self.region = region
        self.flipped = flipped
        self.look = look
        self.strength = strength
        self.scale = scale
        self.cutout = cutout
        self.edge = edge
        self.line = line
        self.owner = owner
    }

    public var key: String {
        func n(_ v: CGFloat) -> String { String(Int((v * 20).rounded())) }
        return [
            asset, n(placed.minX), n(placed.minY), n(placed.width), n(placed.height), n(region.minX), n(region.minY), n(region.width),
            n(region.height),
            flipped ? "f" : "", look.rawValue, n(strength), n(scale), cutout ? "c" : "", n(edge), n(line),
        ].joined(separator: "|")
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
        let options: [CIContextOption: Any] = [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, .cacheIntermediates: false, .name: "Suddenly inks",
        ]
        context = MTLCreateSystemDefaultDevice().map { CIContext(mtlDevice: $0, options: options) } ?? CIContext(options: options)
        let compiled = (try? CIKernel.kernels(withMetalString: Self.source)) ?? []
        kernels = Dictionary(compiled.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// False if this Mac could not compile the inks; pictures are then drawn untouched.
    public var isReady: Bool { kernels.count == 2 }

    /// `levels` are those of the picture itself, unless it has to match another one.
    public func render(_ job: PictureJob, from store: AssetStore, levels: Levels? = nil) -> CGImage? {
        guard let image = store.image(job.asset), job.region.width > 0.5, job.region.height > 0.5 else { return nil }
        let s = job.scale
        let out = CGRect(x: 0, y: 0, width: (job.region.width * s).rounded(.up), height: (job.region.height * s).rounded(.up))
        guard out.width * out.height < 120_000_000 else { return nil }
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let sx = job.placed.width / w * s
        let sy = job.placed.height / h * s
        let x = (job.placed.minX - job.region.minX) * s
        let y = (job.region.maxY - job.placed.maxY) * s
        let place =
            job.flipped
            ? CGAffineTransform(a: -sx, b: 0, c: 0, d: sy, tx: x + job.placed.width * s, ty: y)
            : CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: x, ty: y)
        func seat(_ i: CGImage) -> CIImage {
            var c = CIImage(cgImage: i)
            if i.width != image.width || i.height != image.height {
                c = c.transformed(by: CGAffineTransform(scaleX: w / CGFloat(i.width), y: h / CGFloat(i.height)))
            }
            return c.transformed(by: place, highQualityDownsample: true)
        }
        var base = seat(image)
        // What comes without a background is drawn on white paper, which gives it an outline of its own.
        if store.comesCutOut(job.asset), job.look != .original {
            base = base.composited(over: CIImage(color: .white)).cropped(to: base.extent)
        }
        var picture = ink(base.clampedToExtent(), job, levels: levels ?? store.levels(job.asset), size: out)
        if job.cutout {
            guard let mask = store.mask(job.asset) else { return nil }
            let shape = seat(mask).cropped(to: out)
            let clear = CIImage(color: .clear).cropped(to: out)
            picture = picture.applyingFilter(
                "CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: shape])
            if job.edge > 0 {
                let rim = shape.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: job.edge * s])
                    .applyingGaussianBlur(sigma: 0.8 * s).applyingFilter(
                        "CIColorControls", parameters: [kCIInputContrastKey: 6, kCIInputBrightnessKey: 0.1]
                    ).cropped(to: out)
                let white = CIImage(color: .white).cropped(to: out)
                let backing = white.applyingFilter(
                    "CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: rim])
                picture = picture.composited(over: backing)
            }
            if job.line > 0 {
                let rim = shape.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: job.line * s])
                    .applyingGaussianBlur(sigma: 0.3 * s).applyingFilter(
                        "CIColorControls", parameters: [kCIInputContrastKey: 3, kCIInputBrightnessKey: 0.05]
                    ).cropped(to: out)
                let ink = CIImage(color: CIColor(cgColor: Ink.black.cgColor)).cropped(to: out)
                picture = picture.composited(
                    over: ink.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: rim]))
            }
        }
        return context.createCGImage(picture, from: out, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    private func ink(_ image: CIImage, _ job: PictureJob, levels: Levels, size: CGRect) -> CIImage {
        guard job.look != .original, let flatten = kernels["flatten"], let press = kernels["press"] as? CIColorKernel else {
            return image.cropped(to: size)
        }
        let s = job.scale
        let strength = max(0, job.strength)
        // Dots and grain are locked to the page, not to the picture, so they never crawl.
        let phase = CIVector(x: job.region.minX * s, y: -job.region.maxY * s)
        func flattened(_ image: CIImage, _ detail: CGFloat, wobble: CGFloat = 0) -> CIImage? {
            let radius = max(1.5, detail * s * (0.45 + 0.55 * strength))
            let sway = wobble * s
            let reach = radius + sway + 2
            return flatten.apply(
                extent: size.insetBy(dx: -radius * 2 - 8, dy: -radius * 2 - 8), roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) },
                arguments: [image, radius, CIVector(x: sway, y: 9 * s, z: phase.x, w: phase.y)])
        }
        let detail: CGFloat =
            switch job.look {
            case .pop: 3.4
            case .bold: 3.2
            case .noir: 2.2
            case .manga: 2.0
            case .storybook: 2.0
            case .cartoon: 3.0
            default: 2.5
            }
        guard let drawn = flattened(image, detail) else { return image.cropped(to: size) }
        // Paint goes on with a bigger brush than the lines are drawn with, and not quite inside them.
        let flat =
            switch job.look {
            case .storybook: flattened(image, 4.2, wobble: 1.1 * min(strength, 1.2)) ?? drawn
            case .cartoon: flattened(drawn, 4.4) ?? drawn
            default: drawn
            }
        let sigma = max(0.55, (job.look == .cartoon ? 0.8 : job.look == .storybook ? 0.5 : 0.62) * s)
        let soft = drawn.clampedToExtent()
        let fine = soft.applyingGaussianBlur(sigma: sigma * 0.8)
        let wide = soft.applyingGaussianBlur(sigma: sigma * 1.9)
        let code: Float =
            switch job.look {
            case .original: 0
            case .ink: 1
            case .newsprint: 2
            case .pop: 3
            case .noir: 4
            case .manga: 5
            case .storybook: 6
            case .cartoon: 7
            case .bold: 8
            }
        let pitch: CGFloat =
            switch job.look {
            case .pop: 5.2
            case .newsprint: 2.9
            case .manga: 2.5
            case .noir: 2.8
            default: 3.1
            }
        return press.apply(
            extent: size,
            arguments: [
                flat, fine, wide, CIVector(x: CGFloat(code), y: strength, z: max(2.2, pitch * s), w: s), phase,
                CIVector(x: levels.low, y: levels.high, z: levels.gamma),
            ]) ?? image.cropped(to: size)
    }

    private static let source = """
        #include <metal_stdlib>
        #include <CoreImage/CoreImage.h>
        using namespace metal;

        // Chance that stays put: a spot on the page always gets the same number.
        static float chance(float2 cell) {
            uint2 q = uint2(int2(cell)) * uint2(1597334673u, 3812015801u);
            uint n = (q.x ^ q.y) * 1597334673u; n ^= n >> 15; n *= 2246822519u; n ^= n >> 13;
            return float(n) / 4294967296.0;
        }
        static float cloud(float2 p) {
            float2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f);
            return mix(mix(chance(i), chance(i + float2(1.0, 0.0)), f.x), mix(chance(i + float2(0.0, 1.0)), chance(i + float2(1.0, 1.0)), f.x), f.y);
        }
        static float2 turn(float2 p, float a) { return float2(cos(a) * p.x - sin(a) * p.y, sin(a) * p.x + cos(a) * p.y); }

        // Smooths areas while keeping edges: each pixel takes the mean of its calmest neighbourhood.
        // An unsteady hand sways by hand.x, about once every hand.y.
        [[stitchable]] float4 flatten(coreimage::sampler src, float radius, float4 hand, coreimage::destination dest) {
            float2 at = dest.coord();
            if (hand.x > 0.0) { float2 q = (at + hand.zw) / hand.y; at += hand.x * (float2(cloud(q), cloud(q + 41.0)) * 2.0 - 1.0); }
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

        // A color of this lightness. Where ink can't be both that light and that strong, `keep` says how much of its strength it keeps.
        static float3 printed(float tone, float3 hue, float keep) {
            float low = min(hue.r, min(hue.g, hue.b)), high = max(hue.r, max(hue.g, hue.b));
            hue *= min(1.0, tone / max(-low, 1e-4));
            float3 pale = tone + hue * min(1.0, (1.0 - tone) / max(high, 1e-4)), strong = tone + hue;
            strong /= max(1.0, max(strong.r, max(strong.g, strong.b)));
            return clamp(mix(pale, strong, keep), 0.0, 1.0);
        }

        static float3 leveled(float3 c, float3 levels) {
            return pow(clamp((c - levels.x) / max(levels.y - levels.x, 0.05), 0.0, 1.0), float3(levels.z));
        }

        [[stitchable]] float4 press(coreimage::sample_t flat, coreimage::sample_t fine, coreimage::sample_t wide,
                                    float4 set, float2 phase, float3 levels, coreimage::destination dest) {
            int look = int(set.x + 0.5); float strength = set.y, pitch = set.z;
            bool bold = look == 8; if (bold) { look = 1; }
            float2 p = dest.coord() + phase;
            float3 c = leveled(flat.rgb, levels);
            float l = gray(c);
            float f = gray(leveled(fine.rgb, levels)), w = gray(leveled(wide.rgb, levels));

            // Ink lines: where the fine picture is darker than its surroundings. Deep shadow fills in solid.
            float gain = look == 5 ? 15.0 : look == 4 || bold ? 20.0 : 17.0;
            float edge = f * (1.0 + gain) - w * gain;
            float level = look == 4 ? 0.36 : look == 5 ? 0.24 : look == 3 ? 0.13 : bold ? 0.25 : 0.17;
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
                if (bold) {
                    // Hard shadows, laid on with a brush: in color, and where it is dark enough, in solid black.
                    float k = clamp(strength, 0.0, 1.3), g = gray(hue);
                    float3 lit = clamp(mix(float3(g), hue, 1.0 + 0.30 * k), 0.0, 1.0);
                    float dark = (1.0 - smoothstep(0.37, 0.41, l)) * min(k, 1.0), night = (1.0 - smoothstep(0.14, 0.18, l)) * min(k, 1.0);
                    float3 art = lit * mix(float3(1.0), float3(0.60, 0.50, 0.78), dark);
                    return float4(mix(black, mix(art, black, night), line), 1.0);
                }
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
            if (look >= 6) {
                // Both start from the picture's own color. Bright pictures stay bright, so nobody's skin turns to ink.
                float k = clamp(strength, 0.0, 1.6), own = gray(flat.rgb);
                float3 calm = float3(levels.xy, min(levels.z, 1.0));
                float light = gray(leveled(float3(own), calm)), tone; float3 hue = (flat.rgb - own) / max(own, 0.06);
                // Lines go where it is darker than around it, in any color.
                float3 dip = wide.rgb - fine.rgb; float drop = gray(dip);
                drop = max(drop, 0.55 * max(dip.r, max(dip.g, dip.b)) * smoothstep(-0.012, 0.0, drop));
                if (look == 7) {
                    // A few flat tones of clean color, and an outline of one width.
                    float skin = smoothstep(0.05, 0.25, hue.r) * smoothstep(0.0, 0.2, hue.g - hue.b) * (1.0 - smoothstep(0.55, 1.1, hue.r));
                    float x = pow(light, 0.8) * 3.0, stepped = floor(x) + smoothstep(0.49, 0.51, fract(x));
                    // Skin is shaded more gently than things are.
                    tone = 0.19 + 0.245 * mix(x, stepped, min(k, 1.0) * mix(0.94, 0.55, skin));
                    tone = mix(tone, 0.985, smoothstep(0.90, 0.97, light) * (1.0 - smoothstep(0.05, 0.16, length(hue))));
                    // Pale colors gain the most; strong ones are strong enough.
                    float top = max(flat.r, max(flat.g, flat.b)), full = (top - min(flat.r, min(flat.g, flat.b))) / max(top, 0.06);
                    hue = hue * tone * (1.0 + k * mix(0.50 - 0.38 * full, 0.10, skin)) + skin * k * float3(0.022, 0.0, -0.024);
                    float3 art = printed(tone, hue, 0.75);
                    // What is nearly black turns black, but deep blue and deep red keep their color.
                    float outline = smoothstep(0.016, 0.040, drop) + smoothstep(0.10, 0.06, gray(leveled((fine.rgb + wide.rgb) * 0.5, calm))) * (1.0 - smoothstep(0.45, 0.85, full));
                    return float4(mix(art, black, clamp(outline, 0.0, 1.0) * min(k, 1.0)), 1.0);
                }
                // Watercolor over pencil, on rough paper. q is in points, so it looks the same at any size.
                float2 q = p / set.w;
                float tooth = 0.5 + (cloud(turn(q, 0.6) / 1.7) - 0.5) * 0.6 + (cloud(turn(q, 1.9) / 0.7) - 0.5) * 0.7 * smoothstep(0.5, 1.6, 0.7 * set.w);
                float even = cloud(turn(q, 0.3) / 26.0) * 0.6 + cloud(turn(q, 1.1) / 9.0) * 0.4;
                // Thin layers, one over the other, each a little darker where it stops.
                float deep = 1.0 - pow(light, 0.74), x = deep * 4.0 + (even - 0.5) * 0.3 * k, over = fract(x);
                float layers = (floor(x) + smoothstep(0.0, 0.25, over)) / 4.0 + 0.035 * exp(-over * 6.0);
                deep = mix(deep, clamp(layers, 0.0, 1.0), 0.45 * min(k, 1.0) * smoothstep(0.15, 0.35, deep));
                float pool = smoothstep(0.015, 0.14, gray(wide.rgb) - own) * 0.16, gap = smoothstep(0.03, 0.14, own - gray(wide.rgb)) * smoothstep(0.40, 0.62, cloud(q / 7.0)) * 0.45;
                float load = 1.0 + k * ((even - 0.5) * 0.28 + (0.5 - tooth) * mix(0.32, 0.16, deep));
                tone = 1.0 - clamp(deep * 0.78 * load + pool * k - gap * k * deep, 0.0, 0.86);
                float3 art = printed(tone, hue * tone * 0.80 / (1.0 + 0.24 * max(0.0, max(hue.r, max(hue.g, hue.b)) - 0.6)) + float3(0.02, 0.0, -0.03) * (1.0 - tone), 0.4);
                art *= float3(0.993, 0.976, 0.940) * (1.0 - (0.5 - tooth) * 0.035 * k);
                // Pencil catches on the high spots of the paper.
                float mark = smoothstep(0.008, 0.045, drop);
                float2 h = turn(q, 0.95);
                float hatch = smoothstep(0.50, 0.78, cloud(float2(h.x / 0.95, h.y / 17.0))) * clamp((0.34 - light) * 2.2, 0.0, 1.0) * 0.5;
                float lead = max(mark * smoothstep(0.05, 0.70, tooth + mark * 0.30), hatch * smoothstep(0.0, 0.45, tooth));
                return float4(mix(art, float3(0.32, 0.25, 0.24), lead * 0.78 * min(k, 1.0)), 1.0);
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
        guard
            let ctx = CGContext(
                data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        else { return }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let solid = image.isSeeThrough ? Self.solid(image) : px
        let sorted = (solid.count > 40 ? solid : px).sorted().map { Double($0) / 255 }
        low = min(sorted[Int(Double(sorted.count) * 0.02)], 0.25)
        high = max(sorted[Int(Double(sorted.count) * 0.98)], 0.55)
        let middle = max(0.03, min(0.97, (sorted[sorted.count / 2] - low) / (high - low)))
        gamma = max(0.55, min(1.5, log(0.54) / log(middle)))
    }

    /// How light somebody who is cut out is. The nothing around them doesn't count.
    private static func solid(_ image: CGImage) -> [UInt8] {
        let n = 72
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard
            let ctx = CGContext(
                data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var out: [UInt8] = []
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] >= 230 {
            let r = Double(px[i])
            let g = Double(px[i + 1])
            let b = Double(px[i + 2])
            out.append(UInt8(min(255, 0.299 * r + 0.587 * g + 0.114 * b)))
        }
        return out
    }
}
