// Builds the "Suddenly" lettering fonts from pen strokes.
//
// Every glyph is a skeleton: the path a pen would take. The tool inks each skeleton with an
// angled elliptical nib, merges the strokes, spaces and kerns the letters by looking at their
// actual shapes, and writes TrueType files. No font software, no dependencies.
//
//   swiftc -O Tools/font/main.swift -o /tmp/makefont && /tmp/makefont <output folder>
//
// Like professional comic fonts this one is all capitals, with two drawings of every letter:
// one on the capital key, one on the small key, so doubled letters never look stamped.
// The capital I has crossbars (for the word "I") and the small i is a plain stroke.

import CoreGraphics
import Foundation

// MARK: - Skeletons (units: 0 is the baseline, 640 the top of the capitals)

let capitals: [Character: String] = [
    "A": "M0,-4 Q128,310 222,648 Q318,330 432,2 M74,196 L366,210",
    "B": "M26,640 L14,4 M-14,628 C300,706 366,366 52,344 M52,344 C444,356 420,-34 -10,4",
    "C": "M388,540 C318,680 116,676 40,464 C-34,240 44,-14 232,-10 C312,-8 372,34 408,104",
    "D": "M26,632 L16,6 M-18,630 C318,692 458,492 436,290 C414,84 232,-34 -14,4",
    "E": "M338,640 L22,624 L14,12 L352,2 M20,322 L286,336",
    "F": "M346,642 L22,624 L12,-6 M20,312 L284,328",
    "G": "M396,556 C322,680 122,684 40,468 C-34,240 46,-22 234,-12 C334,-6 398,50 406,140 L410,262 L236,254",
    "H": "M16,642 L8,-2 M396,648 L404,0 M12,312 L400,328",
    "I": "M0,628 L246,642 M126,636 L120,4 M-6,-2 L252,10",
    "J": "M146,630 L400,644 M306,638 L300,186 C292,-56 66,-62 0,128",
    "K": "M18,642 L8,-2 M374,640 L26,276 M124,380 L396,-4",
    "L": "M18,642 L8,8 L332,-2",
    "M": "M0,-2 L64,634 L268,196 L462,642 L532,0",
    "N": "M8,-2 L18,630 L392,8 L404,648",
    "O": "M232,640 C62,652 -6,482 0,310 C6,122 78,-14 238,-8 C408,-2 474,152 468,332 C462,520 388,630 232,640 Z",
    "P": "M26,634 L14,-4 M-14,624 C384,712 434,276 22,272",
    "Q": "M232,640 C62,652 -6,482 0,310 C6,122 78,-14 238,-8 C408,-2 474,152 468,332 C462,520 388,630 232,640 Z M284,176 L478,-66",
    "R": "M26,634 L14,-4 M-12,624 C366,712 410,318 26,306 M142,306 L396,-4",
    "S": "M356,548 C294,668 56,676 38,494 C24,336 366,356 370,170 C372,-38 74,-44 0,98",
    "T": "M0,622 L432,642 M220,632 L210,-2",
    "U": "M12,642 L6,232 C0,-74 402,-82 406,230 L412,648",
    "V": "M0,642 L204,-2 L418,648",
    "W": "M0,642 L128,0 L272,436 L416,0 L560,648",
    "X": "M10,640 L396,-2 M388,646 L0,-4",
    "Y": "M0,642 L204,326 M408,648 L196,308 L186,-2",
    "Z": "M14,626 L372,640 L0,10 L388,-2",
]

let plainI = "M10,644 L2,-2"

let digits: [Character: String] = [
    "0": "M190,640 C42,646 0,482 2,314 C4,112 62,-12 196,-8 C340,-4 382,140 378,326 C374,518 324,636 190,640 Z",
    "1": "M0,492 L132,642 L124,-2",
    "2": "M8,494 C38,690 366,690 342,468 C326,330 128,176 0,8 L374,-2",
    "3": "M14,566 C98,690 346,672 328,492 C316,382 208,346 108,344 C238,346 372,300 362,160 C346,-52 78,-54 0,92",
    "4": "M290,-2 L300,642 L0,186 L398,200",
    "5": "M340,640 L58,624 L30,344 C150,420 366,398 362,198 C358,-42 88,-62 0,82",
    "6": "M306,642 C128,540 8,370 4,190 C0,-60 346,-70 352,168 C354,368 78,388 14,206",
    "7": "M0,624 L368,640 L112,-2",
    "8": "M188,346 C18,400 22,642 190,640 C358,638 358,402 188,346 C-34,288 -22,-8 184,-8 C398,-8 402,292 188,346 Z",
    "9": "M338,430 C326,250 18,240 14,448 C10,690 336,690 342,440 C346,250 268,88 108,-2",
]

