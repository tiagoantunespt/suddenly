import CoreGraphics
import XCTest

@testable import ComicCore

extension TestArt {
    /// Somebody on nothing, as if cut out of a photo. With `part` below 1, the photo ended before they did.
    static func cutOut(_ p: Player, part: CGFloat = 1, height: CGFloat = 480) -> CGImage {
        let all = p.picture(height: height)
        return part == 1 ? all : all.cropping(to: CGRect(x: 0, y: 0, width: all.width, height: Int(CGFloat(all.height) * part)))!
    }
}

/// Who is in a comic, and what becomes of them.
final class CastTests: XCTestCase {
    private let dad = CastMember(name: "DAD", role: "the dad"), mia = CastMember(name: "MIA", role: "the daughter"),
        dog = CastMember(name: "BISCUIT", role: "a dog")
    private let photo: [Comic.Found] = [
        .init(asset: "small", height: 0.4), .init(asset: "dog", isPet: true, height: 0.3), .init(asset: "tall", height: 0.9),
    ]

    func testWhoIsWhoInAPhotoOfSeveral() {
        func match(_ m: CastMember...) -> [String?] { Comic.Found.match(m, in: photo).map { $0?.asset } }
        XCTAssertEqual(match(mia, dad, dog), ["small", "tall", "dog"])
        XCTAssertEqual(match(mia), ["small"])
        XCTAssertEqual(match(dad), ["tall"])
        XCTAssertEqual(match(dad, CastMember(name: "MUM"), CastMember(name: "JO")), ["tall", "small", nil], "nobody is left for the third")
        // One for one needs no guessing, whatever it looks like.
        XCTAssertEqual(Comic.Found.match([dog], in: [.init(asset: "toy")]).map { $0?.asset }, ["toy"])
    }

    func testPhotosFindTheirPart() {
        var c = Comic()
        c.cast = [dad, mia, dog]
        XCTAssertEqual(c.seat(photo), ["MIA", "BISCUIT", "DAD"])
        XCTAssertEqual(c.cast.map(\.photos), [["tall"], ["small"], ["dog"]])
        // Whoever there is no part for joins, under a name nobody has.
        XCTAssertEqual(c.seat([.init(asset: "cat", isPet: true), .init(asset: "friend")]), ["PEPPER", "ALEX"])
        XCTAssertEqual(c.cast.last?.photos, ["friend"])
        XCTAssertEqual(c.cast.count, 5)
        XCTAssertEqual(c.join(dad), "DAD 2")
        XCTAssertEqual(c.join(dad), "DAD 3")
    }

    func testSomebodyFromAnotherComicTakesOverAPart() {
        var c = Comic(script: "PAGE 1\nPANEL 1: Dad waits.\nDAD: Well?", cast: [dad, mia, dog])
        XCTAssertEqual(c.invite(CastMember(name: "TOM", role: "a friend", photos: ["tom"]), for: ["DAD", "MIA", "BISCUIT"]), "TOM")
        XCTAssertEqual(c.member("TOM"), CastMember(name: "TOM", role: "the dad", photos: ["tom"]))
        XCTAssertNil(c.member("DAD"))
        XCTAssertEqual(c.script, "PAGE 1\nPANEL 1: Tom waits.\nTOM: Well?")
        XCTAssertEqual(c.invite(CastMember(name: "SOMEBODY", photos: ["tom"])), "TOM", "it is the same photo, so it is the same person")
        XCTAssertEqual(c.invite(CastMember(name: "REX", role: "a dog", photos: ["rex"]), for: ["MIA"]), "REX")
        XCTAssertEqual(c.cast.count, 4, "a dog doesn't play the daughter")
    }

    func testANewCastKeepsItsPhotos() {
        var c = Comic(cast: [CastMember(name: "DAD", look: "a beard", role: "the dad", photos: ["a"]), mia])
        c.sheet = CastSheet(asset: "sheet", style: .clear, names: ["DAD"])
        c.recast([CastMember(name: "DAD"), CastMember(name: "ROBOT", look: "red")])
        XCTAssertEqual(
            c.cast, [CastMember(name: "DAD", look: "a beard", role: "the dad", photos: ["a"]), CastMember(name: "ROBOT", look: "red")])
        XCTAssertNotNil(c.sheet, "nothing about Dad has changed")
        c.recast([CastMember(name: "DAD", look: "no beard", photos: ["b", "a"])])
        XCTAssertEqual(c.cast[0].photos, ["b", "a"])
        XCTAssertNil(c.sheet, "a drawing of the old Dad is no use")
        c.sheet = CastSheet(asset: "sheet", style: .clear, names: ["DAD"])
        c.recast([mia])
        XCTAssertNil(c.sheet, "nor is one of somebody who has left")
    }

