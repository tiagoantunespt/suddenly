import AppKit

/// Which comics are open in the app, front one first, so an agent knows what "this comic" means.
/// The app keeps the list; the helper reads it.
public enum Desk {
    private static var file: URL { Connection.file.deletingLastPathComponent().appendingPathComponent("open.json") }

    public static func write(_ comics: [URL]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(comics.map(\.path)).write(to: file, options: .atomic)
    }

    /// Nothing when the app isn't running, whatever it left behind.
    public static func read() -> [URL] {
        guard let id = Bundled.app?.bundleIdentifier, !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
            let data = try? Data(contentsOf: file)
        else { return [] }
        return ((try? JSONDecoder().decode([String].self, from: data)) ?? []).map { URL(fileURLWithPath: $0) }.filter {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    /// Shows a comic in the app. In the background unless asked: whoever is talking to an agent shouldn't lose their window.
    public static func open(_ comic: URL, front: Bool) async throws {
        let how = NSWorkspace.OpenConfiguration()
        how.activates = front
        how.addsToRecentItems = true
        if let app = Bundled.app {
            _ = try await NSWorkspace.shared.open([comic], withApplicationAt: app.bundleURL, configuration: how)
        } else {
            _ = try await NSWorkspace.shared.open(comic, configuration: how)
        }
    }
}