let marks: [Character: String] = [
    ".": "D8,12,56",
    ",": "M34,40 L-16,-112",
    "!": "M22,646 L10,206 D8,14,56",
    "?": "M0,498 C26,690 326,684 310,482 C298,352 146,334 146,196 D146,14,56",
    "'": "M20,652 L0,470",
    "\"": "M20,652 L0,470 M150,656 L132,474",
    ":": "D8,340,54 D8,60,54",
    ";": "D34,340,54 M40,60 L-10,-92",
    "-": "M0,296 L212,308",
    "(": "M136,742 C-34,520 -36,130 128,-96",
    ")": "M0,742 C168,520 170,130 6,-96",
    "/": "M0,-74 L262,726",
    "\\": "M0,726 L262,-74",
    "&": "M402,-4 L92,470 C20,596 110,662 190,652 C302,640 290,500 200,420 C58,320 -4,232 8,130 C28,-54 330,-42 388,268",
    "*": "M130,640 L130,350 M0,570 L258,420 M4,414 L254,576",
    "#": "M130,640 L70,0 M330,640 L270,0 M0,420 L410,432 M-10,206 L396,218",
    "%":
        "M400,640 L40,0 M100,640 C-20,630 -16,410 96,410 C210,414 206,636 100,640 Z M350,232 C232,224 236,-4 346,-6 C462,-2 456,226 350,232 Z",
    "+": "M0,300 L330,310 M170,470 L162,136",
    "=": "M0,396 L310,406 M0,212 L310,222",
    "$": "M340,520 C284,626 60,640 42,478 C28,340 346,356 350,190 C352,10 74,0 0,130 M206,734 L184,-86",
    "€": "M400,560 C330,672 160,676 92,464 C22,240 90,-10 262,-8 C330,-8 382,26 414,88 M-20,390 L300,402 M-24,250 L282,262",
    "£": "M350,540 C300,680 100,670 110,480 L132,240 C130,100 60,20 0,4 L372,0 M20,310 L280,320",
    "<": "M300,560 L0,310 L306,70",
    ">": "M0,560 L302,320 L4,70",
    "[": "M140,734 L0,728 L-6,-84 L140,-90",
    "]": "M0,734 L140,728 L146,-84 L4,-90",
    "{": "M150,742 C20,740 90,360 0,322 C90,290 20,-90 150,-94",
    "}": "M0,742 C130,740 60,360 150,322 C60,290 130,-90 0,-94",
    "|": "M4,740 L0,-90",
    "_": "M0,-90 L420,-84",
    "~": "M0,260 C70,380 160,370 220,310 C280,250 350,250 410,360",
    "^": "M0,430 L140,640 L280,434",
    "`": "M0,650 L110,520",
    "@":
        "M420,200 C360,150 300,180 300,260 L300,440 C200,520 110,430 116,310 C122,180 240,160 300,260 M300,260 C330,150 520,180 510,380 C500,560 400,660 260,650 C90,640 -10,500 0,300 C10,100 130,-30 300,-30 C380,-30 440,-10 490,30",
    "•": "D70,310,120",
    "·": "D8,310,54",
    "°": "M100,650 C0,646 0,500 98,498 C200,500 200,646 100,650 Z",
    "–": "M0,298 L330,310",
    "—": "M0,298 L200,306 M300,308 L500,316",
    "…": "D8,12,56 D190,12,56 D372,12,56",
    "“": "M50,650 L0,480 M190,654 L142,484",
    "”": "M50,652 L10,474 M190,656 L150,478",
    "‘": "M50,650 L0,480",
    "’": "M46,652 L0,470",
    "«": "M160,470 L0,310 L166,140 M340,474 L180,314 L346,144",
    "»": "M0,470 L160,310 L0,140 M180,474 L340,314 L180,144",
    "¡": "M10,430 L22,-10 D8,628,56",
    "¿": "M310,130 C284,-62 -16,-56 0,146 C12,276 164,294 164,432 D164,614,56",
    "♥": "F M200,40 C-90,280 0,640 200,470 C400,640 490,280 200,40 Z",
    "♪": "M150,90 L160,640 C190,520 330,520 330,390 F M150,96 C150,-20 0,-40 -10,50 C-16,150 150,170 150,96 Z",
    "♫":
        "M110,80 L120,600 L400,640 L392,120 F M112,86 C112,-20 -20,-40 -30,46 C-34,140 112,160 112,86 Z F M394,126 C394,20 262,0 252,86 C248,180 394,200 394,126 Z",
    "★": "F M210,660 L272,440 L470,440 L312,306 L372,90 L208,222 L44,90 L108,306 L-50,440 L150,440 Z",
    "©":
        "M250,590 C90,590 0,460 0,320 C0,170 100,50 250,50 C400,50 500,170 500,320 C500,460 410,590 250,590 Z M340,410 C290,480 160,460 160,320 C160,190 290,160 344,236",
    "™": "M0,640 L200,644 M100,642 L98,400 M250,400 L262,640 L330,480 L396,642 L412,400",
    "×": "M10,480 L290,150 M284,486 L0,146",
    "÷": "M0,304 L330,314 D164,500,50 D164,110,50",
    "º": "M80,650 C0,646 0,460 80,456 C164,460 164,646 80,650 Z M0,366 L164,370",
    "ª": "M0,456 L80,650 L160,458 M30,520 L132,524 M0,366 L164,370",
    "§":
        "M260,600 C200,690 40,650 50,540 C60,440 280,420 276,300 C270,200 120,210 60,280 C10,350 60,410 150,430 M60,280 C120,210 276,190 270,80 C264,-30 80,-40 20,60",
]

/// Accents, drawn around x = 0 so they can be centered over any letter.
let accents: [String: String] = [
    "acute": "M-40,0 L62,104", "grave": "M40,0 L-62,104", "circumflex": "M-92,0 L4,104 L96,2",
    "caron": "M-92,104 L2,0 L96,106", "tilde": "M-108,20 C-62,112 -16,84 6,56 C34,20 78,16 110,92",
    "diaeresis": "D-78,46,46 D82,48,46", "ring": "M2,124 C-66,120 -66,14 0,12 C68,14 70,120 2,124 Z",
    "macron": "M-104,50 L106,58", "breve": "M-90,104 C-60,-10 66,-10 94,106", "dot": "D0,46,48",
    "dblacute": "M-96,0 L-20,104 M34,0 L112,106",
    "cedilla": "M6,-24 L-8,-92 C70,-90 70,-196 -46,-184", "ogonek": "M30,-10 C-50,-70 -30,-170 70,-160",
    "comma": "M12,-84 L-24,-178",
]