    func testEverybodyWithoutAPhotoGetsAnActor() {
        var c = Comic(cast: [
            dad, mia, CastMember(name: "ZOE", role: "a daughter"), dog, CastMember(name: "KIM", photos: ["kim"]), CastMember(name: "SAM"),
        ])
        c.fillParts()
        XCTAssertEqual(c.cast.map(\.player), [.man, .girl, .boy, .dog, nil, .woman], "nobody plays two parts while there are others")
        for (role, player) in [
            ("a cachorra, a dog", Player.dog), ("la abuela", .grandma), ("o filho", .boy), ("die Katze", .cat), ("a robot", .robot),
            ("the toddler", .baby), ("the teacher", .woman),
        ] { XCTAssertEqual(Player.suited(to: role), player, role) }
        XCTAssertEqual(CastMember(name: "A", role: "o cão").build, .pet)
        XCTAssertEqual(
            CastMember(name: "A", role: "the hot dog seller’s son").build, .pet, "the first word that says something wins, right or wrong")
    }

    /// Books describe people with everybody around them.
    func testAGirlInHerGrandfathersCoatIsAGirl() {
        for (role, look, player) in [
            ("a girl", "Nine years old. Her grandfather's yellow oilskin, down to her ankles", Player.girl),
            ("a girl", "Walks everywhere with her dog", .girl), ("a boy, 10", "Freckles. Carries his baby sister", .boy),
            ("a friend", "a small red robot", .robot), ("a kid", "a girl with braids", .girl),
            ("the teacher", "a tall man with a beard", .man), ("the hero", "a boy who never says a word", .boy),
            ("the baker", "a round woman in white, always with a cat", .woman), ("a dog", "sits on the feet of the old man", .dog),
            ("", "an old lady with a cat", .woman), ("the keeper", "An old man. His cat sleeps on his shoulder", .man),
            ("a kid", "wears her grandmother’s hat", .boy), ("the hero", "", .hero), ("the robot’s owner", "a girl in a hurry", .girl),
        ] {
            var c = Comic(cast: [CastMember(name: "ANA", look: look, role: role)])
            c.fillParts()
            XCTAssertEqual(c.cast[0].player, player, "\(role), \(look)")
        }
        // Whoever comes up later in a description isn't somebody else who could play them.
        var two = Comic(cast: [
            CastMember(name: "EVA", role: "the mother"), CastMember(name: "ANA", look: "an old lady with a cat", role: "the neighbor"),
        ])
        two.fillParts()
        XCTAssertEqual(two.cast.map(\.player), [.woman, .grandma])
    }

    /// A script written by hand has people in it nobody has told the cast about.
    func testWhoeverTalksCanJoin() {
        var c = Comic(
            script:
                "PAGE 1\nPANEL 1: Dad and Rita wait.\nRITA: Well?\nMUM: Soon.\nROBOT: Beep.\nVOICE: Hello?\nPANEL 2: The door.\nUNCLE BOB (off-panel): It’s me!\nCAPTION: Later.\nRITA: Oh.\nDAD: Him.",
            cast: [dad])
        XCTAssertEqual(c.strangers, ["RITA", "MUM", "ROBOT"], "a voice is nobody, and nobody sees Bob")
        c.introduce(c.strangers)
        XCTAssertEqual(c.cast.map(\.name), ["DAD", "RITA", "MUM", "ROBOT"])
        XCTAssertEqual(c.cast.map(\.role), ["the dad", "", "mum", "robot"])
        XCTAssertEqual(c.strangers, [])
        XCTAssertEqual(
            c.cast.map(\.player), [.man, .grandpa, .woman, .robot], "Rita could be anybody, so she waits until the others have their parts")
        c.introduce(["RITA"])
        XCTAssertEqual(c.cast.count, 4)
        // The same photo is the same person.
        XCTAssertEqual(c.seat([.init(asset: "r")]), ["DAD"])
        XCTAssertEqual(c.seat([.init(asset: "r")]), ["DAD"])
        XCTAssertEqual(c.cast.flatMap(\.photos), ["r"])
    }

