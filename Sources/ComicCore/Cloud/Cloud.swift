import Foundation

/// Suddenly on the web: a shelf for finished comics, a page of one's own, and AI for people without a key.
/// Nothing in the app needs it.
public struct Cloud: Sendable {
    /// Set with SERVER=… when the app is built (see scripts/build-app.sh). Without that, a server running on this Mac.
    public static let standard =
        (ProcessInfo.processInfo.environment["SUDDENLY_SERVER"] ?? Bundled.app?.object(forInfoDictionaryKey: "SuddenlyServer") as? String)
        .flatMap(URL.init) ?? URL(string: "http://localhost:5400")!

    /// What the server says went wrong, in its own words.
    public struct Failure: LocalizedError, Equatable {
        public var code: String, message: String
        public init(code: String, message: String) {
            self.code = code
            self.message = message
        }
        public var errorDescription: String? { message }
    }

    public struct Account: Codable, Equatable, Sendable {
        public struct Profile: Codable, Equatable, Sendable { public var handle: String, name: String, url: String }
        public struct Plan: Codable, Equatable, Sendable { public var id: String, name: String, pictures: Int, scripts: Int }
        public struct Allowance: Codable, Equatable, Sendable {
            public var plan: Plan, status: String, renews: String?, pictures_used: Int, scripts_used: Int
            public var picturesLeft: Int { max(0, plan.pictures - pictures_used) }
            public var scriptsLeft: Int { max(0, plan.scripts - scripts_used) }
        }
        /// How many comics others can read, and how many the plan lets them. nil is no limit.
        public struct Sharing: Codable, Equatable, Sendable { public var used: Int, most: Int? }
        public var session: String, email: String, profile: Profile?, allowance: Allowance, drawing: Bool, sharing: Sharing?
        /// Whether one more comic can only be private.
        public var isFull: Bool { sharing.map { s in s.most.map { s.used >= $0 } ?? false } ?? false }
        public var fullWords: String {
            let n = sharing?.most ?? 0
            return "On \(allowance.plan.name), others can read \(n == 1 ? "one of your comics" : "\(n) of your comics")."
        }
    }

    /// A Mac asks to be let in, and someone signed in on the web says yes.
    public struct Pairing: Codable, Sendable {
        public var device_code: String, user_code: String, url: String, interval: Double, expires_in: Double
    }

    public struct Published: Codable, Sendable {
        public var id: UUID, new: Bool, edition: Int, visibility: String, url: String, edit: String
    }

    public var base: URL
    public var token: String?
    var session: URLSession

    public init(base: URL = Cloud.standard, token: String? = nil, session: URLSession = .shared) {
        self.base = base
        self.token = token
        self.session = session
    }

    /// Writes and draws through the account's plan. The server picks the models.
    public var ai: OpenRouter {
        var ai = OpenRouter(
            key: token ?? "", base: base.appendingPathComponent("ai/v1"), textModel: "suddenly", imageModel: "suddenly", session: session)
        ai.wire.service = "Suddenly"
        return ai
    }

    // MARK: Asking

    private struct Trouble: Decodable { var error: Failure }

    private func send(
        _ method: String, _ path: String, query: [URLQueryItem] = [], _ body: Data? = nil, type: String = "application/json", tries: Int = 1
    ) async throws -> Data {
        let place = base.appendingPathComponent(path)
        var r = URLRequest(url: query.isEmpty ? place : place.appending(queryItems: query), timeoutInterval: 120)
        r.httpMethod = method
        r.httpBody = body
        r.setValue(type, forHTTPHeaderField: "Content-Type")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        for attempt in 1... {
            let last = attempt >= tries
            let data: Data
            let response: URLResponse
            do { (data, response) = try await session.data(for: r) } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch {
                if last { throw Failure(code: "offline", message: "Suddenly on the web can't be reached. Check your internet connection.") }
                try await Task.sleep(for: .seconds(Double(attempt)))
                continue
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return data }
            if status >= 500, !last {
                try await Task.sleep(for: .seconds(Double(attempt)))
                continue
            }
            throw (try? JSONDecoder().decode(Trouble.self, from: data))?.error
                ?? Failure(code: "broken", message: "Suddenly on the web answered with error \(status). Try again in a moment.")
        }
        throw CancellationError()
    }

    private func ask<T: Decodable>(_ method: String, _ path: String, _ body: some Encodable, tries: Int = 1) async throws -> T {
        try Self.read(await send(method, path, JSONEncoder().encode(body), tries: tries))
    }