let accented: [(Character, Character, String)] = [
    ("À", "A", "grave"), ("Á", "A", "acute"), ("Â", "A", "circumflex"), ("Ã", "A", "tilde"), ("Ä", "A", "diaeresis"), ("Å", "A", "ring"),
    ("Ā", "A", "macron"), ("Ă", "A", "breve"), ("Ą", "A", "ogonek"), ("Ç", "C", "cedilla"), ("Ć", "C", "acute"), ("Č", "C", "caron"),
    ("Ċ", "C", "dot"),
    ("Ď", "D", "caron"), ("È", "E", "grave"), ("É", "E", "acute"), ("Ê", "E", "circumflex"), ("Ë", "E", "diaeresis"), ("Ē", "E", "macron"),
    ("Ė", "E", "dot"), ("Ę", "E", "ogonek"), ("Ě", "E", "caron"), ("Ğ", "G", "breve"), ("Ġ", "G", "dot"), ("Ģ", "G", "comma"),
    ("Ì", "I", "grave"), ("Í", "I", "acute"), ("Î", "I", "circumflex"), ("Ï", "I", "diaeresis"), ("Ī", "I", "macron"), ("Į", "I", "ogonek"),
    ("İ", "I", "dot"),
    ("Ķ", "K", "comma"), ("Ĺ", "L", "acute"), ("Ļ", "L", "comma"), ("Ľ", "L", "caron"), ("Ñ", "N", "tilde"), ("Ń", "N", "acute"),
    ("Ņ", "N", "comma"), ("Ň", "N", "caron"),
    ("Ò", "O", "grave"), ("Ó", "O", "acute"), ("Ô", "O", "circumflex"), ("Õ", "O", "tilde"), ("Ö", "O", "diaeresis"), ("Ō", "O", "macron"),
    ("Ő", "O", "dblacute"),
    ("Ŕ", "R", "acute"), ("Ř", "R", "caron"), ("Ś", "S", "acute"), ("Ş", "S", "cedilla"), ("Š", "S", "caron"), ("Ș", "S", "comma"),
    ("Ţ", "T", "cedilla"), ("Ť", "T", "caron"), ("Ț", "T", "comma"), ("Ù", "U", "grave"), ("Ú", "U", "acute"), ("Û", "U", "circumflex"),
    ("Ü", "U", "diaeresis"),
    ("Ū", "U", "macron"), ("Ů", "U", "ring"), ("Ű", "U", "dblacute"), ("Ų", "U", "ogonek"), ("Ŵ", "W", "circumflex"), ("Ý", "Y", "acute"),
    ("Ŷ", "Y", "circumflex"),
    ("Ÿ", "Y", "diaeresis"), ("Ź", "Z", "acute"), ("Ż", "Z", "dot"), ("Ž", "Z", "caron"),
]

/// Letters that need their own extra strokes: base letter plus additions.
let special: [Character: String] = [
    "Æ": "M0,-4 L300,644 L600,640 M300,644 L292,8 L612,0 M296,324 L540,334 M96,204 L292,212",
    "Œ": "M300,632 C90,660 -8,490 0,310 C8,120 90,-24 300,4 M300,636 L620,640 M306,634 L298,8 L632,0 M302,322 L560,334",
    "Ø": "M232,640 C62,652 -6,482 0,310 C6,122 78,-14 238,-8 C408,-2 474,152 468,332 C462,520 388,630 232,640 Z M420,690 L40,-60",
    "Ð": "M66,632 L56,6 M22,630 C358,692 498,492 476,290 C454,84 272,-34 26,4 M-30,318 L236,328",
    "Đ": "M66,632 L56,6 M22,630 C358,692 498,492 476,290 C454,84 272,-34 26,4 M-30,318 L236,328",
    "Ł": "M58,642 L48,8 L372,-2 M-30,250 L196,400",
    "Þ": "M18,642 L8,-4 M14,496 C366,560 404,170 12,166",
]

// MARK: - Path parsing

struct Skeleton {
    var strokes = CGMutablePath()
    var fills = CGMutablePath()
    var dots: [(CGPoint, CGFloat)] = []
}

func parse(_ source: String, _ map: (CGPoint) -> CGPoint = { $0 }) -> Skeleton {
    var s = Skeleton()
    var filling = false
    var commands: [(Character, [CGFloat])] = []
    var number = ""
    func flush() {
        if !number.isEmpty, let v = Double(number) { commands[commands.count - 1].1.append(CGFloat(v)) }
        number = ""
    }
    for ch in source {
        if ch.isLetter {
            flush()
            commands.append((ch, []))
        } else if ch == "," || ch == " " {
            flush()
        } else if ch == "-" {
            flush()
            number = "-"
        } else {
            number.append(ch)
        }
    }
    flush()
    for (c, n) in commands {
        func p(_ i: Int) -> CGPoint { map(CGPoint(x: n[i], y: n[i + 1])) }
        let target = filling ? s.fills : s.strokes
        switch c {
        case "F": filling = true
        case "M": target.move(to: p(0))
        case "L": target.addLine(to: p(0))
        case "Q": target.addQuadCurve(to: p(2), control: p(0))
        case "C": target.addCurve(to: p(4), control1: p(0), control2: p(2))
        case "Z":
            target.closeSubpath()
            filling = false
        case "D": s.dots.append((p(0), n[2]))
        default: break
        }
    }
    return s
}