    func testRenamingReachesEverything() {
        var c = Comic(script: "PAGE 1\nPANEL 1: Dad and his dad look up. Dads!\nDAD: Dad is here.", cast: [dad, mia])
        let id = UUID()
        c.sheet = CastSheet(asset: "s", style: .clear, names: ["MIA", "DAD"])
        c.pages = [
            Page(
                root: .panel(Panel(id: id, note: "Dad waits.")),
                elements: [
                    .balloon(Balloon(kind: .speech, text: "I’m Dad.", center: .zero, speaker: "DAD")),
                    .sticker(Sticker(asset: "x", center: .zero, width: 10, within: id, who: "DAD")),
                ])
        ]
        c.rename("DAD", to: "TOM")
        XCTAssertEqual(c.script, "PAGE 1\nPANEL 1: Tom and his dad look up. Dads!\nTOM: Tom is here.")
        XCTAssertEqual(c.cast.map(\.name), ["TOM", "MIA"])
        XCTAssertEqual(c.sheet?.names, ["MIA", "TOM"])
        XCTAssertEqual(c.pages[0].root.panels[0].note, "Tom waits.")
        XCTAssertEqual(c.pages[0].who(in: id), ["TOM"])
        guard case .balloon(let b) = c.pages[0].elements[0] else { return XCTFail() }
        XCTAssertEqual([b.text, b.speaker], ["I’m Tom.", "TOM"])
    }

    func testPeopleAreRememberedOnThisMac() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("suddenly-people-\(UUID().uuidString)")
        let people = People(folder)
        let store = AssetStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(people.all(), [])
        let a = store.add(TestArt.cutOut(.man, height: 120))!
        let b = store.add(TestArt.cutOut(.girl, height: 120))!
        let c = store.add(TestArt.cutOut(.woman, height: 120))!
        try people.remember([dad], from: store)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "without a photo there is nobody to know again")
        try people.remember([CastMember(name: "DAD", role: "the dad", photos: [a]), CastMember(name: "MIA", photos: [b])], from: store)
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int, 0o700,
            "nobody else on this Mac can look at them")
        // The same photo is the same person, whatever they are called this time. Another Dad is somebody else.
        try people.remember([CastMember(name: "TOM", photos: [c, a]), CastMember(name: "DAD", photos: [b + "x"])].dropLast(), from: store)
        XCTAssertEqual(Set(people.all().map(\.name)), ["TOM", "MIA"])
        let tom = try XCTUnwrap(people.all().first { $0.name == "TOM" })
        XCTAssertEqual(tom.photos, [c, a])
        XCTAssertEqual(tom.role, "the dad")
        let other = AssetStore()
        let again = people.member(tom, into: other)
        XCTAssertEqual(again, CastMember(name: "TOM", role: "the dad", photos: [c, a]))
        XCTAssertNotNil(other.image(a))
        // Forgotten is gone, photos and all.
        try people.forget(tom.id)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["people.json", b])
        try people.forgetEverybody()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testPortraitsAndCovers() throws {
        let store = AssetStore()
        var c = Comic(title: "The Pancake Incident", cast: [dad, mia, dog])
        c.fillParts()
        c.cast[1].photos = [store.add(TestArt.cutOut(.girl, part: 0.4))!]
        for (i, m) in c.cast.enumerated() {
            let p = try XCTUnwrap(c.portrait(of: m.name, CGSize(width: 120, height: 110), card: i, store: store))
            XCTAssertEqual([p.width, p.height], [240, 220])
        }
        XCTAssertNil(c.portrait(of: "NOBODY", CGSize(width: 120, height: 110), store: store))
        XCTAssertEqual(c.cover(CGSize(width: 200, height: 300), usual: .init(.kitchen), tone: "Funny", store: store)?.width, 400)
        c.cast = []
        XCTAssertNotNil(
            c.cover(CGSize(width: 200, height: 300), usual: .init(.home), tone: "", store: store), "an empty cast is no trouble")
        for t in StoryTemplate.all { XCTAssertEqual(t.poster(CGSize(width: 90, height: 120), scale: 1)?.height, 120, t.id) }
    }
}

