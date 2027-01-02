import AppKit
import ComicCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) {
        LetteringFonts.register()
        NSApp.mainMenu = MainMenu.make()
        NSWindow.allowsAutomaticWindowTabbing = true
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Compiling the inks takes a moment, so it happens before anyone needs them.
        DispatchQueue.global(qos: .utility).async { _ = Inker.shared.isReady }
        #if DEBUG
        if Rehearsal.startIfAsked() { return }
        #endif
        DispatchQueue.main.async { if NSDocumentController.shared.documents.isEmpty { Welcome.show() } }
        for n in [NSWindow.didBecomeMainNotification, NSApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Desk.tidy() } }
        }
        Account.shared.refresh()
    }

    func applicationWillTerminate(_ n: Notification) { Desk.write([]) }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { Welcome.show() }
        return false
    }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// Pictures dropped on the Dock icon start a new comic.
    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "suddenly" { Links.open(u) }
        let urls = urls.filter(\.isFileURL)
        let comics = urls.filter { $0.pathExtension == ComicPackage.fileExtension }
        let books = urls.filter(Guide.isBook)
        let pictures = urls.filter { $0.pathExtension != ComicPackage.fileExtension && !books.contains($0) }
        for u in comics {
            NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { _, _, e in if let e { NSApp.presentError(e) } }
        }
        if !pictures.isEmpty { Welcome.start(with: pictures.flatMap(CanvasView.expand).map { .file($0) }) }
        // One at a time: the steps are for one book.
        if let book = books.first {
            Welcome.show()
            Guide.shared.open(book: book)
        }
    }

    @objc func showWelcome(_ s: Any?) { Welcome.show() }
    @objc func newComic(_ s: Any?) { Welcome.show() }
    @objc func newFromIdea(_ s: Any?) {
        Guide.shared.begin()
        Welcome.show()
    }
    @objc func newFromBook(_ s: Any?) {
        Welcome.show()
        Guide.shared.chooseBook()
    }
    @objc func showSettings(_ s: Any?) { SettingsWindow.show() }
    @objc func openSample(_ s: Any?) { Welcome.openSample() }
    @objc func reportProblem(_ s: Any?) { Trouble.report() }
}