// MARK: - Pen

struct Style {
    var file: String, family: String, subfamily: String, weight: UInt16
    var pen: CGFloat, contrast: CGFloat, nibAngle: CGFloat, slant: CGFloat
    var stretch = CGSize(width: 1, height: 1)
    var tightness: CGFloat = 0
    var blocky = false
    var bold = false, italic = false
}

struct Random {
    var state: UInt64
    mutating func next() -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat((state >> 33) & 0xFFFFFF) / CGFloat(0xFFFFFF)
    }
    mutating func signed() -> CGFloat { next() * 2 - 1 }
}

func ink(_ s: Skeleton, _ style: Style) -> CGPath {
    // An elliptical nib is a round nib seen in squashed space.
    let nib = CGAffineTransform(rotationAngle: style.nibAngle).scaledBy(x: 1, y: style.contrast)
    var toNib = nib.inverted()
    let squashed = s.strokes.copy(using: &toNib)!
    let stroked = squashed.copy(
        strokingWithWidth: style.pen, lineCap: style.blocky ? .butt : .round,
        lineJoin: style.blocky ? .miter : .round, miterLimit: 3)
    var fromNib = nib
    var shape = stroked.copy(using: &fromNib)!.normalized(using: .winding)
    if !s.fills.isEmpty { shape = shape.union(s.fills.normalized(using: .winding), using: .winding) }
    for (c, d) in s.dots {
        let r = d / 2 * (0.95 + style.pen / 105)
        let box = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        let dot = style.blocky ? CGPath(rect: box, transform: nil) : CGPath(ellipseIn: box, transform: nil)
        shape = shape.isEmpty ? dot : shape.union(dot, using: .winding)
    }
    var lean = CGAffineTransform(a: 1, b: 0, c: style.slant, d: 1, tx: 0, ty: 0)
    return shape.copy(using: &lean)!
}

// MARK: - Glyph set

struct Glyph {
    var name: String
    var path: CGPath
    var advance: CGFloat = 0
    var codes: [UInt32]
    var isLetter = false
}

func wobble(_ source: String, seed: UInt64) -> (CGPoint) -> CGPoint {
    var r = Random(state: seed &* 7919 &+ 17)
    for _ in 0..<4 { _ = r.next() }
    let turn = r.signed() * 0.022
    let sx = 1 + r.signed() * 0.035
    let sy = 1 + r.signed() * 0.018
    let bend = r.signed() * 16
    let lift = r.signed() * 7
    let lean = r.signed() * 0.03
    return { p in
        let x = p.x * sx + p.y * lean
        let y = p.y * sy + lift
        let cx = x - 220
        let cy = y - 320
        return CGPoint(x: 220 + cx * cos(turn) - cy * sin(turn) + bend * sin(p.y / 640 * .pi), y: 320 + cx * sin(turn) + cy * cos(turn))
    }
}

func build(_ style: Style) -> [Glyph] {
    var glyphs: [Glyph] = [Glyph(name: ".notdef", path: ink(parse("M0,0 L0,640 L360,640 L360,0 Z"), style), codes: [])]
    func scaled(_ f: @escaping (CGPoint) -> CGPoint) -> (CGPoint) -> CGPoint {
        {
            let p = f($0)
            return CGPoint(x: p.x * style.stretch.width, y: p.y * style.stretch.height)
        }
    }
    func add(_ name: String, _ source: String, _ codes: [Character], seed: UInt64? = nil, letter: Bool = false) {
        let f = scaled(seed.map { wobble(source, seed: $0) } ?? { $0 })
        glyphs.append(
            Glyph(
                name: name, path: ink(parse(source, f), style),
                codes: codes.flatMap { $0.unicodeScalars.map(\.value) }, isLetter: letter))
    }
    let alphabet = capitals.keys.sorted()
    for c in alphabet {
        add(String(c), capitals[c]!, [c], letter: true)
        let small = Character(c.lowercased())
        add(String(small), c == "I" ? plainI : capitals[c]!, [small], seed: UInt64(c.unicodeScalars.first!.value), letter: true)
    }
    for c in digits.keys.sorted() { add("n\(c)", digits[c]!, [c]) }
    for c in marks.keys.sorted() { add("m\(c.unicodeScalars.first!.value)", marks[c]!, c == "'" ? [c, "′"] : [c]) }
    for c in special.keys.sorted() {
        add("s\(c.unicodeScalars.first!.value)", special[c]!, [c], letter: true)
        add(
            "t\(c.unicodeScalars.first!.value)", special[c]!, [Character(c.lowercased())], seed: UInt64(c.unicodeScalars.first!.value),
            letter: true)
    }
    for (code, base, mark) in accented {
        for small in [false, true] {
            // An accented I keeps to the plain stroke: crossbars and accents collide.
            let source = base == "I" ? plainI : capitals[base]!
            let seed: UInt64? = small ? UInt64(code.unicodeScalars.first!.value) : nil
            var s = parse(source, scaled(seed.map { wobble(source, seed: $0) } ?? { $0 }))
            let box = s.strokes.boundingBoxOfPath
            let below = ["cedilla", "ogonek", "comma"].contains(mark)
            let dx = box.midX + (mark == "ogonek" ? box.width * 0.35 : 0) + (base == "L" && mark == "caron" ? box.width * 0.2 : 0)
            let dy: CGFloat = below ? 0 : 728 * style.stretch.height
            let m = parse(accents[mark]!) { CGPoint(x: $0.x * style.stretch.width + dx, y: $0.y + dy) }
            s.strokes.addPath(m.strokes)
            s.dots += m.dots
            let chars = small ? [Character(code.lowercased())] : [code]
            if small && code == "İ" { continue }
            glyphs.append(
                Glyph(
                    name: "a\(code.unicodeScalars.first!.value)\(small ? "s" : "")", path: ink(s, style),
                    codes: chars.flatMap { $0.unicodeScalars.map(\.value) }, isLetter: true))
        }
    }
    glyphs.append(Glyph(name: "dotlessi", path: ink(parse(plainI, scaled { $0 }), style), codes: [0x131], isLetter: true))
    // Normalise so every style has the same capital height.
    let capital = glyphs.first { $0.name == "H" }!.path.boundingBoxOfPath
    var fit = CGAffineTransform(scaleX: 700 / capital.height, y: 700 / capital.height).translatedBy(x: 0, y: -capital.minY)
    for i in glyphs.indices { glyphs[i].path = glyphs[i].path.copy(using: &fit)! }
    return glyphs
}