/// Where everybody stands.
final class StageTests: XCTestCase {
    private let store = AssetStore()
    private let family = [
        CastMember(name: "DAD", role: "the dad", player: .man), CastMember(name: "MIA", role: "the daughter", player: .girl),
        CastMember(name: "BISCUIT", role: "the dog", player: .dog),
    ]

    private func comic(_ script: String, _ cast: [CastMember]? = nil, tone: String = "") -> Comic {
        var c = Comic(script: script, cast: cast ?? family)
        c = c.laidOut(staged: true, tone: tone, store: store)
        return c
    }
    private func who(_ c: Comic, _ page: Int = 0) -> [Set<String>] {
        c.layout(c.pages[page]).panels.map { Set(c.pages[page].who(in: $0.id)) }
    }
    private func figure(_ c: Comic, _ panel: Int, _ name: String, page: Int = 0) throws -> Sticker {
        let p = c.layout(c.pages[page]).panels[panel]
        return try XCTUnwrap(c.pages[page].figures(in: p.id).first { $0.who == name })
    }
    private func room(_ c: Comic, _ panel: Int, page: Int = 0) -> CGRect { PageRenderer.pictureRect(c.layout(c.pages[page]).panels[panel]) }
    private func face(_ s: Sticker) -> CGRect { store.faces(of: s)[0].box }

    func testPeopleStandWhereTheScriptHasThem() {
        let c = comic(
            "PAGE 1\nPANEL 1: The kitchen. Dad and Mia.\nDAD: Hi.\nPANEL 2: Mia looks up.\nDAD (off-panel): Look!\nPANEL 3: An empty plate.\nPANEL 4: Everybody laughs.\nPANEL 5: They run.\nPANEL 6: The mailman waits."
        )
        XCTAssertEqual(who(c), [["DAD", "MIA"], ["MIA"], [], ["DAD", "MIA", "BISCUIT"], ["DAD", "MIA", "BISCUIT"], []])
        for p in c.pages[0].root.panels { XCTAssertTrue(p.picture != nil || p.backdrop != .blank, "nothing behind them") }
        // Without the cast there are notes of what goes where, and nobody.
        let plain = c.laidOut(staged: false, store: store)
        XCTAssertTrue(plain.pages[0].figures.isEmpty)
        XCTAssertEqual(plain.pages[0].root.panels.map(\.note).first, "The kitchen. Dad and Mia.")
        XCTAssertTrue(plain.pages[0].isEmpty)
    }

    /// Every ready-made story, with actors: whoever is there can be seen, nobody is lost outside, and the words keep off their faces.
    func testEveryFaceCanBeSeen() throws {
        for t in StoryTemplate.all {
            var c = Comic(size: t.size, cast: t.cast)
            c.style.look = t.style.look
            c.script = t.script(t.parts(for: t.cast)).text
            c = c.laidOut(staged: true, usual: t.usual, tone: t.tone, store: store)
            var seen = 0
            for (i, page) in c.pages.enumerated() {
                for (k, p) in c.layout(page).panels.enumerated() {
                    let there = page.figures(in: p.id)
                    let r = PageRenderer.pictureRect(p)
                    let at = "\(t.id), page \(i + 1), panel \(k + 1)"
                    let words = page.elements.compactMap { e -> CGRect? in
                        if case .balloon(let b) = e, c.layout(page).home(of: e)?.id == p.id {
                            CGRect(center: b.center, size: BalloonText(b, style: c.style).body)
                        } else {
                            nil
                        }
                    }
                    for (n, s) in there.enumerated() {
                        let f = face(s)
                        seen += 1
                        XCTAssertTrue(r.contains(f.center), "\(at): \(s.who!)’s face is outside")
                        XCTAssertGreaterThan(f.height, r.height * 0.05, "\(at): \(s.who!) is a dot")
                        func share(_ inside: (CGPoint) -> Bool) -> Double {
                            Double(
                                (0..<81).filter {
                                    inside(
                                        CGPoint(
                                            x: f.minX + f.width * (CGFloat($0 % 9) + 0.5) / 9,
                                            y: f.minY + f.height * (CGFloat($0 / 9) + 0.5) / 9))
                                }.count) / 81
                        }
                        XCTAssertLessThan(
                            share { q in there[(n + 1)...].contains { store.covers($0, q) } }, 0.4,
                            "\(at): somebody stands in front of \(s.who!)")
                        XCTAssertLessThan(
                            share { q in words.contains { $0.contains(q) } }, 0.3, "\(at): there are words over \(s.who!)’s face")
                    }
                }
            }
            XCTAssertGreaterThan(seen, 2, t.id)
        }
    }

