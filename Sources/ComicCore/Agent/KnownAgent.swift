import AppKit

/// Agents people have, and how each of them is told about Suddenly. Only ever at the press of a button.
public enum KnownAgent: String, CaseIterable, Identifiable, Sendable {
    case claude
    case claudeCode = "claude-code"
    case codex, cursor
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        }
    }
    /// What it takes before it knows.
    public var after: String {
        switch self {
        case .claude: "Suddenly is in Claude now. Ask it for a comic."
        case .claudeCode: "Start claude in a terminal and ask it for a comic."
        case .codex: "Start Codex again and ask it for a comic."
        case .cursor: "Cursor lists it in its settings, under MCP."
        }
    }

    /// Opens the agent with a request filled in, where it has an address for that. The person still sends it.
    public func link(asking request: String) -> URL? {
        address(asking: request).flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) == nil ? nil : $0 }
    }

    func address(asking request: String) -> URL? {
        var u = URLComponents()
        switch self {
        case .claude:
            u.scheme = "claude"
            u.host = "claude.ai"
            u.path = "/new"
        case .claudeCode:
            u.scheme = "claude-cli"
            u.host = "open"
        case .codex, .cursor: return nil
        }
        u.queryItems = [URLQueryItem(name: "q", value: String(request.prefix(4500)))]
        // A plus sign means a space to some readers of addresses.
        u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return u.url
    }
}

/// Reads and changes the agents' own settings. Whatever else is in them stays as it was.
public struct AgentSetup: Sendable {
    public var home: URL
    /// The helper inside the app, which speaks to agents.
    public var helper: URL
    /// How Claude gets to see its add-on.
    var show: @Sendable (URL) async throws -> Void

    public init(home: URL, helper: URL, show: (@Sendable (URL) async throws -> Void)? = nil) {
        self.home = home
        self.helper = helper
        self.show = show ?? AddOn.open
    }

    public static let standard: AgentSetup = {
        var home = FileManager.default.homeDirectoryForCurrentUser
        #if DEBUG
        // Rehearsals have a home of their own.
        var show: (@Sendable (URL) async throws -> Void)?
        if let path = ProcessInfo.processInfo.environment["SUDDENLY_HOME"] {
            home = URL(fileURLWithPath: path)
            show = {
                try await Task.sleep(for: .milliseconds(300))
                try AddOn.unpack($0, into: URL(fileURLWithPath: path).appendingPathComponent("Library/Application Support/Claude"))
            }
        }
        #else
        let show: (@Sendable (URL) async throws -> Void)? = nil
        #endif
        return AgentSetup(
            home: home,
            helper: (Bundled.app?.bundleURL ?? URL(fileURLWithPath: "/Applications/Suddenly.app")).appendingPathComponent(
                "Contents/Helpers/suddenly"), show: show)
    }()

    public enum Failure: LocalizedError, Equatable {
        case moveFirst
        case unreadable(String)
        case notFound, noClaude, staysInClaude
        case said(String)
        public var errorDescription: String? {
            switch self {
            case .moveFirst:
                "Move Suddenly to your Applications folder and open it from there first. Agents have to find it in the same place every time."
            case .unreadable(let file):
                "\(file) has something in it Suddenly can’t read, so it was left alone. Add the lines below by hand."
            case .notFound: "The claude command wasn’t found. Run the line below in a terminal."
            case .noClaude: "Claude isn’t on this Mac. It is at claude.ai/download."
            case .staysInClaude: "Claude looks after this itself: in Claude, open Settings, then Extensions, and take Suddenly out."
            case .said(let text): text
            }
        }
    }