    private static func read<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw Failure(
                code: "garbled",
                message: "Suddenly on the web sent something this version doesn't understand. Update Suddenly and try again.")
        }
    }

    // MARK: Connecting

    public func pair(as name: String) async throws -> Pairing { try await ask("POST", "api/device", ["name": name]) }

    /// The token, once somebody has said yes. nil while they haven't.
    public func collect(_ p: Pairing) async throws -> String? {
        struct Answer: Decodable { var token: String? }
        let a: Answer = try await ask("POST", "api/device/token", ["device_code": p.device_code])
        return a.token
    }

    public func account() async throws -> Account { try Self.read(await send("GET", "api/me", tries: 2)) }

    /// Makes this Mac's token worthless.
    public func disconnect() async throws { _ = try await send("DELETE", "api/sessions/\(account().session)") }

    // MARK: Publishing

    /// A book as it stands on the shelf.
    public struct Shelved: Codable, Equatable, Sendable { public var id: UUID, title: String, edition: Int, visibility: String }

    /// nil once it has been taken off the shelf.
    public func book(_ id: UUID) async throws -> Shelved? {
        let found: [Shelved] = try Self.read(
            await send(
                "GET", "rest/books",
                query: [
                    .init(name: "id", value: "eq.\(id.uuidString.lowercased())"),
                    .init(name: "select", value: "id,title,edition,visibility"),
                ], tries: 2))
        return found.first
    }

    /// Sends what the server doesn't have yet, then puts the book on its shelf. Until then readers see the old edition.
    public func publish(_ edition: Edition, visibility: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws
        -> Published
    {
        struct Begun: Decodable { var id: UUID, missing: [String] }
        let begun: Begun = try await ask("POST", "api/editions", edition.manifest, tries: 3)
        var waiting = begun.missing[...]
        var sent = 0
        try await withThrowingTaskGroup(of: Void.self) { group in
            func next() {
                guard let hash = waiting.popFirst() else { return }
                group.addTask {
                    _ = try await send("PUT", "api/files/\(hash)", edition.data(hash), type: "application/octet-stream", tries: 4)
                }
            }
            for _ in 0..<4 { next() }
            while try await group.next() != nil {
                sent += 1
                progress(Double(sent) / Double(begun.missing.count))
                next()
            }
        }
        return try await ask("POST", "api/editions/\(begun.id.uuidString.lowercased())/publish", ["visibility": visibility], tries: 3)
    }
}

extension Cloud.Failure: Decodable {}

extension Cloud {
    /// Publishes a comic on disk and notes in it which book it became. A comic that is on the shelf already gets a new edition, unless it is to be a book of its own.
    public func publish(
        _ url: URL, visibility: String, asNew: Bool = false, by who: String, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> Published {
        let file = try ComicFile.read(url)
        let me = try await account()
        let owner = me.profile?.handle ?? ""
        let before = asNew ? nil : file.publication.flatMap { $0.isHere(base, owner) ? $0.book : nil }
        // Before the pages are drawn and sent, when we know already.
        if before == nil, visibility != "private", me.isFull {
            throw Failure(
                code: "too_many",
                message: me.fullWords
                    + " Publish this one as private, make another one private, or move to a bigger plan at \(base.absoluteString)/app/plan."
            )
        }
        let edition = try await Task.detached(priority: .userInitiated) {
            try Edition(file.comic, store: file.store, book: before) { progress($0 / 2) }
        }.value
        let book = try await publish(edition, visibility: visibility) { progress(0.5 + $0 / 2) }
        try ComicFile.edit(url, by: who, "Publish") {
            $0.publication = Publication(server: base.absoluteString, owner: owner, book: book.id, url: book.url)
        }
        return book
    }
}

/// Which account this Mac is connected to. The app, the command line and agents share it, so it is a file only this
/// person can read rather than a keychain item, which would ask for a password every time another program needed it.
/// The token can be taken back at any time in the account's settings on the web.
public struct Connection: Codable, Equatable, Sendable {
    public var server: URL
    public var token: String
    public var account: Cloud.Account?

    public init(server: URL, token: String, account: Cloud.Account? = nil) {
        self.server = server
        self.token = token
        self.account = account
    }

    public var cloud: Cloud { Cloud(base: server, token: token) }

    public static var file: URL {
        if let path = ProcessInfo.processInfo.environment["SUDDENLY_ACCOUNT"] { return URL(fileURLWithPath: path) }
        return URL.applicationSupportDirectory.appendingPathComponent("Suddenly/account.json")
    }

    public static func load() -> Connection? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Connection.self, from: $0) }
    }

    public func save() throws {
        let file = Self.file
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self)
        let draft = file.deletingLastPathComponent().appendingPathComponent(".account-\(UUID().uuidString)")
        // Closed to others from its first byte.
        guard fm.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        _ = try fm.replaceItemAt(file, withItemAt: draft)
    }

    public static func forget() { try? FileManager.default.removeItem(at: file) }
}

/// Which book on the web a comic was published as, so publishing it again makes a new edition of that one.
public struct Publication: Codable, Equatable, Sendable {
    public var server: String
    public var owner: String
    public var book: UUID
    public var url: String
    public init(server: String, owner: String, book: UUID, url: String) {
        self.server = server
        self.owner = owner
        self.book = book
        self.url = url
    }
    /// Whether this is a book of the person who is connected now.
    public func isHere(_ base: URL, _ handle: String) -> Bool { server == base.absoluteString && owner == handle }
}
