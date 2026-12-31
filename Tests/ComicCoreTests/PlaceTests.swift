import CoreGraphics
import XCTest

@testable import ComicCore

final class PlaceTests: XCTestCase {
    private func check(_ text: String, _ place: Place?, night: Bool = false, line: UInt = #line) {
        let got = Place.named(in: text)
        XCTAssertEqual(got?.place, place, text, line: line)
        if place != nil { XCTAssertEqual(got?.night, night, "night: \(text)", line: line) }
    }

    func testPlacesInEnglish() {
        check("Wide shot of the family's kitchen in the morning, Tom at the table.", .kitchen)
        check("They race each other along the BEACH, laughing.", .beach)
        check("Mia sits on the sofa with the dog on her lap", .home)
        check("Dad tucks her in. Bedroom, soft light.", .bedroom, night: true)
        check("The teacher writes on the blackboard while Leo yawns", .classroom)
        check("A quiet street with a parked car", .street)
        check("On a bench in the park, feeding ducks", .park)
        check("The cat runs over the rooftops", .rooftops)
        check("Lost in the woods, holding hands", .forest)
        check("Their spaceship lands on a small green planet", .space)
        check("Everyone cheers at the birthday party", .party)
        check("In the car, singing, hills going by", .road)
    }

    func testPlacesInOtherLanguages() {
        check("A mãe está na cozinha a fazer um bolo", .kitchen)
        check("Os dois na praia, de manhã", .beach)
        check("O professor aponta para o quadro na sala de aula", .classroom)
        check("O cão corre pela rua", .street)
        check("El niño juega en el JARDÍN", .park)
        check("La familia en la cocina, desayunando", .kitchen)
        check("Una nave espacial cruza la galaxia", .space)
        check("Les enfants courent dans la forêt", .forest)
        check("À l'école, tout le monde rit", .classroom)
        check("Sur les toits de la ville", .rooftops)
        check("Oma kocht in der Küche", .kitchen)
        check("Die Kinder spielen auf der Straße", .street)
        check("Ein Picknick auf der Wiese", .park)
    }

    func testNight() {
        check("Kitchen at night, only the fridge light on", .kitchen, night: true)
        check("The beach at midnight", .beach, night: true)
        check("The moon over the rooftops", .rooftops, night: true)
        check("Bedtime. She pulls up the blanket.", .bedroom, night: true)
        check("The boy is asleep in his bed", .bedroom, night: true)
        check("He wakes up in his bed, sun on his face, still sleepy", .bedroom)
        check("A lua brilha sobre a floresta à noite", .forest, night: true)
        check("La calle de noche, vacía", .street, night: true)
        check("La chambre, la nuit", .bedroom, night: true)
        check("Nachts im Wald", .forest, night: true)
        check("They bounce about on the moon", .space)
    }

    /// The most specific place wins, then the one named first.
    func testSpecificPlacesWin() {
        check("At home, in the kitchen", .kitchen)
        check("The city seen from the roof", .rooftops)
        check("In front of the house, on the street", .street)
        check("A rocket on the shelf in his bedroom", .bedroom)
        check("A birthday cake on the kitchen table", .kitchen)
        check("From the park they look at the beach", .park)
    }

    func testOrdinarySentencesNameNoPlace() {
        for t in [
            "", "Close-up of her face, worried", "He smiles and waves at them", "Dad parks the car and gets out",
            "We park the car and wait", "There is no space left on the page", "She has dark hair and a red coat",
            "A knight in shining armor",
            "The third party never answered", "They move closer to each other", "A strand of hair falls over her eye",
            "The season changes; the plant grows", "It is dark and nobody speaks", "Er lacht laut", "Ela ri-se com vontade",
            "Il ouvre la bouche", "Se miran sin decir nada",
        ] { check(t, nil) }
    }

    func testEveryPlaceDrawsAtOddSizes() {
        for size in [
            CGSize(width: 110, height: 110), CGSize(width: 110, height: 244), CGSize(width: 352, height: 110), CGSize(width: 9, height: 40),
            CGSize(width: 40, height: 9), .zero,
        ] {
            for p in Place.allCases {
                for night in [false, true] {
                    let i = p.picture(size, night: night, seed: 5)
                    XCTAssertEqual(i.width, Int(max(8, size.width) * 3))
                    XCTAssertEqual(i.height, Int(max(8, size.height) * 3))
                }
            }
        }
        for size in [
            CGSize(width: 156, height: 104), CGSize(width: 100, height: 100), CGSize(width: 300, height: 80),
            CGSize(width: 60, height: 300), .zero,
        ] {
            for c in Cover.allCases { XCTAssertEqual(c.picture(size, scale: 1).width, Int(max(8, size.width))) }
        }
    }

    /// No side of a panel is left empty, and nights are darker than days.
    func testNoEmptySidesAndDarkNights() {
        for size in [CGSize(width: 130, height: 130), CGSize(width: 330, height: 110), CGSize(width: 110, height: 230)] {
            for p in Place.allCases {
                let day = Pixels(p.picture(size, seed: 2))
                let night = Pixels(p.picture(size, night: true, seed: 2))
                let w = day.w
                let h = day.h
                XCTAssertLessThan(night.light, day.light * 0.85, "\(p)")
                for (side, x) in [("left", 0..<(w / 4)), ("right", (w * 3 / 4)..<w)] {
                    XCTAssertGreaterThan(day.colors(x, (h / 3)..<h), 12, "\(p), \(side), \(size)")
                }
            }
        }
    }

    func testTheSameSeedDrawsTheSame() {
        let size = CGSize(width: 140, height: 120)
        for p in Place.allCases {
            let a = Pixels(p.picture(size, seed: 3)).bytes
            XCTAssertEqual(a, Pixels(p.picture(size, seed: 3)).bytes, "\(p)")
            XCTAssertNotEqual(a, Pixels(p.picture(size, seed: 4)).bytes, "\(p)")
        }
        for c in Cover.allCases { XCTAssertEqual(Pixels(c.picture(size, scale: 1)).bytes, Pixels(c.picture(size, scale: 1)).bytes, "\(c)") }
    }

    private struct Pixels {
        let w: Int, h: Int, bytes: [UInt8]
        init(_ i: CGImage) {
            w = i.width
            h = i.height
            var b = [UInt8](repeating: 0, count: w * h * 4)
            CGContext(
                data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            bytes = b
        }
        var light: Double {
            var t = 0
            for k in stride(from: 0, to: bytes.count, by: 4) { t += Int(bytes[k]) + Int(bytes[k + 1]) + Int(bytes[k + 2]) }
            return Double(t)
        }
        /// How many clearly different colors there are in a part of it.
        func colors(_ x: Range<Int>, _ y: Range<Int>) -> Int {
            var s = Set<Int>()
            for r in y {
                for q in x {
                    let k = (r * w + q) * 4
                    s.insert(Int(bytes[k] >> 5) << 6 | Int(bytes[k + 1] >> 5) << 3 | Int(bytes[k + 2] >> 5))
                }
            }
            return s.count
        }
    }
}
