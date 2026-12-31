import Foundation

/// Writes and draws through OpenRouter, or anything else that speaks the same language, such as a model running on this Mac.
public struct OpenRouter: Sendable {
    public static let standard = URL(string: "https://openrouter.ai/api/v1")!
    public static let textModels = ["anthropic/claude-sonnet-5.6", "anthropic/claude-haiku-5.5"]
    public static let imageModels = [
        "google/gemini-nano-banana-2.1", "google/gemini-nano-banana-3", "openai/gpt-image-2.6-flare", "black-forest-labs/flux-3-image",
        "bytedance-seed/seedream-5-0-flash",
    ]

    public var key: String
    public var base: URL
    public var textModel: String
    public var imageModel: String
    var wire: Wire

    public init(
        key: String, base: URL = OpenRouter.standard, textModel: String = OpenRouter.textModels[0],
        imageModel: String = OpenRouter.imageModels[0], session: URLSession = .shared, patience: Double = 1
    ) {
        self.key = key
        self.base = base
        self.textModel = textModel
        self.imageModel = imageModel
        wire = Wire(service: base.host == "openrouter.ai" ? "OpenRouter" : "The AI server", session: session, patience: patience)
    }

    private func checkKey() throws { if key.isEmpty && base.host == "openrouter.ai" { throw AIFailure.noKey("OpenRouter") } }

    /// Asks for an answer in the shape of `schema`.
    func structured(system: String, user: String, name: String, schema: [String: Any]) async throws -> Data {
        try checkKey()
        var body: [String: Any] = [
            "model": textModel,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            "response_format": ["type": "json_schema", "json_schema": ["name": name, "strict": true, "schema": schema] as [String: Any]],
        ]
        if base.host == "openrouter.ai" { body["provider"] = ["require_parameters": true] }
        let data = try await wire.post(base.appendingPathComponent("chat/completions"), key: key, body, timeout: 240)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let message = ((root["choices"] as? [[String: Any]])?.first)?["message"] as? [String: Any]
        else { throw AIFailure.garbled(wire.service) }
        if let no = message["refusal"] as? String, !no.isEmpty { throw AIFailure.refused(no) }
        guard var text = message["content"] as? String else { throw AIFailure.garbled(wire.service) }
        // Some models wrap JSON in a code fence whatever they are told.
        if let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b { text = String(text[a...b]) }
        return Data(text.utf8)
    }

    public struct Drawing: Sendable {
        public var data: Data
        public var cost: Double?
    }

    static let ratios: [(String, Double)] = [
        ("9:16", 9 / 16), ("2:3", 2 / 3), ("3:4", 3 / 4), ("4:5", 4 / 5), ("1:1", 1), ("5:4", 5 / 4), ("4:3", 4 / 3), ("3:2", 3 / 2),
        ("16:9", 16 / 9), ("21:9", 21 / 9),
    ]
    static func ratio(nearest aspect: Double) -> String { ratios.min { abs(log($0.1 / aspect)) < abs(log($1.1 / aspect)) }!.0 }

    /// Draws one picture. `references` are JPEGs the drawing should stay consistent with.
    public func draw(_ prompt: String, aspect: Double, references: [Data] = []) async throws -> Drawing {
        try checkKey()
        var body: [String: Any] = ["model": imageModel, "prompt": prompt, "aspect_ratio": Self.ratio(nearest: aspect), "n": 1]
        if !references.isEmpty {
            body["input_references"] = references.map {
                ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\($0.base64EncodedString())"]] as [String: Any]
            }
        }
        let data = try await wire.post(base.appendingPathComponent("images"), key: key, body, timeout: 300)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let first = (root["data"] as? [[String: Any]])?.first,
            let text = first["b64_json"] as? String, let image = Data(base64Encoded: text)
        else { throw AIFailure.garbled(wire.service) }
        return Drawing(data: image, cost: (root["usage"] as? [String: Any])?["cost"] as? Double)
    }
}
