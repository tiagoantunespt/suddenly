import AppKit

/// The add-on that gives Claude its Suddenly tools. Claude asks whether to install it when it is opened, and has the tools right away.
/// Everything that matters stays in the app, so an update of the app is one of the add-on too.
enum AddOn {
    static let fileName = "Suddenly.mcpb"

    /// Finds the app again if somebody moved it.
    static let start = """
        #!/bin/sh
        # Starts the helper inside Suddenly, wherever the app is by now.
        for helper in "$1" "/Applications/Suddenly.app/Contents/Helpers/suddenly" "$HOME/Applications/Suddenly.app/Contents/Helpers/suddenly"; do
          [ -x "$helper" ] && exec "$helper" mcp
        done
        helper="$(/usr/bin/mdfind "kMDItemCFBundleIdentifier == 'app.suddenly.Suddenly'" | /usr/bin/head -1)/Contents/Helpers/suddenly"
        [ -x "$helper" ] && exec "$helper" mcp
        echo "Suddenly isn't on this Mac any more. It is at https://trysuddenly.com" >&2
        exit 1

        """

    static func manifest(helper: URL) -> [String: Any] {
        [
            "manifest_version": "0.3", "name": "suddenly", "display_name": "Suddenly", "version": AgentServer.me["version"] ?? "1.0",
            "description": "Make comics in Suddenly by asking for them.",
            "long_description":
                "Claude asks what your story is about, then writes it, puts everybody in the panels, letters the pages and looks them over. You watch it happen in Suddenly, and can undo every step. Needs the Suddenly app on this Mac.",
            "author": ["name": "Suddenly", "url": "https://trysuddenly.com"], "homepage": "https://trysuddenly.com", "license": "MIT",
            "icon": "icon.png",
            "server": [
                "type": "binary", "entry_point": "server/start.sh",
                "mcp_config": [
                    "command": "/bin/sh", "args": ["${__dirname}/server/start.sh", helper.path], "env": [:] as [String: String],
                ] as [String: Any],
            ] as [String: Any],
            "tools": Tools.all.map { ["name": $0.name, "description": String($0.about.prefix { $0 != "." }) + "."] },
            "tools_generated": true,
            "compatibility": ["platforms": ["darwin"]],
        ]
    }

    static func make(helper: URL) throws -> Data {
        var zip = ZipWriter()
        zip.add(
            "manifest.json",
            try JSONSerialization.data(
                withJSONObject: manifest(helper: helper), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
        zip.add("server/start.sh", Data(start.utf8))
        zip.add("icon.png", try icon())
        return zip.finish()
    }

    private static func icon() throws -> Data {
        let side = 256
        let image = Bundled.app.map { NSWorkspace.shared.icon(forFile: $0.bundlePath) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
        guard
            let c = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Exporter.Failure.couldNotDraw }
        var r = CGRect(x: 0, y: 0, width: side, height: side)
        guard let drawn = image.cgImage(forProposedRect: &r, context: nil, hints: nil) else { throw Exporter.Failure.couldNotDraw }
        c.interpolationQuality = .high
        c.draw(drawn, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let png = c.makeImage().flatMap(Exporter.png) else { throw Exporter.Failure.couldNotDraw }
        return png
    }

    /// Whether a Claude that keeps its things in this folder has the add-on, switched on, for this copy of the app.
    static func isIn(_ claude: URL, helper: URL) -> Bool {
        let fm = FileManager.default
        let all = claude.appendingPathComponent("Claude Extensions")
        return ((try? fm.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? []).contains { folder in
            guard let m = object(folder.appendingPathComponent("manifest.json")), m["name"] as? String == "suddenly",
                let args = ((m["server"] as? [String: Any])?["mcp_config"] as? [String: Any])?["args"] as? [String],
                args.last == helper.path
            else { return false }
            return object(claude.appendingPathComponent("Claude Extensions Settings/\(folder.lastPathComponent).json"))?["isEnabled"]
                as? Bool != false
        }
    }
    private static func object(_ file: URL) -> [String: Any]? {
        (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// Shows it to Claude, who asks the person.
    @Sendable static func open(_ file: URL) async throws {
        guard let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") else {
            throw AgentSetup.Failure.noClaude
        }
        let how = NSWorkspace.OpenConfiguration()
        how.addsToRecentItems = false
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: how)
    }

    /// What Claude does once somebody presses Install. Run-throughs and tests have no Claude to ask.
    @Sendable static func unpack(_ file: URL, into claude: URL) throws {
        let folder = claude.appendingPathComponent("Claude Extensions/local.mcpb.suddenly.suddenly")
        let p = Process()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", file.path, folder.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw AgentSetup.Failure.said("The add-on couldn’t be unpacked.") }
    }
}
