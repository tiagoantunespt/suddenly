import CoreGraphics
import Foundation

/// Small judgments about a comic, made by TypeSafe's Jev: how a line is said, what a noise looks like, who is who in a picture.
/// Every answer is one of a fixed set, so nothing it says can end up on the page by itself.
public struct Director: Sendable {
    public static let standard = URL(string: "https://api.typesafe.ai")!

    public var key: String
    public var base: URL
    public var model: String
    var wire: Wire

    public init(
        key: String, base: URL = Director.standard, model: String = "jev-latest", session: URLSession = .shared, patience: Double = 1
    ) {
        self.key = key
        self.base = base
        self.model = model
        wire = Wire(service: "TypeSafe", session: session, patience: patience)
    }

    struct Answer: Decodable {
        struct Box: Decodable { var top: Double, bottom: Double, left: Double, right: Double }
        var choice: String?, confidence: Double?, probabilities: [String: Double]?, noul: Double?, box: Box?
    }

    private func ask(_ state: Any, _ questions: [String: Any], pictures: [String: Data] = [:]) async throws -> [String: Answer] {
        guard !key.isEmpty else { throw AIFailure.noKey("TypeSafe") }
        guard !questions.isEmpty else { return [:] }
        var body: [String: Any] = ["model": model, "state": state, "questions": questions]
        var headers: [String: String] = [:]
        if !pictures.isEmpty {
            body["assets"] = pictures.mapValues { ["type": "image", "format": "jpg", "data_base64": $0.base64EncodedString()] }
            headers["TypeSafe-Danger-Zone-Images"] = "true"
        }
        let data = try await wire.post(base.appendingPathComponent("v1/systemone"), key: key, headers: headers, body, timeout: 40)
        struct Reply: Decodable { var answers: [String: Answer] }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data) else { throw AIFailure.garbled(wire.service) }
        return r.answers
    }

    static let deliveries: [String: String] = [
        "speech": "Said out loud at an ordinary volume, including questions, jokes and mild surprise",
        "shout": "Yelled, screamed or called out: panic, fury, a warning, a voice raised to be heard",
        "whisper": "Said very quietly so others won't hear, or mumbled, or fading",
        "thought": "Not said out loud: the character is thinking it to themselves",
        "electric": "Coming out of a machine: a radio, phone, loudspeaker, robot or computer",
    ]
    static let kinds: [String: Balloon.Kind] = [
        "speech": .speech, "shout": .shout, "whisper": .whisper, "thought": .thought, "electric": .electric,
    ]

    /// Decides how each line is delivered, leaving alone whatever the writer spelled out.
    public func deliveries(for script: Script, sure: Double = 0.55) async throws -> Script {
        var script = script
        var state: [[String: Any]] = []
        var questions: [String: Any] = [:]
        var places: [String: (Int, Int, Int)] = [:]
        for (i, page) in script.pages.enumerated() {
            for (j, panel) in page.panels.enumerated() {
                guard panel.lines.contains(where: { !$0.isExplicit }) else { continue }
                let at = state.count
                state.append(["scene": panel.description, "lines": panel.lines.map { ["speaker": $0.speaker, "text": $0.text] }])
                for (k, line) in panel.lines.enumerated() where !line.isExplicit && !line.speaker.isEmpty {
                    let id = "p\(at)l\(k)"
                    places[id] = (i, j, k)
                    questions[id] = [
                        "type": "choice",
                        "instructions":
                            "In the comic panel `panels[\(at)]`, how is the line `panels[\(at)].lines[\(k)].text` delivered by its speaker?",
                        "criteria": Self.deliveries,
                    ]
                }
            }
        }
        guard !questions.isEmpty else { return script }
        for (id, a) in try await ask(["panels": state], questions) {
            guard let (i, j, k) = places[id], let name = a.choice, let kind = Self.kinds[name], (a.confidence ?? 0) >= sure else {
                continue
            }
            script.pages[i].panels[j].lines[k].kind = .balloon(kind)
        }
        return script
    }

    /// Finds the faces of named characters in a picture. For drawings and crowds, where the Mac's own face finder can't tell who is who.
    public func faces(of people: [CastMember], in picture: Data, sure: Double = 0.35) async throws -> [SceneInfo.Face] {
        guard !people.isEmpty else { return [] }
        let photo = "panel-\(UUID().uuidString.prefix(8))"
        var questions: [String: Any] = [:]
        for (i, c) in people.enumerated() {
            let who = c.look.isEmpty ? "the character \(c.name)" : "the character \(c.name) (\(c.look))"
            questions["seen\(i)"] = ["type": "noul", "instructions": "Is the face or head of \(who) visible in `photo`?"]
            questions["face\(i)"] = ["type": "box", "instructions": "the face of \(who) in `photo`"]
        }
        let answers = try await ask(["photo": photo], questions, pictures: [photo: picture])
        return people.enumerated().compactMap { i, c in
            guard let b = answers["face\(i)"]?.box, (answers["face\(i)"]?.confidence ?? 0) >= sure, (answers["seen\(i)"]?.noul ?? 1) >= 0.5,
                b.right > b.left, b.bottom > b.top
            else { return nil }
            let r = CGRect(x: b.left, y: b.top, width: b.right - b.left, height: b.bottom - b.top)
            return SceneInfo.Face(box: r, mouth: CGPoint(x: r.midX, y: r.minY + r.height * 0.74), name: c.name)
        }
    }

    /// Pairs pictures with the panels they show best. Returns, for each panel, the picture to use.
    public func match(_ pictures: [Data], to panels: [String]) async throws -> [Int?] {
        guard !pictures.isEmpty, !panels.isEmpty else { return Array(repeating: nil, count: panels.count) }
        var state: [String: Any] = [:]
        var assets: [String: Data] = [:]
        var questions: [String: Any] = [:]
        for (i, p) in pictures.enumerated() {
            let name = "picture-\(i)-\(UUID().uuidString.prefix(6))"
            state["picture\(i)"] = name
            assets[name] = p
            var criteria: [String: String] = [:]
            for (k, d) in panels.enumerated() { criteria["panel\(k)"] = d.isEmpty ? "A panel with no description" : d }
            questions["m\(i)"] = [
                "type": "choice", "instructions": "Which comic panel would `picture\(i)` illustrate best?", "criteria": criteria,
            ]
        }
        let answers = try await ask(state, questions, pictures: assets)
        let scores = pictures.indices.map { i in
            panels.indices.map { k in answers["m\(i)"]?.probabilities?["panel\(k)"] ?? (answers["m\(i)"]?.choice == "panel\(k)" ? 1 : 0) }
        }
        return Self.assign(scores, panels: panels.count)
    }

    /// Takes the surest pairings first; leftovers fill the gaps in order.
    static func assign(_ scores: [[Double]], panels: Int) -> [Int?] {
        var out = [Int?](repeating: nil, count: panels)
        var used = Set<Int>()
        let all = scores.indices.flatMap { i in (0..<panels).map { (i, $0, scores[i][$0]) } }.sorted { $0.2 > $1.2 }
        for (i, k, s) in all where s > 0 && out[k] == nil && !used.contains(i) {
            out[k] = i
            used.insert(i)
        }
        var rest = scores.indices.filter { !used.contains($0) }[...]
        for k in out.indices where out[k] == nil { out[k] = rest.popFirst() }
        return out
    }
}
