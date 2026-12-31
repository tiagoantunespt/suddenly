import AppKit
import ComicCore
import SwiftUI

/// Opens pages in the person’s browser, and requests in their agent.
@MainActor
enum Browser {
    #if DEBUG
    /// Rehearsals only write down what they would open.
    static var visited: [URL] = []
    #endif

    static func open(_ url: URL) {
        #if DEBUG
        if Rehearsal.isOn {
            visited.append(url)
            print("      would open \(url.absoluteString.prefix(300))")
            return
        }
        #endif
        NSWorkspace.shared.open(url)
    }

    /// An address the server gave out.
    static func open(_ address: String) {
        if let u = URL(string: address), ["http", "https"].contains(u.scheme) { open(u) }
    }
}

/// The account on the web this Mac is connected to, if there is one. The command line and agents share it.
@MainActor
final class Account: ObservableObject {
    static let shared = Account()

    @Published private(set) var connection = Connection.load()
    /// Set while somebody has to say yes in the browser.
    @Published private(set) var pairing: Cloud.Pairing?
    @Published private(set) var isAsking = false
    @Published private(set) var trouble: String?
    private var waiting: Task<Void, Never>?

    var me: Cloud.Account? { connection?.account }
    /// Without the scheme, the way people write addresses.
    var address: String? { me?.profile.map { $0.url.replacingOccurrences(of: #"^https?://"#, with: "", options: .regularExpression) } }

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated { self?.look() }
        }
    }

    /// The command line may have connected or disconnected in the meantime, and plans change on the web.
    func look() {
        let now = Connection.load()
        if now?.token != connection?.token { connection = now }
        refresh()
    }

    func refresh() { if connection != nil { Task { await update() } } }

    func update() async {
        guard let c = connection else { return }
        do {
            let me = try await c.cloud.account()
            guard connection?.token == c.token, me != c.account else { return }
            let new = Connection(server: c.server, token: c.token, account: me)
            try? new.save()
            connection = new
        } catch let f as Cloud.Failure where f.code == "signed_out" {
            // Taken back on the web.
            if connection?.token == c.token {
                Connection.forget()
                connection = nil
            }
        } catch {}
    }

    /// Asks for a code, shows the page where somebody signed in says yes to it, and waits for that.
    func connect() {
        guard waiting == nil else {
            if let pairing { Browser.open(pairing.url) }
            return
        }
        trouble = nil
        isAsking = true
        waiting = Task {
            defer {
                waiting = nil
                pairing = nil
                isAsking = false
            }
            do {
                let cloud = Cloud()
                let p = try await cloud.pair(as: Host.current().localizedName ?? "A Mac")
                pairing = p
                isAsking = false
                Browser.open(p.url)
                let end = Date.now + p.expires_in
                while Date.now < end {
                    try await Task.sleep(for: .seconds(max(1, p.interval)))
                    let token: String?
                    // Losing the network for a moment is no reason to start over.
                    do { token = try await cloud.collect(p) } catch let f as Cloud.Failure where f.code == "offline" { continue }
                    guard let token else { continue }
                    let new = Connection(
                        server: cloud.base, token: token, account: try? await Cloud(base: cloud.base, token: token).account())
                    try new.save()
                    connection = new
                    NSApp.requestUserAttention(.informationalRequest)
                    return
                }
                trouble = "Nobody said yes in the browser, and the code has run out. Try again."
            } catch is CancellationError {} catch { trouble = error.localizedDescription }
        }
    }

    func cancel() { waiting?.cancel() }

    func disconnect() {
        guard let c = connection else { return }
        Connection.forget()
        connection = nil
        // Without the internet the token stays listed on the web, where it can be taken back later.
        Task { try? await c.cloud.disconnect() }
    }

    /// Opens a part of the web app.
    func visit(_ path: String) { Browser.open((connection?.server ?? Cloud.standard).appendingPathComponent(path)) }

    /// Says what went wrong. When it is about the plan, there is something to do about it.
    func explain(_ error: Error, over window: NSWindow?) {
        guard let f = error as? Cloud.Failure, f.code == "used_up", let window else { return }
        refresh()
        let a = NSAlert()
        a.messageText = "No pictures or scripts left"
        a.informativeText = f.message
        a.addButton(withTitle: "See Plans")
        a.addButton(withTitle: "Not Now")
        a.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { self.visit("app/plan") } }
    }
}

// MARK: Connecting