    func testTheStoryStaysWhereItIsUntilItMovesOn() {
        var c = Comic(cast: family)
        func after(_ script: String) -> Staging.Setting {
            c.script = script
            c = c.laidOut(staged: false, store: store)
            var s = Staging(store, usual: .init(.park))
            s.stage(&c, page: 0)
            return s.now
        }
        XCTAssertEqual(after("PAGE 1\nPANEL 1: Dad stands there."), .init(.park))
        XCTAssertEqual(after("PAGE 1\nPANEL 1: The kitchen, at night.\nPANEL 2: Mia waves."), .init(.kitchen, night: true))
        XCTAssertEqual(
            after("PAGE 1\nPANEL 1: The kitchen, at night.\nPANEL 2: The street.\nPANEL 3: Dad looks up."), .init(.street, night: true),
            "it is still night outside")
        XCTAssertEqual(after("PAGE 1\nPANEL 1: The kitchen, at night.\nPANEL 2: The beach, in the morning."), .init(.beach))
        c.cast = [CastMember(name: "MS PARK", role: "the teacher")]
        XCTAssertEqual(after("PAGE 1\nPANEL 1: The classroom.\nPANEL 2: Ms Park smiles."), .init(.classroom), "Ms Park is no park")
    }

    func testDirections() throws {
        let c = comic(
            "PAGE 1\nPANEL 1: The kitchen. Dad and Mia stand there.\nPANEL 2: Dad stands at the beach.\nDAD: So much sand.\nPANEL 3: Biscuit sleeps."
        )
        let ids = c.layout(c.pages[0]).panels.map(\.id)
        func direct(_ d: Staging.Direction, _ panel: Int = 0) -> Comic {
            var n = c
            n.stage([ids[panel]], d, store: store)
            return n
        }
        // Who, and in what order.
        for (names, way) in [(["MIA", "DAD"], "Mia first"), (["DAD", "MIA"], "Dad first")] {
            XCTAssertEqual(direct(.init(who: names)).pages[0].who(in: ids[0]), names, way)
        }
        XCTAssertEqual(who(direct(.init(who: [])))[0], [])
        var manga = c
        manga.style.rightToLeft = true
        manga.stage([ids[0]], .init(who: ["DAD", "MIA"]), store: store)
        XCTAssertEqual(manga.pages[0].who(in: ids[0]), ["MIA", "DAD"], "whoever speaks first stands on the right")
        // How close.
        let near = try Staging.Shot.allCases.map { face(try figure(direct(.init(who: ["DAD"], shot: $0)), 0, "DAD")).height }
        XCTAssertEqual(near, near.sorted(by: >), "close, medium, full, wide")
        XCTAssertGreaterThan(near[0], near[3] * 2.5)
        // Where, and what stays.
        let space = direct(.init(setting: .init(.space))).pages[0].root.panels
        let dark = direct(.init(setting: .init(.space, night: true))).pages[0].root.panels
        let old = c.pages[0].root.panels
        XCTAssertNotNil(space[0].picture)
        XCTAssertNotEqual(space[0].picture?.asset, old[0].picture?.asset)
        XCTAssertNotEqual(space[0].picture?.asset, dark[0].picture?.asset)
        XCTAssertEqual(Array(space[1...]), Array(old[1...]), "the other panels are left alone")
        let closer = direct(.init(shot: .close, keeps: true))
        XCTAssertEqual(closer.pages[0].root, c.pages[0].root, "what is behind them stays")
        // Room above their heads for something else.
        XCTAssertGreaterThan(
            face(try figure(direct(.init(who: ["DAD"], shot: .medium, air: 0.5)), 0, "DAD")).minY,
            face(try figure(direct(.init(who: ["DAD"], shot: .medium, air: 0.05)), 0, "DAD")).minY + 20)
        // What they say stays with them.
        let moved = direct(.init(who: ["MIA", "DAD"], shot: .full), 1)
        XCTAssertEqual(moved.pages[0].elements.compactMap(\.words), ["So much sand."])
    }