// MARK: - Spacing by shape

/// Distance from the glyph box edge to the ink at several heights.
struct Profile {
    var left: [CGFloat?]
    var right: [CGFloat?]
}
let bands = stride(from: CGFloat(20), through: 690, by: 45).map { $0 }

func profile(_ path: CGPath, slant: CGFloat) -> Profile {
    var upright = CGAffineTransform(a: 1, b: 0, c: -slant, d: 1, tx: 0, ty: 0)
    let p = path.copy(using: &upright)!
    var left: [CGFloat?] = []
    var right: [CGFloat?] = []
    let flat = flatten(p)
    for y in bands {
        var lo = CGFloat.infinity
        var hi = -CGFloat.infinity
        for contour in flat {
            for i in contour.indices {
                let a = contour[i]
                let b = contour[(i + 1) % contour.count]
                for yy in [y - 18, y, y + 18] where (a.y <= yy) != (b.y <= yy) {
                    let x = a.x + (yy - a.y) / (b.y - a.y) * (b.x - a.x)
                    lo = min(lo, x)
                    hi = max(hi, x)
                }
            }
        }
        left.append(lo.isFinite ? lo : nil)
        right.append(hi.isFinite ? hi : nil)
    }
    return Profile(left: left, right: right)
}

func flatten(_ path: CGPath) -> [[CGPoint]] {
    var out: [[CGPoint]] = []
    var cur: [CGPoint] = []
    var last = CGPoint.zero
    path.applyWithBlock { e in
        let p = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint:
            if cur.count > 2 { out.append(cur) }
            cur = [p[0]]
            last = p[0]
        case .addLineToPoint:
            cur.append(p[0])
            last = p[0]
        case .addQuadCurveToPoint:
            for i in 1...6 {
                let t = CGFloat(i) / 6
                let u = 1 - t
                cur.append(
                    CGPoint(
                        x: u * u * last.x + 2 * u * t * p[0].x + t * t * p[1].x, y: u * u * last.y + 2 * u * t * p[0].y + t * t * p[1].y))
            }
            last = p[1]
        case .addCurveToPoint:
            for i in 1...8 {
                let t = CGFloat(i) / 8
                let u = 1 - t
                cur.append(
                    CGPoint(
                        x: u * u * u * last.x + 3 * u * u * t * p[0].x + 3 * u * t * t * p[1].x + t * t * t * p[2].x,
                        y: u * u * u * last.y + 3 * u * u * t * p[0].y + 3 * u * t * t * p[1].y + t * t * t * p[2].y))
            }
            last = p[2]
        case .closeSubpath:
            if cur.count > 2 { out.append(cur) }
            cur = []
        @unknown default: break
        }
    }
    if cur.count > 2 { out.append(cur) }
    return out
}

/// How far apart two shapes look: a soft average of the gaps, dominated by the closest ones.
func gap(_ a: Profile, _ b: Profile, _ limit: CGFloat) -> CGFloat? {
    var sum: CGFloat = 0
    var weight: CGFloat = 0
    var nearest = CGFloat.infinity
    for i in bands.indices {
        guard let r = a.right[i], let l = b.left[i] else { continue }
        nearest = min(nearest, l - r)
    }
    guard nearest.isFinite else { return nil }
    for i in bands.indices {
        let d: CGFloat
        if let r = a.right[i], let l = b.left[i] { d = min(l - r - nearest, limit) } else { d = limit }
        sum += d
        weight += 1
    }
    return nearest + sum / weight * 0.62
}

// MARK: - TrueType writer

