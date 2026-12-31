import Foundation

/// Lets an agent make comics: Claude, Codex, or anything else that speaks the Model Context Protocol.
///
/// One JSON message comes in per line, one goes out per line. Clients from before July 2026 open with `initialize`.
/// Newer ones name the protocol version in every request instead, and may ask `server/discover` first. Both work.
public final class AgentServer: @unchecked Sendable {
    static let current = "2026-07-28"
    static let older = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    let bench: Bench
    private let send: @Sendable (Data) -> Void
    private let lock = NSLock()
    private var running: [String: Task<Void, Never>] = [:]

    public init(send: @escaping @Sendable (Data) -> Void) {
        self.send = send
        bench = Bench()
    }

    /// Answers whoever started this program until they hang up.
    public static func run() -> Never {
        LetteringFonts.register()
        let out = NSLock()
        // A client that goes away must not take the program down in the middle of writing a comic. The older `write(_:)` would.
        let server = AgentServer { data in
            out.lock()
            defer { out.unlock() }
            try? FileHandle.standardOutput.write(contentsOf: data + Data("\n".utf8))
        }
        signal(SIGPIPE, SIG_IGN)
        // On a thread of its own: tools may need the main one.
        Thread.detachNewThread {
            while let line = readLine() { server.receive(line) }
            server.finish()
            exit(0)
        }
        RunLoop.main.run()
        exit(0)
    }

    /// Gives what is still running a moment to end properly.
    private func finish() {
        let left = lock.withLock { Array(running.values) }
        let done = DispatchSemaphore(value: 0)
        Task {
            for t in left { await t.value }
            done.signal()
        }
        if done.wait(timeout: .now() + 3) == .timedOut { left.forEach { $0.cancel() } }
    }

    // MARK: Messages

    public func receive(_ line: String) {
        guard !line.allSatisfy(\.isWhitespace) else { return }
        guard let root = try? JSONSerialization.jsonObject(with: Data(line.utf8)) else {
            return refuse(NSNull(), -32700, "That isn't JSON.")
        }
        // One old version of the protocol could send several at once.
        for m in root as? [[String: Any]] ?? [root as? [String: Any] ?? [:]] { handle(m) }
    }

    private func post(_ message: [String: Any]) {
        if let data = try? JSONSerialization.data(
            withJSONObject: message.merging(["jsonrpc": "2.0"]) { a, _ in a }, options: [.sortedKeys, .withoutEscapingSlashes])
        {
            send(data)
        }
    }
    private func refuse(_ id: Any, _ code: Int, _ text: String, _ data: Any? = nil) {
        var error: [String: Any] = ["code": code, "message": text]
        if let data { error["data"] = data }
        post(["id": id, "error": error])
    }