/// The way into an account: a button, then a code to compare, then nothing at all.
struct ConnectView: View {
    @ObservedObject private var account = Account.shared
    var label = "Connect This Mac…"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let p = account.pairing {
                Text("Say yes in your browser").font(.headline)
                Text("A page has opened there. It should show this code:").foregroundStyle(.secondary)
                Text(p.user_code).font(.custom(LetteringFonts.effectFamily, size: 40)).foregroundStyle(Color(cgColor: Ink.black.cgColor))
                    .padding(.horizontal, 18).padding(.top, 9).padding(.bottom, 5)
                    .background(
                        Rectangle().fill(Color(cgColor: Ink.yellow.cgColor)).overlay(
                            Rectangle().strokeBorder(Color(cgColor: Ink.black.cgColor), lineWidth: 2.5))
                    )
                    .textSelection(.enabled).accessibilityLabel("Code \(p.user_code.map(String.init).joined(separator: " "))")
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for you").foregroundStyle(.secondary)
                    Spacer()
                    Button("Open the Page Again") { Browser.open(p.url) }
                    Button("Stop") { account.cancel() }
                }
            } else {
                HStack(spacing: 10) {
                    Button(label) { account.connect() }.disabled(account.isAsking)
                    if account.isAsking { ProgressView().controlSize(.small) }
                }
                if let t = account.trouble { Text(t).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}

// MARK: Who does the work

extension AI {
    /// What it is called in the window, and what is left of it.
    func name(of m: Maker) -> String { m == .account ? "Suddenly" : base.host == "openrouter.ai" ? "My OpenRouter key" : "My own server" }
    /// The same in the middle of a sentence: “by my own server”.
    func byline(of m: Maker) -> String { m == .account ? "Suddenly" : base.host == "openrouter.ai" ? "my OpenRouter key" : "my own server" }
    /// Whether there are enough pictures left for that many, as far as anybody can tell.
    func covers(pictures n: Int) -> Bool { maker != .account || (Account.shared.me?.allowance.picturesLeft ?? n) >= n }

    var maker: Maker {
        get { picked ?? (Account.shared.connection == nil ? .key : .account) }
        set { picked = newValue }
    }
    func isReady(_ m: Maker) -> Bool {
        switch m {
        case .account: Account.shared.me?.drawing ?? (Account.shared.connection != nil)
        case .key: !routerKey.isEmpty || base.host != "openrouter.ai"
        }
    }
    /// In a few words, what `pictures` of them would take.
    /// `cast`: whether one of them is the cast on their own, drawn first.
    func price(pictures n: Int, cast: Bool = false) -> String {
        guard maker == .account else {
            return base.host == "openrouter.ai"
                ? "Each panel is one paid picture on your OpenRouter account\(cast ? ", and so is the cast, who are drawn first" : "")."
                : "Your own server draws the panels."
        }
        guard let a = Account.shared.me?.allowance else { return "" }
        let left = a.picturesLeft
        if n <= left { return "Uses about \(n) of the \(left) picture\(left == 1 ? "" : "s") you have left." }
        return left == 0
            ? "You have no pictures left. The panels stay empty until you have more."
            : "Needs about \(n) pictures and you have \(left). The last panels stay empty."
    }
}

/// A small menu for choosing who writes and draws, only there when there is a choice.
struct MakerMenu: View {
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared

    var body: some View {
        let ready = Maker.allCases.filter(ai.isReady)
        if ready.count > 1 {
            Picker("Made by", selection: Binding(get: { ai.maker }, set: { ai.maker = $0 })) {
                ForEach(ready, id: \.self) { Text(ai.name(of: $0)).tag($0) }
            }.fixedSize()
        } else {
            LabeledContent("Made by") { Text(ai.name(of: ai.maker)) }
        }
    }
}

/// Shown when there is nobody yet who could write or draw.
struct MakerSetup: View {
    @Binding var key: String
    @ObservedObject private var account = Account.shared
    @ObservedObject private var ai = AI.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Let Suddenly do it").font(.headline)
                if account.me?.drawing == false {
                    Text("Your account is connected, but its server has no AI set up yet.").foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                } else {
                    Text("Connect a free account. It comes with a few pictures to try, and there are plans if you want more.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    ConnectView(label: "Connect…")
                }
            }
            if account.pairing == nil {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Or ask your own agent").font(.headline)
                    Text("If you use Claude, Codex or another one, it can write, draw and letter comics in this app.").foregroundStyle(
                        .secondary
                    ).fixedSize(horizontal: false, vertical: true)
                    Button("Connect an Agent…") { SettingsWindow.show(.agents) }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Or use your own OpenRouter key").font(.headline)
                    Text("It stays in your Mac’s keychain, and you pay OpenRouter for what you use.").foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                    HStack {
                        SecureField("OpenRouter key", text: $key).textFieldStyle(.roundedBorder).onSubmit(use)
                        Button("Use It", action: use).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Button("Get a key from OpenRouter") { Browser.open("https://openrouter.ai/keys") }.buttonStyle(.link)
                }
            }
            Text("Everything else in Suddenly works without any of this.").font(.callout).foregroundStyle(.secondary)
        }
    }
    private func use() {
        ai.routerKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        ai.maker = .key
    }
}