struct Bytes {
    var data = Data()
    mutating func u8(_ v: Int) { data.append(UInt8(truncatingIfNeeded: v)) }
    mutating func u16(_ v: Int) {
        u8(v >> 8)
        u8(v)
    }
    mutating func u32(_ v: Int) {
        u16(v >> 16)
        u16(v)
    }
    mutating func tag(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
    mutating func pad() { while data.count % 4 != 0 { u8(0) } }
}

func quadratics(_ path: CGPath) -> [[(CGPoint, Bool)]] {
    var out: [[(CGPoint, Bool)]] = []
    var cur: [(CGPoint, Bool)] = []
    var last = CGPoint.zero
    func close() {
        if cur.count > 1, let f = cur.first, let l = cur.last, l.1, hypot(f.0.x - l.0.x, f.0.y - l.0.y) < 0.8 { cur.removeLast() }
        if cur.count > 2 { out.append(cur) }
        cur = []
    }
    path.applyWithBlock { e in
        let p = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint:
            close()
            cur = [(p[0], true)]
            last = p[0]
        case .addLineToPoint:
            if hypot(p[0].x - last.x, p[0].y - last.y) > 0.8 {
                cur.append((p[0], true))
                last = p[0]
            }
        case .addQuadCurveToPoint:
            cur.append((p[0], false))
            cur.append((p[1], true))
            last = p[1]
        case .addCurveToPoint:
            let p0 = last
            let c1 = p[0]
            let c2 = p[1]
            let p3 = p[2]
            let size = hypot(p3.x - p0.x, p3.y - p0.y)
            let n = size > 120 ? 4 : 2
            func at(_ t: CGFloat) -> CGPoint {
                let u = 1 - t
                return CGPoint(
                    x: u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p3.x,
                    y: u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p3.y)
            }
            func slope(_ t: CGFloat) -> CGPoint {
                let u = 1 - t
                return CGPoint(
                    x: 3 * u * u * (c1.x - p0.x) + 6 * u * t * (c2.x - c1.x) + 3 * t * t * (p3.x - c2.x),
                    y: 3 * u * u * (c1.y - p0.y) + 6 * u * t * (c2.y - c1.y) + 3 * t * t * (p3.y - c2.y))
            }
            for i in 0..<n {
                let t0 = CGFloat(i) / CGFloat(n)
                let t1 = CGFloat(i + 1) / CGFloat(n)
                let h = (t1 - t0) / 2
                let a = at(t0)
                let b = at(t1)
                let da = slope(t0)
                let db = slope(t1)
                let c = CGPoint(x: (a.x + da.x * h + b.x - db.x * h) / 2, y: (a.y + da.y * h + b.y - db.y * h) / 2)
                cur.append((c, false))
                cur.append((b, true))
            }
            last = p3
        case .closeSubpath: close()
        @unknown default: break
        }
    }
    close()
    return out
}