    static let me: [String: Any] = [
        "name": "suddenly", "title": "Suddenly",
        "version": (Bundled.app?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0",
    ]

    private func handle(_ m: [String: Any]) {
        guard let method = m["method"] as? String else {
            if m["id"] == nil { refuse(NSNull(), -32600, "That isn't a request.") }
            return
        }
        let params = m["params"] as? [String: Any] ?? [:]
        let meta = params["_meta"] as? [String: Any] ?? [:]
        let version = meta["io.modelcontextprotocol/protocolVersion"] as? String
        guard let id = m["id"], !(id is NSNull) else {
            if method == "notifications/cancelled", let r = params["requestId"] {
                lock.withLock { running.removeValue(forKey: Self.key(r)) }?.cancel()
            }
            return
        }
        if let version, version != Self.current, !Self.older.contains(version) {
            return refuse(id, -32022, "Unsupported protocol version", ["supported": [Self.current] + Self.older, "requested": version])
        }
        let isNew = version == Self.current
        func answer(_ result: [String: Any], keeps: Bool = false) {
            var r = result
            if isNew {
                r["resultType"] = "complete"
                r["_meta"] = ["io.modelcontextprotocol/serverInfo": Self.me]
                if keeps {
                    r["ttlMs"] = 3_600_000
                    r["cacheScope"] = "public"
                }
            }
            post(["id": id, "result": r])
        }
        if let client = (meta["io.modelcontextprotocol/clientInfo"] ?? params["clientInfo"]) as? [String: Any] { bench.meet(client) }

        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            answer([
                "protocolVersion": Self.older.contains(asked) ? asked : Self.older[0], "capabilities": ["tools": [:] as [String: Any]],
                "serverInfo": Self.me, "instructions": Tools.advice,
            ])
        case "server/discover":
            answer(
                ["supportedVersions": [Self.current], "capabilities": ["tools": [:] as [String: Any]], "instructions": Tools.advice],
                keeps: true)
        case "ping": answer([:])
        case "tools/list": answer(["tools": Tools.all.map(\.listing)], keeps: true)
        case "tools/call":
            guard let tool = Tools.all.first(where: { $0.name == params["name"] as? String }) else {
                return refuse(id, -32602, "Unknown tool: \(params["name"] as? String ?? "none given")")
            }
            let input = tool.tidied(params["arguments"] as? [String: Any] ?? [:])
            let token = meta["progressToken"]
            let key = Self.key(id)
            let report: @Sendable (Double, String) -> Void = { [weak self] done, what in
                if let token {
                    self?.post([
                        "method": "notifications/progress",
                        "params": ["progressToken": token, "progress": done, "total": 1, "message": what] as [String: Any],
                    ])
                }
            }
            // Held until the task is on the list, so a quick one can't try to leave it first.
            lock.lock()
            defer { lock.unlock() }
            running[key] = Task.detached(priority: .userInitiated) { [self] in
                var result: [String: Any]
                do { result = ["content": try await tool.run(bench, input, report).map(\.json), "isError": false] } catch {
                    result = ["content": [Content.text(Self.explain(error)).json], "isError": true]
                }
                // Nobody wants to hear about a request they took back.
                if lock.withLock({ running.removeValue(forKey: key) }) != nil, !Task.isCancelled { answer(result) }
            }
        default: refuse(id, -32601, "Unknown method: \(method)")
        }
    }

    private static func key(_ id: Any) -> String { id is String ? "s\(id)" : "n\(id)" }

    /// Says what was wrong in a way that lets an agent put it right.
    static func explain(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return error.localizedDescription }
        func path(_ c: DecodingError.Context, _ last: String? = nil) -> String {
            let keys = c.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" } + (last.map { [".\($0)"] } ?? [])
            return String(keys.joined().drop { $0 == "." })
        }
        switch e {
        case .keyNotFound(let k, let c): return "“\(path(c, k.stringValue))” is missing."
        case .typeMismatch(let t, let c):
            return
                "“\(path(c))” should be \(t == String.self ? "text" : t == Bool.self ? "true or false" : t == Double.self || t == Int.self ? "a number" : "\(t)")."
        case .valueNotFound(_, let c): return "“\(path(c))” can't be empty."
        case .dataCorrupted(let c):
            return c.codingPath.isEmpty ? "The arguments couldn't be read." : "“\(path(c))” isn't one of the values it can have."
        @unknown default: return "The arguments couldn't be read."
        }
    }
}

/// What a tool gives back.
enum Content {
    case text(String)
    case picture(Data)
    var json: [String: Any] {
        switch self {
        case .text(let t): ["type": "text", "text": t]
        case .picture(let d): ["type": "image", "data": d.base64EncodedString(), "mimeType": "image/jpeg"]
        }
    }
}

/// One thing an agent can do.
struct Tool: Sendable {
    typealias Report = @Sendable (Double, String) -> Void
    var name: String
    var listing: [String: Any] {
        [
            "name": name, "title": title, "description": about, "inputSchema": input,
            "annotations": [
                "title": title, "readOnlyHint": hints.contains(.looks), "destructiveHint": hints.contains(.removes),
                "idempotentHint": hints.contains(.looks), "openWorldHint": hints.contains(.leaves),
            ] as [String: Any],
        ]
    }
    var run: @Sendable (Bench, [String: Any], @escaping Report) async throws -> [Content]
    let about: String
    private var title: String, hints: Set<Hint>
    nonisolated(unsafe) private var input: [String: Any]

