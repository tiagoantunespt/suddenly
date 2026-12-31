import AppKit
import Sparkle

/// Looks for a new version once a day, and offers to install it. What it trusts and where it looks is in Info.plist; scripts/release.sh puts new versions there.
@MainActor
enum Updates {
    #if DEBUG
    static let controller: SPUStandardUpdaterController? = nil
    #else
    static let controller: SPUStandardUpdaterController? = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    #endif

    /// For the app's menu. The copy that rehearses has none.
    static var menuItems: [NSMenuItem] {
        guard let controller else { return [] }
        let item = NSMenuItem(
            title: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        item.target = controller
        return [item]
    }
}