func write(_ style: Style, to folder: URL) throws {
    var glyphs = build(style)
    let slant = style.slant
    var profiles = glyphs.map { profile($0.path, slant: slant) }
    // Side bearings: put each glyph next to an H on both sides and even out the gaps.
    let limit: CGFloat = 170
    let hIndex = glyphs.firstIndex { $0.name == "H" }!
    let target = gap(profiles[hIndex], shift(profiles[hIndex], by: 0), limit).map { _ in CGFloat(132) - style.tightness }!
    func shift(_ p: Profile, by d: CGFloat) -> Profile {
        Profile(left: p.left.map { $0.map { $0 + d } }, right: p.right.map { $0.map { $0 + d } })
    }
    let hBearing = { () -> CGFloat in  // distance ink-to-edge for a straight stem
        let h = profiles[hIndex]
        let w = h.right.compactMap { $0 }.max()!
        let g = gap(h, shift(h, by: w), limit)!
        return (target - g) / 2
    }()
    for i in glyphs.indices {
        let inked = profiles[i].left.contains { $0 != nil }
        var upright = CGAffineTransform(a: 1, b: 0, c: -slant, d: 1, tx: 0, ty: 0)
        let bounds = glyphs[i].path.copy(using: &upright)!.boundingBoxOfPath
        var left = hBearing
        var right = hBearing
        if inked && glyphs[i].isLetter {
            let h = profiles[hIndex]
            let hRight = h.right.compactMap { $0 }.max()!
            let hLeft = h.left.compactMap { $0 }.min()!
            // Half the correction goes to the bearing; the rest is left to pair kerning.
            if let g = gap(shift(h, by: -hRight), shift(profiles[i], by: -bounds.minX), limit) { left = max(8, target - g - hBearing) }
            if let g = gap(shift(profiles[i], by: -bounds.maxX), shift(h, by: -hLeft), limit) { right = max(8, target - g - hBearing) }
        } else {
            left = 34
            right = 34
        }
        var move = CGAffineTransform(translationX: left - bounds.minX, y: 0)
        glyphs[i].path = glyphs[i].path.copy(using: &move)!
        glyphs[i].advance = (bounds.width + left + right).rounded()
        profiles[i] = shift(profiles[i], by: left - bounds.minX)
    }
    glyphs.insert(Glyph(name: "space", path: CGMutablePath(), advance: style.blocky ? 220 : 250, codes: [0x20, 0xA0]), at: 1)
    profiles.insert(Profile(left: bands.map { _ in nil }, right: bands.map { _ in nil }), at: 1)

    // Pair kerning from the same measure.
    var pairs: [(Int, Int, Int)] = []
    let soft = Set(".,!?'\"-:;’‘“”…".unicodeScalars.map(\.value))
    let kernable = glyphs.indices.filter {
        glyphs[$0].isLetter && !glyphs[$0].name.hasPrefix("a") || glyphs[$0].codes.contains { soft.contains($0) }
    }
    for a in kernable {
        for b in kernable {
            guard glyphs[a].isLetter || glyphs[b].isLetter else { continue }
            guard let g = gap(profiles[a], shift(profiles[b], by: glyphs[a].advance), limit) else { continue }
            // Punctuation tucks in a little, never underneath the letter before it.
            let tightest: CGFloat = glyphs[a].isLetter && glyphs[b].isLetter ? -150 : -62
            let k = Int(max(tightest, min(24, (target - g) * 0.8)).rounded())
            if abs(k) >= 10 { pairs.append((a, b, k)) }
        }
    }
    if pairs.count > 10900 { pairs = Array(pairs.sorted { abs($0.2) > abs($1.2) }.prefix(10900)) }
    pairs.sort { ($0.0, $0.1) < ($1.0, $1.1) }

    // glyf + loca
    var glyf = Bytes()
    var loca = [0]
    var maxPoints = 0
    var maxContours = 0
    var box = CGRect.null
    for g in glyphs {
        let contours = quadratics(g.path)
        if !contours.isEmpty {
            let pts = contours.flatMap { $0 }.map { (Int($0.0.x.rounded()), Int($0.0.y.rounded()), $0.1) }
            let xs = pts.map(\.0)
            let ys = pts.map(\.1)
            glyf.u16(contours.count)
            glyf.u16(xs.min()!)
            glyf.u16(ys.min()!)
            glyf.u16(xs.max()!)
            glyf.u16(ys.max()!)
            box = box.union(CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
            var end = -1
            for c in contours {
                end += c.count
                glyf.u16(end)
            }
            glyf.u16(0)
            for p in pts { glyf.u8(p.2 ? 1 : 0) }
            var lx = 0
            for p in pts {
                glyf.u16(p.0 - lx)
                lx = p.0
            }
            var ly = 0
            for p in pts {
                glyf.u16(p.1 - ly)
                ly = p.1
            }
            glyf.pad()
            maxPoints = max(maxPoints, pts.count)
            maxContours = max(maxContours, contours.count)
        }
        loca.append(glyf.data.count)
    }
    var tables: [(String, Data)] = []
    var b = Bytes()
    loca.forEach { b.u32($0) }
    tables.append(("loca", b.data))
    tables.append(("glyf", glyf.data))
    // head
    b = Bytes()
    b.u32(0x0001_0000)
    b.u32(0x0001_0000)
    b.u32(0)
    b.u32(0x5F0F_3CF5)
    b.u16(0x000B)
    b.u16(1000)
    b.u32(0)
    b.u32(0x0E8C_2A00 - 0)
    b.u32(0)
    b.u32(0x0E8C_2A00)
    b.u16(Int(box.minX))
    b.u16(Int(box.minY))
    b.u16(Int(box.maxX))
    b.u16(Int(box.maxY))
    b.u16((style.bold ? 1 : 0) | (style.italic ? 2 : 0))
    b.u16(8)
    b.u16(2)
    b.u16(1)
    b.u16(0)
    tables.append(("head", b.data))
    let ascent = 930
    let descent = -230
    b = Bytes()
    b.u32(0x0001_0000)
    b.u16(ascent)
    b.u16(descent)
    b.u16(0)
    b.u16(Int(glyphs.map(\.advance).max()!))
    b.u16(Int(box.minX))
    b.u16(-60)
    b.u16(Int(box.maxX))
    b.u16(1)
    b.u16(0)
    b.u16(0)
    for _ in 0..<5 { b.u16(0) }
    b.u16(glyphs.count)
    tables.append(("hhea", b.data))
    b = Bytes()
    for g in glyphs {
        b.u16(Int(g.advance))
        b.u16(g.path.isEmpty ? 0 : Int(g.path.boundingBoxOfPath.minX.rounded()))
    }
    tables.append(("hmtx", b.data))
    b = Bytes()
    b.u32(0x0001_0000)
    b.u16(glyphs.count)
    b.u16(maxPoints)
    b.u16(maxContours)
    for v in [0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0] { b.u16(v) }
    tables.append(("maxp", b.data))
    // cmap format 4
    var map: [(Int, Int)] = []
    for (i, g) in glyphs.enumerated() { for c in g.codes where c < 0xFFFF { map.append((Int(c), i)) } }
    map.sort { $0.0 < $1.0 }
    var segments: [(Int, Int, Int)] = []
    for (c, g) in map {
        if let l = segments.last, l.1 == c - 1, l.2 + (c - l.0) == g {
            segments[segments.count - 1].1 = c
        } else {
            segments.append((c, c, g))
        }
    }
    segments.append((0xFFFF, 0xFFFF, 0))
    let n = segments.count
    let power = Int(pow(2, floor(log2(Double(n)))))
    b = Bytes()
    b.u16(0)
    b.u16(1)
    b.u16(3)
    b.u16(1)
    b.u32(12)
    b.u16(4)
    b.u16(16 + n * 8)
    b.u16(0)
    b.u16(n * 2)
    b.u16(power * 2)
    b.u16(Int(log2(Double(power))))
    b.u16((n - power) * 2)
    segments.forEach { b.u16($0.1) }
    b.u16(0)
    segments.forEach { b.u16($0.0) }
    segments.forEach { b.u16($0.0 == 0xFFFF ? 1 : $0.2 - $0.0) }
    segments.forEach { _ in b.u16(0) }
    tables.append(("cmap", b.data))
    // kern format 0
    b = Bytes()
    b.u16(0)
    b.u16(1)
    b.u16(0)
    b.u16(14 + pairs.count * 6)
    b.u16(1)
    b.u16(pairs.count)
    let kp = pairs.isEmpty ? 1 : Int(pow(2, floor(log2(Double(pairs.count)))))
    b.u16(kp * 6)
    b.u16(Int(log2(Double(kp))))
    b.u16((pairs.count - kp) * 6)
    pairs.forEach {
        b.u16($0.0)
        b.u16($0.1)
        b.u16($0.2)
    }
    tables.append(("kern", b.data))
    // name
    let full = style.subfamily == "Regular" ? style.family : "\(style.family) \(style.subfamily)"
    let names: [(Int, String)] = [
        (0, "Copyright 2026 The Suddenly contributors"), (1, style.family), (2, style.subfamily), (3, "1.0;\(style.file)"), (4, full),
        (5, "Version 1.0"), (6, style.file), (13, "This font is licensed under the SIL Open Font License, Version 1.1."),
        (14, "https://openfontlicense.org"),
    ]
    b = Bytes()
    b.u16(0)
    b.u16(names.count)
    b.u16(6 + names.count * 12)
    var strings = Bytes()
    for (id, s) in names {
        let u = Array(s.utf16)
        b.u16(3)
        b.u16(1)
        b.u16(0x409)
        b.u16(id)
        b.u16(u.count * 2)
        b.u16(strings.data.count)
        u.forEach { strings.u16(Int($0)) }
    }
    b.data.append(strings.data)
    tables.append(("name", b.data))
    b = Bytes()
    b.u32(0x0003_0000)
    b.u32(style.italic ? Int(-atan(slant) * 180 / .pi * 65536) : 0)
    b.u16(-110)
    b.u16(60)
    b.u32(0)
    for _ in 0..<4 { b.u32(0) }
    tables.append(("post", b.data))
    // OS/2 v4
    let average = Int(glyphs.map(\.advance).reduce(0, +)) / glyphs.count
    b = Bytes()
    b.u16(4)
    b.u16(average)
    b.u16(Int(style.weight))
    b.u16(5)
    b.u16(0)
    for v in [650, 600, 0, 75, 650, 600, 0, 350, 60, 300, 0] { b.u16(v) }
    for v in [3, 0, 5, 2, 0, 0, 0, 0, 0, 0] { b.u8(v) }
    b.u32(3)
    b.u32(0)
    b.u32(0)
    b.u32(0)
    b.tag("SDNL")
    b.u16((style.italic ? 1 : 0) | (style.bold ? 32 : 0) | (!style.bold && !style.italic ? 64 : 0))
    b.u16(0x20)
    b.u16(0x266B)
    b.u16(ascent)
    b.u16(descent)
    b.u16(0)
    b.u16(960)
    b.u16(260)
    b.u32(1)
    b.u32(0)
    b.u16(700)
    b.u16(700)
    b.u16(0)
    b.u16(32)
    b.u16(2)
    tables.append(("OS/2", b.data))

    // Assemble
    func checksum(_ d: Data) -> UInt32 {
        var s: UInt32 = 0
        var i = 0
        let a = [UInt8](d) + [0, 0, 0]
        while i < d.count {
            s = s &+ (UInt32(a[i]) << 24 | UInt32(a[i + 1]) << 16 | UInt32(a[i + 2]) << 8 | UInt32(a[i + 3]))
            i += 4
        }
        return s
    }
    tables.sort { $0.0 < $1.0 }
    var file = Bytes()
    let tp = Int(pow(2, floor(log2(Double(tables.count)))))
    file.u32(0x0001_0000)
    file.u16(tables.count)
    file.u16(tp * 16)
    file.u16(Int(log2(Double(tp))))
    file.u16((tables.count - tp) * 16)
    var offset = 12 + tables.count * 16
    var headAt = 0
    for (t, d) in tables {
        file.tag(t)
        file.u32(Int(checksum(d)))
        file.u32(offset)
        file.u32(d.count)
        if t == "head" { headAt = offset }
        offset += (d.count + 3) & ~3
    }
    for (_, d) in tables {
        file.data.append(d)
        file.pad()
    }
    let adjust = Int(UInt32(0xB1B0_AFBA) &- checksum(file.data))
    for i in 0..<4 { file.data[headAt + 8 + i] = UInt8(truncatingIfNeeded: adjust >> (24 - i * 8)) }
    let url = folder.appendingPathComponent(style.file + ".ttf")
    try file.data.write(to: url)
    print("\(url.lastPathComponent): \(glyphs.count) glyphs, \(pairs.count) kerning pairs, \(file.data.count / 1024) KB")
}

let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let lean: CGFloat = 0.2
let nib: CGFloat = 0.5
let styles = [
    Style(
        file: "SuddenlyLetters-Regular", family: "Suddenly Letters", subfamily: "Regular", weight: 400, pen: 88, contrast: 0.76,
        nibAngle: nib, slant: 0, stretch: CGSize(width: 1.09, height: 1)),
    Style(
        file: "SuddenlyLetters-Italic", family: "Suddenly Letters", subfamily: "Italic", weight: 400, pen: 88, contrast: 0.76,
        nibAngle: nib, slant: lean, stretch: CGSize(width: 1.09, height: 1), italic: true),
    Style(
        file: "SuddenlyLetters-Bold", family: "Suddenly Letters", subfamily: "Bold", weight: 700, pen: 138, contrast: 0.74, nibAngle: nib,
        slant: 0, stretch: CGSize(width: 1.14, height: 1), bold: true),
    Style(
        file: "SuddenlyLetters-BoldItalic", family: "Suddenly Letters", subfamily: "Bold Italic", weight: 700, pen: 138, contrast: 0.74,
        nibAngle: nib, slant: lean, stretch: CGSize(width: 1.14, height: 1), bold: true, italic: true),
    Style(
        file: "SuddenlyBoom", family: "Suddenly Boom", subfamily: "Regular", weight: 900, pen: 232, contrast: 0.7, nibAngle: 0.35,
        slant: 0.12, stretch: CGSize(width: 1.12, height: 1.25), tightness: 44, blocky: true),
]
DispatchQueue.concurrentPerform(iterations: styles.count) { i in
    do { try write(styles[i], to: folder) } catch { print("failed:", error) }
}