    /// Somebody photographed from the waist up must never hover in the panel with their end showing.
    func testPhotosEndUnderTheBorder() throws {
        let half = store.add(TestArt.cutOut(.man, part: 0.45))!
        let dad = CastMember(name: "DAD", photos: [half])
        XCTAssertTrue(store.extent(half).cutBelow)
        XCTAssertFalse(store.extent(store.add(TestArt.cutOut(.man))!).cutBelow)
        let c = comic(
            "PAGE 1\nPANEL 1: Dad stands there.\nDAD: A long line to make some room for, all the way up there.\nPANEL 2: Dad.\nDAD (shouting): NO!\nPANEL 3: Dad and Mia.\nPANEL 4: Wide shot. Dad.",
            [dad, family[1]])
        for shot in [nil] + Staging.Shot.allCases.map(Optional.some) {
            var n = c
            n.stage(Set(c.pages[0].root.panels.map(\.id)), .init(shot: shot), store: store)
            for k in 0..<4 {
                let s = try figure(n, k, "DAD")
                let end = s.pageRect(store.extent(half).box, of: store.size(half)).maxY
                XCTAssertGreaterThanOrEqual(end, room(n, k).maxY, "\(shot?.rawValue ?? "as written"), panel \(k + 1)")
            }
        }
    }

    func testTailsPointAtWhoeverIsTalking() throws {
        let c = comic(
            "PAGE 1\nPANEL 1: The kitchen. Dad and Mia stand there.\nMIA: Is it done?\nDAD: Nearly.\nPANEL 2: Mia and Biscuit.\nMIA: He ate it."
        )
        var checked = 0
        for case .balloon(let b) in c.pages[0].elements where !b.speaker.isEmpty {
            let k = try XCTUnwrap(c.layout(c.pages[0]).panels.firstIndex { $0.id == c.layout(c.pages[0]).home(of: .balloon(b))?.id })
            let f = store.faces(of: try figure(c, k, b.speaker))[0]
            let tip = try XCTUnwrap(b.tails.first?.tip)
            XCTAssertLessThan(tip.distance(to: f.mouth), max(f.box.height, f.box.width) * 1.3, "“\(b.text)” comes from somewhere else")
            checked += 1
        }
        XCTAssertEqual(checked, 3)
        // Moved, they take their words' tails along.
        var page = c.pages[0]
        var s = try figure(c, 0, "DAD")
        let size = store.size(s.asset)
        let was = page.elements.compactMap { e -> CGPoint? in
            if case .balloon(let b) = e, b.speaker == "DAD" { b.tails.first?.tip } else { nil }
        }
        s.center.x += 30
        s.center.y += 10
        page.move(s, picture: size)
        let now = page.elements.compactMap { e -> CGPoint? in
            if case .balloon(let b) = e, b.speaker == "DAD" { b.tails.first?.tip } else { nil }
        }
        XCTAssertEqual(now[0].x, was[0].x + 30, accuracy: 0.01)
        XCTAssertEqual(now[0].y, was[0].y + 10, accuracy: 0.01)
    }

    func testANewPhotoReachesThePagesAndNothingElse() throws {
        var c = comic(
            "PAGE 1\nPANEL 1: The kitchen. Dad and Mia stand there.\nDAD: Morning.\nPANEL 2: Mia waves.\nPAGE 2\nPANEL 1: Dad, at the beach."
        )
        let before = c
        let was = c.faces
        let photo = store.add(TestArt.cutOut(.grandpa))!
        c.cast[0].photos = [photo]
        let changed = Set(c.faces.filter { was[$0.key] != $0.value }.keys)
        XCTAssertEqual(changed, ["DAD"])
        c.redress(changed, store: store)
        XCTAssertEqual([try figure(c, 0, "DAD").asset, try figure(c, 0, "DAD", page: 1).asset], [photo, photo])
        XCTAssertEqual(try figure(c, 0, "MIA").asset, try figure(before, 0, "MIA").asset)
        XCTAssertEqual(who(c), who(before))
        XCTAssertEqual(c.pages.map(\.root), before.pages.map(\.root), "what is behind them stays")
        XCTAssertEqual(try figure(c, 1, "MIA"), try figure(before, 1, "MIA"))
        XCTAssertEqual(c.pages[0].elements.compactMap(\.words), ["Morning."])
    }