    /// Only looks; can take something away; reaches outside this Mac.
    enum Hint { case looks, removes, leaves }

    init<I: Decodable>(
        _ name: String, _ title: String, _ about: String, _ hints: Set<Hint> = [], _ fields: [Field],
        _ body: @escaping @Sendable (Bench, I, @escaping Report) async throws -> [Content]
    ) {
        self.name = name
        self.title = title
        self.about = about
        self.hints = hints
        input = Field.object(fields)
        run = { bench, raw, report in
            try await body(bench, JSONDecoder().decode(I.self, from: JSONSerialization.data(withJSONObject: raw)), report)
        }
    }

    /// Some agents send lists and objects as text with JSON in it.
    func tidied(_ raw: [String: Any]) -> [String: Any] {
        let known = input["properties"] as? [String: [String: Any]] ?? [:]
        return raw.reduce(into: [:]) { out, item in
            if let s = item.value as? String, let type = known[item.key]?["type"] as? String, type == "array" || type == "object",
                let real = try? JSONSerialization.jsonObject(with: Data(s.utf8))
            {
                out[item.key] = real
            } else {
                out[item.key] = item.value
            }
        }
    }
}

/// Describes an argument in JSON Schema.
struct Field {
    var name: String, schema: [String: Any], must = false

    static func object(_ fields: [Field]) -> [String: Any] {
        var s: [String: Any] = [
            "type": "object", "properties": Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.schema) }),
            "additionalProperties": false,
        ]
        let must = fields.filter(\.must).map(\.name)
        if !must.isEmpty { s["required"] = must }
        return s
    }
    private static func make(_ name: String, _ about: String, _ schema: [String: Any]) -> Field {
        Field(name: name, schema: about.isEmpty ? schema : schema.merging(["description": about]) { a, _ in a })
    }

    static func text(_ name: String, _ about: String = "") -> Field { make(name, about, ["type": "string"]) }
    static func whole(_ name: String, _ about: String = "") -> Field { make(name, about, ["type": "integer", "minimum": 1]) }
    /// Counted from 1 through the story. The cover is 0 and the back cover -1.
    static func page(_ name: String = "page", _ about: String = "") -> Field { make(name, about, ["type": "integer", "minimum": -1]) }
    static func pages(_ name: String, _ about: String) -> Field {
        make(name, about, ["type": "array", "items": ["type": "integer", "minimum": -1] as [String: Any]])
    }
    static func number(_ name: String, _ about: String = "", _ range: ClosedRange<Double>? = nil) -> Field {
        make(
            name, about,
            ["type": "number"].merging(range.map { ["minimum": $0.lowerBound, "maximum": $0.upperBound] } ?? [:]) { a, _ in a })
    }
    static func yes(_ name: String, _ about: String = "") -> Field { make(name, about, ["type": "boolean"]) }
    static func pick(_ name: String, _ about: String, _ from: [String]) -> Field { make(name, about, ["type": "string", "enum": from]) }
    static func wholes(_ name: String, _ about: String) -> Field {
        make(name, about, ["type": "array", "items": ["type": "integer", "minimum": 1] as [String: Any]])
    }
    static func texts(_ name: String, _ about: String) -> Field { make(name, about, ["type": "array", "items": ["type": "string"]]) }
    static func rows(_ name: String, _ about: String) -> Field {
        make(name, about, ["type": "array", "items": ["type": "array", "items": ["type": "number"], "minItems": 1] as [String: Any]])
    }
    static func numbers(_ name: String, _ about: String) -> Field { make(name, about, ["type": "array", "items": ["type": "number"]]) }
    static func list(_ name: String, _ about: String, _ of: [Field]) -> Field { make(name, about, ["type": "array", "items": object(of)]) }
    static func thing(_ name: String, _ about: String, _ of: [Field]) -> Field { make(name, about, object(of)) }
    var needed: Field {
        var f = self
        f.must = true
        return f
    }
}
