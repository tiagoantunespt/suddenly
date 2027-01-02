import AppKit
import ComicCore

/// Help, Report a Problem: the way to whoever can fix it.
@MainActor
enum Trouble {
    static func report() {
        let a = NSAlert()
        a.messageText = "Report a problem"
        a.informativeText =
            "GitHub is best: others can add what they know. You need a free account there, and everybody can read it, so leave out private photos. You can also write an email. The address is under “Who we are” in the terms."
        a.addButton(withTitle: "Report on GitHub")
        a.addButton(withTitle: "Find the Email Address")
        a.addButton(withTitle: "Cancel")
        let answer = { (r: NSApplication.ModalResponse) in
            switch r {
            case .alertFirstButtonReturn: Browser.open(form)
            case .alertSecondButtonReturn: Account.shared.visit("terms")
            default: break
            }
        }
        // Without a key window, the one in front will do. One that is already asking something won't.
        let front = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.orderedWindows.first { $0.isVisible && $0.canBecomeMain }
        if let w = front, w.attachedSheet == nil, w.sheetParent == nil {
            a.beginSheetModal(for: w, completionHandler: answer)
        } else {
            answer(a.runModal())
        }
    }

    /// The form on GitHub, with what we know already filled in. Its fields are in .github/ISSUE_TEMPLATE/bug.yml.
    static var form: URL {
        var c = URLComponents(string: "https://github.com/tiagoantunespt/suddenly/issues/new")!
        c.queryItems = [
            .init(name: "template", value: "bug.yml"), .init(name: "part", value: "The Mac app"), .init(name: "version", value: versions),
        ]
        return c.url!
    }

    /// Such as “Suddenly 1.2, macOS 15.6, Apple silicon”.
    static var versions: String {
        let ours = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let mac = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
        #if arch(arm64)
        let chip = "Apple silicon"
        #else
        let chip = "Intel"
        #endif
        return "Suddenly \(ours), macOS \(mac), \(chip)"
    }
}