/// The menu bar, written out in one place.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let i = NSMenuItem()
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            i.submenu = m
            bar.addItem(i)
            if title == "Window" { NSApp.windowsMenu = m }
            if title == "Help" { NSApp.helpMenu = m }
        }
        func item(_ t: String, _ a: Selector?, _ k: String = "", _ m: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = m
            i.tag = tag
            return i
        }
        func sub(_ t: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            let m = NSMenu(title: t)
            items.forEach(m.addItem)
            i.submenu = m
            return i
        }
        let line = { NSMenuItem.separator() }
        let services = sub("Services", [])
        NSApp.servicesMenu = services.submenu
        let recent = sub("Open Recent", [item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:)))])
        // AppKit fills this menu once it knows it by its private name.
        recent.submenu?.perform(NSSelectorFromString("_setMenuName:"), with: "NSRecentDocumentsMenu")
        typealias W = ComicWindowController
        let up = String(UnicodeScalar(NSPageUpFunctionKey)!)
        let down = String(UnicodeScalar(NSPageDownFunctionKey)!)

        menu(
            "Suddenly",
            [
                item("About Suddenly", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            ] + Updates.menuItems + [
                line(),
                item("Settings…", #selector(AppDelegate.showSettings(_:)), ","), line(), services, line(),
                item("Hide Suddenly", #selector(NSApplication.hide(_:)), "h"),
                item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                item("Show All", #selector(NSApplication.unhideAllApplications(_:))), line(),
                item("Quit Suddenly", #selector(NSApplication.terminate(_:)), "q"),
            ])
        menu(
            "File",
            [
                item("New Comic…", #selector(AppDelegate.newComic(_:)), "n"),
                item("New Comic from an Idea…", #selector(AppDelegate.newFromIdea(_:)), "n", [.command, .option]),
                item("Pictures for a Book…", #selector(AppDelegate.newFromBook(_:))),
                item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"), recent, line(),
                item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Save…", #selector(NSDocument.save(_:)), "s"),
                item("Duplicate", #selector(NSDocument.duplicate(_:)), "S", [.command, .shift]),
                item("Rename…", #selector(NSDocument.rename(_:))), item("Move To…", #selector(NSDocument.move(_:))),
                sub(
                    "Revert To",
                    [
                        item("Last Saved Version", #selector(NSDocument.revertToSaved(_:))),
                        item("Browse All Versions…", #selector(NSDocument.browseVersions(_:))),
                    ]), line(),
                item("Add Pictures…", #selector(W.addPictures(_:)), "i", [.command, .shift]),
                item("Export…", #selector(W.exportComic(_:)), "e"),
                item("Publish…", #selector(W.publishComic(_:)), "e", [.command, .shift]), line(),
                item("Page Setup…", #selector(NSDocument.runPageLayout(_:)), "P", [.command, .shift]),
                item("Print…", #selector(NSDocument.printDocument(_:)), "p"),
            ])
        menu(
            "Edit",
            [
                item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "Z", [.command, .shift]), line(),
                item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                item("Paste", #selector(NSText.paste(_:)), "v"), item("Duplicate", #selector(W.duplicateItems(_:)), "d"),
                item("Delete", #selector(NSText.delete(_:))), item("Select All", #selector(NSText.selectAll(_:)), "a"), line(),
                item("Find in Script…", #selector(NSTextView.performFindPanelAction(_:)), "f", tag: 1), line(),
                sub("Spelling", [item("Check Spelling While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:)))]),
            ])
        menu(
            "Tools",
            Tool.allCases.enumerated().map { i, t in item(t.name, #selector(W.useTool(_:)), t.key, [], tag: i) } + [
                line(), item("Letter This Page from Script", #selector(W.letterPage(_:)), "l"),
                item("Letter All Pages from Script", #selector(W.letterPages(_:)), "l", [.command, .shift]),
                item("Build Pages from Script", #selector(W.buildPages(_:)), "b", [.command, .shift]),
                line(), item("Write or Draw with AI…", #selector(W.openAssistant(_:)), "j"),
                item("Match Pictures to Script", #selector(W.matchPictures(_:))),
            ])
        menu(
            "Page",
            [
                item("Add Page", #selector(W.addPage(_:)), "n", [.command, .shift]), item("Duplicate Page", #selector(W.duplicatePage(_:))),
                item("Delete Page", #selector(W.deletePage(_:))), line(), item("Add Cover", #selector(W.addCover(_:))),
                item("Add Back Cover", #selector(W.addBackCover(_:))), item("Tell It Like a Storybook", #selector(W.tellStories(_:))),
                line(),
                item("Next Page", #selector(W.nextPage(_:)), down, []), item("Previous Page", #selector(W.previousPage(_:)), up, []),
                line(),
                item("Fit Layout to Pictures", #selector(W.fitLayout(_:)), "f", [.command, .option]),
                item("Fit Layout, Slanted", #selector(W.fitLayoutSlanted(_:)), "f", [.command, .option, .shift]), line(),
                item("Split Panel Top and Bottom", #selector(W.splitAcross(_:))),
                item("Split Panel Left and Right", #selector(W.splitDown(_:))), item("Remove Panel", #selector(W.removePanel(_:))),
            ])
        menu(
            "Arrange",
            [
                item("Bring to Front", #selector(W.bringToFront(_:)), "]"), item("Send to Back", #selector(W.sendToBack(_:)), "["), line(),
                item("Join Balloons", #selector(W.joinBalloons(_:)), "g"),
                item("Separate Balloons", #selector(W.separateBalloons(_:)), "g", [.command, .shift]),
            ])
        menu(
            "View",
            [
                item("Zoom In", #selector(W.zoomIn(_:)), "+"), item("Zoom Out", #selector(W.zoomOut(_:)), "-"),
                item("Actual Size", #selector(W.actualSize(_:)), "0"), item("Fit Page in Window", #selector(W.zoomToFit(_:)), "9"), line(),
                item("Read Comic", #selector(W.readComic(_:)), "r"), line(),
                item("Pages", #selector(W.showPages(_:)), "1"), item("Script", #selector(W.showScript(_:)), "2"),
                item("Cast", #selector(W.showCast(_:)), "3"),
                item("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
                item("Show Inspector", #selector(NSSplitViewController.toggleInspector(_:)), "i", [.command, .option]),
                item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            ])
        menu(
            "Window",
            [
                item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:))),
                line(), item("Welcome to Suddenly", #selector(AppDelegate.showWelcome(_:)), "1", [.command, .shift]), line(),
                item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
            ])
        menu(
            "Help",
            [
                item("Open the Sample Comic", #selector(AppDelegate.openSample(_:))), line(),
                item("Report a Problem…", #selector(AppDelegate.reportProblem(_:))),
            ])
        return bar
    }
}
