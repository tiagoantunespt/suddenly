import Foundation

/// What can go wrong when asking an outside service for something, in words a person can act on.
public enum AIFailure: LocalizedError, Equatable {
    case noKey(String)
    case badKey(String)
    case noCredit(String)
    case busy(String)
    case refused(String)
    case garbled(String)
    case offline(String)
    case server(String, Int, String)
    /// Everybody who runs this model keeps what they are sent, so they didn’t get it.
    case kept(String)

    public var errorDescription: String? {
        switch self {
        case .noKey(let s): "Add your \(s) key in Settings first."
        case .badKey(let s): "\(s) didn't accept the key. Check it in Settings."
        case .noCredit(let s): "Your \(s) account is out of credit, or the key has reached its limit."
        case .busy(let s): "\(s) is busy. Try again in a moment."
        case .refused(let why): "The model declined: \(why)"
        case .garbled(let s): "\(s) sent back something Suddenly couldn't read. Try again, or pick another model in Settings."
        case .offline(let s): "\(s) can't be reached. Check your internet connection."
        case .server(let s, let code, let text): "\(s) answered with error \(code)\(text.isEmpty ? "" : ": \(text)")"
        case .kept(let model):
            "OpenRouter found nobody to run \(model) who promises not to keep your book, so it passed it on to nobody. Pick another model in Settings."
        }
    }
}

/// Posts JSON, waits and retries when asked to, and turns failures into sentences.
struct Wire: Sendable {
    var service: String
    var session: URLSession
    /// Seconds before the first retry. Tests set this to nothing.
    var patience: Double = 1

    func post(_ url: URL, key: String, headers: [String: String] = [:], _ body: [String: Any], timeout: TimeInterval = 120, tries: Int = 3)
        async throws -> Data
    {
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        for attempt in 1... {
            let data: Data
            let response: URLResponse
            do { (data, response) = try await session.data(for: r) } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch is URLError { throw AIFailure.offline(service) }
            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            if (200..<300).contains(code) { return data }
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let error = root?["error"] as? [String: Any]
            let text = error?["message"] as? String ?? root?["error"] as? String ?? root?["detail"] as? String ?? ""
            let source = (error?["metadata"] as? [String: Any])?["limit_source"] as? String
            let mayPass =
                code == 429 || code == 529 || code == 502 || code == 503 || (code == 402 && source == "openrouter_in_flight_budget")
            if mayPass, attempt < tries {
                let asked = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                try await Task.sleep(for: .seconds(min(20, asked ?? patience * pow(2, Double(attempt - 1)))))
                continue
            }
            if service == "Suddenly", !text.isEmpty { throw Cloud.Failure(code: error?["code"] as? String ?? "", message: text) }
            switch code {
            case 401: throw AIFailure.badKey(service)
            case 402: throw AIFailure.noCredit(service)
            case 403:
                throw source == "openrouter_key_limit"
                    ? AIFailure.noCredit(service) : AIFailure.refused(text.isEmpty ? "the request isn't allowed." : text)
            case 429, 529, 503: throw AIFailure.busy(service)
            default: throw AIFailure.server(service, code, String(text.prefix(200)))
            }
        }
        throw AIFailure.busy(service)
    }
}