    func testTheSameScriptIsStagedTheSameWay() {
        let script =
            "PAGE 1\nPANEL 1: Dad and Mia.\nDAD: One.\nPANEL 2: Mia.\nMIA: Two!\nPANEL 3: Biscuit and Dad.\nPANEL 4: Dad.\nDAD: Three?"
        func places(_ c: Comic) -> [CGPoint] { c.pages[0].figures.map(\.center) }
        XCTAssertEqual(places(comic(script)), places(comic(script)))
        // One person after another, and never the same size twice in a row.
        let solo = comic("PAGE 1\n" + (1...5).map { "PANEL \($0): Mia.\nMIA: Line \($0)." }.joined(separator: "\n"))
        let sizes = (0..<5).map { k in (try? figure(solo, k, "MIA")).map { face($0).height / room(solo, k).height } ?? 0 }
        for (a, b) in zip(sizes, sizes.dropFirst()) { XCTAssertGreaterThan(abs(a - b), 0.03, "\(sizes)") }
    }

    /// What is around somebody who is cut out says nothing about how light they are.
    func testCutOutsAreInkedByWhatThereIsOfThem() {
        func shade(_ v: CGFloat, clear: Bool) -> CGImage {
            let c = CGContext(
                data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for i in 0..<5 {
                c.setFillColor(gray: v + CGFloat(i) * 0.05, alpha: 1)
                c.fill(clear ? CGRect(x: 70 + i * 12, y: 20, width: 12, height: 160) : CGRect(x: i * 40, y: 0, width: 40, height: 200))
            }
            return c.makeImage()!
        }
        let whole = Levels(shade(0.6, clear: false))
        let cut = Levels(shade(0.6, clear: true))
        XCTAssertEqual(cut.low, whole.low, accuracy: 0.06)
        XCTAssertEqual(cut.high, whole.high, accuracy: 0.06)
        XCTAssertEqual(cut.gamma, whole.gamma, accuracy: 0.2)
    }
}

/// The stories somebody can start from.
final class TemplateTests: XCTestCase {
    func testEveryStoryIsReadyToUse() {
        XCTAssertEqual(Set(StoryTemplate.all.map(\.id)).count, StoryTemplate.all.count)
        for t in StoryTemplate.all {
            let names = t.parts(for: t.cast)
            let s = t.script(names)
            let cast = Set(names)
            XCTAssertEqual(names, t.roles.map(\.name), t.id)
            XCTAssertEqual(s.pages.count, t.pages, t.id)
            XCTAssertTrue(Writer.tones.contains(t.tone), t.id)
            XCTAssertGreaterThanOrEqual(t.roles.count, t.fewest, t.id)
            XCTAssertFalse(s.text.contains { "{}[]|".contains($0) }, "\(t.id): \(s.text)")
            XCTAssertEqual(Script(parsing: s.text).text, s.text, t.id)
            for p in s.pages.flatMap(\.panels) {
                XCTAssertFalse(p.description.isEmpty, t.id)
                XCTAssertLessThanOrEqual(p.lines.count, 3, "\(t.id): \(p.description)")
                for l in p.lines {
                    XCTAssertTrue(l.speaker.isEmpty || cast.contains(l.speaker), "\(t.id): who is \(l.speaker)?")
                    XCTAssertLessThan(l.text.count, 95, l.text)
                }
            }
            let ideas = t.ideas(names)
            XCTAssertGreaterThan(ideas.count, 2, t.id)
            XCTAssertFalse(ideas.joined().contains { "{}".contains($0) }, t.id)
            XCTAssertEqual(StoryTemplate.named(t.id), t)
        }
        XCTAssertNil(StoryTemplate.named("nothing"))
    }

    /// Somebody can always be taken out, as long as there is the fewest it needs. Nothing about them is left in the story.
    func testEveryStoryDoesWithoutSomebody() {
        for t in StoryTemplate.all {
            for bits in 0..<(1 << t.roles.count) {
                let cast = t.cast.enumerated().filter { bits >> $0.offset & 1 == 1 }.map(\.element)
                guard cast.count >= max(1, t.fewest) else { continue }
                let names = t.parts(for: cast)
                let s = t.script(names)
                let gone = Set(t.roles.map(\.name)).subtracting(cast.map(\.name))
                let who = "\(t.id) with \(cast.map(\.name))"
                XCTAssertFalse(s.text.contains { "{}[]|".contains($0) }, who)
                XCTAssertEqual(s.pages.count, t.pages, who)
                for g in gone { XCTAssertFalse(s.text.names(g), "\(who) still talks about \(g):\n\(s.text)") }
                for p in s.pages { XCTAssertGreaterThan(p.panels.count, 1, who) }
                XCTAssertFalse(names.prefix(t.fewest).contains(""), who)
            }
        }
    }

