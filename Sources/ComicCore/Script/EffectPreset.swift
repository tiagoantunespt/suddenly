import CoreGraphics
import Foundation

/// Ready-made sound effects.
public struct EffectPreset: Identifiable, Sendable {
    public var id: String { sample }
    public var sample: String
    var words: [String]
    var make: @Sendable () -> SoundEffect

    public func effect(_ text: String? = nil, at p: CGPoint = .zero) -> SoundEffect {
        var e = make()
        e.id = UUID()
        e.text = text ?? sample
        e.center = p
        return e
    }

    public static let all: [EffectPreset] = [
        .init(sample: "KAPOW!", words: ["pow", "wham", "bam", "biff", "sock", "punch", "smack", "whack", "thwack", "slam"]) {
            SoundEffect(
                text: "", center: .zero, rotation: -0.10, shape: .bulge, amount: 0.45, top: .yellow, bottom: .orange, depth: 5, burst: .red)
        },
        .init(sample: "BOOM!", words: ["boom", "blam", "crash", "bang", "kablam", "blast", "explo", "kaboom", "rumble", "thud", "doom"]) {
            SoundEffect(
                text: "", center: .zero, rotation: -0.06, shape: .rattle, amount: 0.8, top: .orange, bottom: .red, halo: .yellow, depth: 7)
        },
        .init(sample: "WHOOSH", words: ["whoosh", "fwoosh", "swoosh", "zoom", "vroom", "swish", "fwip", "thwip", "zip", "whiz", "roar"]) {
            SoundEffect(
                text: "", center: .zero, rotation: -0.16, shape: .rise, amount: 0.8, top: .white, bottom: .cyan, halo: nil, depth: 4)
        },
        .init(sample: "SPLASH", words: ["splash", "splosh", "drip", "plop", "glug", "gurgle", "squelch", "slurp", "bloop"]) {
            SoundEffect(text: "", center: .zero, rotation: 0.05, shape: .wave, amount: 0.7, top: .cyan, bottom: .navy, depth: 3)
        },
        .init(sample: "ZZZAP", words: ["zap", "zzap", "bzz", "buzz", "crackle", "fzz", "spark", "tzz", "electr"]) {
            SoundEffect(
                text: "", center: .zero, rotation: -0.08, shape: .rattle, amount: 1, top: .white, bottom: .yellow, halo: .violet, depth: 0)
        },
        .init(sample: "RING", words: ["ring", "beep", "click", "ding", "ping", "tick", "knock", "tap", "buzzer", "honk", "clang"]) {
            SoundEffect(
                text: "", center: .zero, size: 44, rotation: 0.08, shape: .arch, amount: 0.5, top: .yellow, bottom: .yellow, halo: nil,
                depth: 2)
        },
        .init(sample: "zzz", words: ["zzz", "snore", "yawn", "sigh", "hum", "sniff", "purr"]) {
            SoundEffect(
                text: "", center: .zero, size: 38, rotation: -0.2, shape: .rise, amount: 0.9, top: Ink(hex: 0xBFD7FF), bottom: .violet,
                halo: .white, depth: 0)
        },
        .init(sample: "THOOM", words: ["thoom", "stomp", "clomp", "quake", "growl", "grr", "rrr"]) {
            SoundEffect(
                text: "", center: .zero, rotation: 0, shape: .arch, amount: 0.35, top: Ink(hex: 0x3A3646), bottom: .black, outline: .white,
                outlineWidth: 2.5, halo: .black, depth: 0)
        },
    ]

    public static func best(for text: String) -> EffectPreset {
        let t = text.lowercased()
        return all.first { $0.words.contains { t.contains($0) } } ?? all[0]
    }
}