    /// Where each Claude keeps its things. Some people have one for work and one of their own.
    private var claudes: [URL] {
        let support = home.appendingPathComponent("Library/Application Support")
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: support.path)) ?? []).filter {
            $0 == "Claude"
                || $0.hasPrefix("Claude-") && fm.fileExists(atPath: support.appendingPathComponent("\($0)/Claude Extensions").path)
        }.sorted().map { support.appendingPathComponent($0) }
    }
    private func config(_ claude: URL) -> URL { claude.appendingPathComponent("claude_desktop_config.json") }
    /// In its settings, the way it was done before there was an add-on, or by hand.
    private func isListed(in file: URL) -> Bool {
        let all = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return ((all?["mcpServers"] as? [String: Any])?["suddenly"] as? [String: Any])?["command"] as? String == helper.path
    }

    /// How many of the Claudes on this Mac have Suddenly.
    public var reach: (with: Int, of: Int) {
        let all = claudes
        return (all.filter { AddOn.isIn($0, helper: helper) || isListed(in: config($0)) }.count, all.count)
    }

    /// Takes the old entry out of a Claude that has the add-on, or it would have every tool twice.
    public func settle() {
        for c in claudes where AddOn.isIn(c, helper: helper) && isListed(in: config(c)) { try? change(config(c)) { $0["suddenly"] = nil } }
    }

    private func file(_ a: KnownAgent) -> URL {
        switch a {
        case .claude: config(home.appendingPathComponent("Library/Application Support/Claude"))
        case .claudeCode: home.appendingPathComponent(".claude.json")
        case .codex: home.appendingPathComponent(".codex/config.toml")
        case .cursor: home.appendingPathComponent(".cursor/mcp.json")
        }
    }

    public func isHere(_ a: KnownAgent) -> Bool {
        let fm = FileManager.default
        switch a {
        case .claude: return !claudes.isEmpty
        case .claudeCode: return fm.fileExists(atPath: file(a).path) || Self.places(home).contains { fm.isExecutableFile(atPath: $0) }
        case .codex, .cursor: return fm.fileExists(atPath: file(a).deletingLastPathComponent().path)
        }
    }

    /// Whether it would start this copy of the helper.
    public func isConnected(_ a: KnownAgent) -> Bool {
        switch a {
        case .claude: reach.with > 0
        case .claudeCode, .cursor: isListed(in: file(a))
        case .codex:
            (try? Data(contentsOf: file(a))).flatMap { Self.section(in: String(decoding: $0, as: UTF8.self)) }?.text.contains(
                Self.quoted(helper.path)) ?? false
        }
    }

    /// Claude asks the person first, so it may take them a while. The others know at once.
    public func connect(_ a: KnownAgent) async throws {
        // Opened straight from the download, an app runs from a place that is gone tomorrow.
        guard !helper.path.contains("/AppTranslocation/"), !helper.path.hasPrefix("/Volumes/") else { throw Failure.moveFirst }
        switch a {
        case .claude:
            let file = home.appendingPathComponent("Library/Application Support/Suddenly").appendingPathComponent(AddOn.fileName)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try AddOn.make(helper: helper).write(to: file, options: .atomic)
            return try await show(file)
        case .cursor: try change(file(a)) { $0["suddenly"] = ["command": helper.path, "args": ["mcp"]] as [String: Any] }
        case .codex:
            let file = file(a)
            let old = try text(file)
            let rest = Self.without(old)
            try write(
                rest + (rest.isEmpty || rest.hasSuffix("\n\n") ? "" : rest.hasSuffix("\n") ? "\n" : "\n\n")
                    + "[mcp_servers.suddenly]\ncommand = \(Self.quoted(helper.path))\nargs = [\"mcp\"]\n", to: file)
        case .claudeCode:
            // Claude Code rewrites its settings all the time, so only its own command is safe.
            _ = try? await claude(["mcp", "remove", "--scope", "user", "suddenly"])
            try await claude(["mcp", "add", "--scope", "user", "suddenly", "--", helper.path, "mcp"])
        }
        guard isConnected(a) else {
            throw Failure.said("\(a.name) took the change but doesn’t show it. Add it by hand with the lines below.")
        }
    }

    public func disconnect(_ a: KnownAgent) async throws {
        switch a {
        case .claude:
            for c in claudes where isListed(in: config(c)) { try change(config(c)) { $0["suddenly"] = nil } }
            if isConnected(a) { throw Failure.staysInClaude }
        case .cursor: try change(file(a)) { $0["suddenly"] = nil }
        case .codex: try write(Self.without(text(file(a))), to: file(a))
        case .claudeCode: try await claude(["mcp", "remove", "--scope", "user", "suddenly"])
        }
    }

    /// The same by hand. nil stands for any agent that isn't listed.
    public func byHand(_ a: KnownAgent?) -> (how: String, text: String) {
        let path = command
        switch a {
        case .claudeCode: return ("Run this once in a terminal:", "claude mcp add --scope user suddenly -- \(path) mcp")
        case .codex: return ("Run this once in a terminal:", "codex mcp add suddenly -- \(path) mcp")
        case .claude: return ("In Claude, open Settings, Developer, Edit Config, add this, then quit Claude and open it again:", json)
        case .cursor: return ("Add this to .cursor/mcp.json in your home folder:", json)
        case nil: return ("Anything that speaks the Model Context Protocol over standard input can run this:", "\(path) mcp")
        }
    }
    private var command: String { helper.path.contains(" ") ? "\"\(helper.path)\"" : helper.path }

    /// Said with every request, for an agent that turns out not to have the tools.
    public func means(for a: KnownAgent) -> String {
        "Use your Suddenly tools for this, start_here first. If you have none but can run commands on this Mac, this does the same and says how: \(command) agent\nIf you can’t do that either, leave the file and the app alone. Tell me to press Connect next to \(a.name) in Suddenly, under Settings, Agents."
    }
    /// All it takes to get a comic out of an agent.
    public func opener(for a: KnownAgent) -> String {
        "Make a comic with me in Suddenly. Ask me what you need to know about the story first, all at once, then make the whole thing.\n\n"
            + means(for: a)
    }

    private var json: String {
        "{\n  \"mcpServers\": {\n    \"suddenly\": {\n      \"command\": \(Self.quoted(helper.path)),\n      \"args\": [\"mcp\"]\n    }\n  }\n}"
    }

    // MARK: Their files

    private func text(_ file: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        guard let data = try? Data(contentsOf: file), let s = String(data: data, encoding: .utf8) else {
            throw Failure.unreadable(file.lastPathComponent)
        }
        return s
    }

    private func write(_ text: String, to file: URL) throws {
        // Some people keep their settings elsewhere and leave a link here. The link stays.
        let real = file.resolvingSymlinksInPath()
        let fm = FileManager.default
        try fm.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rights = try? fm.attributesOfItem(atPath: real.path)[.posixPermissions]
        try Data(text.utf8).write(to: real, options: .atomic)
        // Closed files stay closed.
        if let rights { try? fm.setAttributes([.posixPermissions: rights], ofItemAtPath: real.path) }
    }

    private func change(_ file: URL, _ body: (inout [String: Any]) -> Void) throws {
        let old = try text(file)
        var all: [String: Any] = [:]
        if !old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let read = (try? JSONSerialization.jsonObject(with: Data(old.utf8))) as? [String: Any],
                read["mcpServers"] == nil || read["mcpServers"] is [String: Any]
            else { throw Failure.unreadable(file.lastPathComponent) }
            all = read
        }
        var servers = all["mcpServers"] as? [String: Any] ?? [:]
        body(&servers)
        all["mcpServers"] = servers
        try write(
            String(
                decoding: JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
                as: UTF8.self) + "\n", to: file)
    }

    private static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Suddenly's own part of Codex's settings, with any parts inside it.
    private static func section(in toml: String) -> (range: Range<String.Index>, text: String)? {
        let ours = #/^\s*\[\s*mcp_servers\s*\.\s*"?suddenly"?\s*(\.[^\]]*)?\]/#
        var from: String.Index?
        var to = toml.endIndex
        var at = toml.startIndex
        while at < toml.endIndex {
            let line = toml.lineRange(for: at..<at)
            let text = toml[line]
            if text.firstMatch(of: ours) != nil {
                from = from ?? line.lowerBound
            } else if from != nil, text.drop(while: \.isWhitespace).first == "[" {
                to = line.lowerBound
                break
            }
            at = line.upperBound
        }
        return from.map { ($0..<to, String(toml[$0..<to])) }
    }
    private static func without(_ toml: String) -> String {
        guard let s = section(in: toml) else { return toml }
        return toml.replacingCharacters(in: s.range, with: "")
    }

    // MARK: Claude Code's command

    private static func places(_ home: URL) -> [String] {
        [".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude", ".bun/bin/claude"].map {
            home.appendingPathComponent($0).path
        } + ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    }

    @discardableResult private func claude(_ arguments: [String]) async throws -> String {
        var found = Self.places(home).first { FileManager.default.isExecutableFile(atPath: $0) }
        if found == nil {
            // An app doesn't know what a terminal knows, so a terminal is asked.
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            found = try? await run(shell, ["-lic", "command -v claude"]).split(separator: "\n").last.map(String.init).flatMap {
                $0.hasPrefix("/") ? $0 : nil
            }
        }
        guard let found else { throw Failure.notFound }
        return try await run(found, arguments)
    }

    private func run(_ program: String, _ arguments: [String]) async throws -> String {
        let p = Process()
        let out = Pipe()
        let home = home
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = arguments
        p.currentDirectoryURL = home
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = home.path
        env["PATH"] = [
            URL(fileURLWithPath: program).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
            env["PATH"] ?? "",
        ].joined(separator: ":")
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = out
        return try await withCheckedThrowingContinuation { done in
            DispatchQueue.global().async {
                do { try p.run() } catch {
                    done.resume(throwing: Failure.said("\(URL(fileURLWithPath: program).lastPathComponent) couldn’t be started."))
                    return
                }
                let limit = DispatchWorkItem { p.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 25, execute: limit)
                let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(
                    in: .whitespacesAndNewlines)
                p.waitUntilExit()
                limit.cancel()
                if p.terminationStatus == 0 {
                    done.resume(returning: text)
                } else {
                    done.resume(throwing: Failure.said(text.isEmpty ? "The claude command didn’t work." : String(text.prefix(300))))
                }
            }
        }
    }
}