    /// With nobody at all, or everybody, there is a comic to be had on every kind of page.
    func testEveryStoryFitsEveryPage() {
        let store = AssetStore()
        let sizes = PageSize.all.filter { ["Comic book", "Newspaper strip", "Story", "Widescreen"].contains($0.name) }
        XCTAssertEqual(sizes.count, 4)
        for t in StoryTemplate.all {
            for cast in [[], t.cast] where cast.count >= t.fewest {
                let s = t.script(t.parts(for: cast))
                let who = "\(t.id) with \(cast.count)"
                XCTAssertFalse(s.text.contains { "{}[]|".contains($0) }, who)
                XCTAssertEqual(s.pages.count, t.pages, who)
                for size in sizes {
                    var c = Comic(size: size, script: s.text)
                    c.cast = cast
                    c.fillParts()
                    let made = c.laidOut(staged: true, usual: t.usual, tone: t.tone, store: store)
                    XCTAssertEqual(made.pages.count, s.pages.count, "\(who) on \(size.name)")
                    for (page, p) in zip(made.pages, s.pages) {
                        let l = made.layout(page)
                        XCTAssertEqual(l.panels.count, p.panels.count, "\(who) on \(size.name)")
                        XCTAssertFalse(l.panels.contains { $0.bounds.width < 20 || $0.bounds.height < 20 }, "\(who) on \(size.name)")
                        XCTAssertTrue(page.figures.allSatisfy { s in s.who.map { n in cast.contains { $0.name == n } } == true }, who)
                        if !cast.isEmpty { XCTAssertFalse(page.figures.isEmpty, "\(who) on \(size.name)") }
                    }
                }
            }
        }
    }

    func testWhatPeopleSayGetsIntoTheStory() {
        let l = StoryTemplate.lesson
        let names = l.parts(for: l.cast)
        let told = l.script(names, ["topic": "how bees talk", "first": " They dance. "]).text
        XCTAssertTrue(told.hasPrefix("TITLE: How bees talk"), "a title that is all theirs stays the way they wrote it")
        XCTAssertTrue(told.contains("MS PARK: They dance."))
        XCTAssertTrue(told.contains("What comes next goes here."), "what is missing is asked for")
        XCTAssertFalse(told.contains("Remember:"))
        XCTAssertTrue(
            l.script(names).text.contains("Why the sky is blue") || l.script(names).text.contains("Why the Sky Is Blue"),
            "with nothing said, it shows how it is meant")
        XCTAssertEqual(l.told(["topic": "bees", "recap": " "]), "What is it about? bees")
        let b = StoryTemplate.birthday
        XCTAssertFalse(b.script(b.roles.map(\.name)).text.contains("today!"))
        XCTAssertTrue(b.script(b.roles.map(\.name), ["age": "40"]).text.contains("CAPTION: 40 today!"))
        XCTAssertEqual(StoryTemplate.trip.script(["MUM", "LEO", ""]).title, "The Road to the Beach")
        XCTAssertEqual(
            StoryTemplate.bedtime.script(["ZOE", ""], ["where": "the bottom of the sea"]).title, "Zoe Goes to the Bottom of the Sea")
    }

    func testWhoPlaysWhichPart() {
        let t = StoryTemplate.family
        func parts(_ c: CastMember...) -> [String] { t.parts(for: c) }
        XCTAssertEqual(
            parts(.init(name: "REX", role: "a dog"), .init(name: "TOM", role: "a friend"), .init(name: "ANNA", role: "the daughter")),
            ["TOM", "ANNA", "REX"])
        XCTAssertEqual(parts(.init(name: "TOM"), .init(name: "KIM"), .init(name: "JO")), ["TOM", "KIM", ""], "nobody has to play the dog")
        XCTAssertEqual(
            parts(.init(name: "REX", role: "a dog"), .init(name: "TOM")), ["TOM", "REX", ""],
            "but a dog can be the daughter, when it can’t do without one")
    }
}
