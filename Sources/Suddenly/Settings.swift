import AppKit
import ComicCore
import SwiftUI

@MainActor
enum SettingsWindow {
    enum Pane: String, CaseIterable {
        case ai, web, agents
        var name: String {
            switch self {
            case .ai: "AI"
            case .web: "Web"
            case .agents: "Agents"
            }
        }
        var symbol: String {
            switch self {
            case .ai: "sparkles"
            case .web: "globe"
            case .agents: "wand.and.outline"
            }
        }
    }
    private static var window: NSWindow?
    private static let tabs = NSTabViewController()

    static func show(_ pane: Pane? = nil) {
        if window == nil {
            tabs.tabStyle = .toolbar
            for p in Pane.allCases {
                let view: AnyView =
                    switch p {
                    case .ai: AnyView(AISettings())
                    case .web: AnyView(WebSettings())
                    case .agents: AnyView(AgentSettings())
                    }
                let host = NSHostingController(rootView: view)
                host.sizingOptions = .preferredContentSize
                host.title = p.name
                let item = NSTabViewItem(viewController: host)
                item.label = p.name
                item.image = NSImage(systemSymbolName: p.symbol, accessibilityDescription: nil)
                tabs.addTabViewItem(item)
            }
            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        if let pane { tabs.selectedTabViewItemIndex = Pane.allCases.firstIndex(of: pane)! }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

private struct AISettings: View {
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared

    var body: some View {
        Form {
            Section {
                Picker("Done by", selection: Binding(get: { ai.maker }, set: { ai.maker = $0 })) {
                    Text("Suddenly").tag(Maker.account)
                    Text("My own key").tag(Maker.key)
                }
                if ai.maker == .account {
                    if let me = account.me {
                        LabeledContent("Pictures left") {
                            Text("\(me.allowance.picturesLeft) of \(me.allowance.plan.pictures)").monospacedDigit()
                        }
                        LabeledContent("Scripts left") {
                            Text("\(me.allowance.scriptsLeft) of \(me.allowance.plan.scripts)").monospacedDigit()
                        }
                    } else {
                        LabeledContent("Account") {
                            Button("Connect…") {
                                SettingsWindow.show(.web)
                                account.connect()
                            }
                        }
                    }
                } else {
                    SecureField("OpenRouter key", text: $ai.routerKey)
                    model("Writing", $ai.textModel, OpenRouter.textModels)
                    model("Drawing", $ai.imageModel, OpenRouter.imageModels)
                    TextField("Server", text: $ai.server).autocorrectionDisabled()
                }
            } header: {
                Text("Writing and drawing")
            } footer: {
                Text(
                    ai.maker == .account
                        ? "Your idea, script and drawn panels go to Suddenly on the web when you ask for something, and it passes them to the model."
                        : "Any server that speaks the OpenAI chat format works for writing, including models running on this Mac."
                )
                .foregroundStyle(.secondary)
            }
            Section {
                SecureField("TypeSafe key", text: $ai.jevKey)
            } header: {
                Text("Lettering decisions")
            } footer: {
                Text(
                    "With a key, Jev decides how each line is said, matches pictures to the script and finds who is who in drawn panels. Without one, Suddenly goes by punctuation and the Mac’s own face finder."
                ).foregroundStyle(.secondary)
            }
            if !ai.saved { Text("The key couldn’t be saved to your keychain.").foregroundStyle(.red) }
        }
        .formStyle(.grouped).frame(width: 540).fixedSize(horizontal: false, vertical: true)
    }

    private func model(_ title: String, _ value: Binding<String>, _ known: [String]) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("", text: value).labelsHidden().multilineTextAlignment(.trailing).autocorrectionDisabled()
                Menu {
                    ForEach(known, id: \.self) { m in Button(m) { value.wrappedValue = m } }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Suggested models")
            }
        }
    }
}

private struct WebSettings: View {
    @ObservedObject private var account = Account.shared
    @State private var leaving = false

    var body: some View {
        Form {
            if let me = account.me {
                Section {
                    if let p = me.profile {
                        LabeledContent("Name") { Text(p.name) }
                        LabeledContent("Your page") { Button(account.address ?? p.url) { Browser.open(p.url) }.buttonStyle(.link) }
                    } else {
                        LabeledContent("Your page") { Button("Set It Up…") { account.visit("app") } }
                    }
                    LabeledContent("Signed in as") { Text(me.email).textSelection(.enabled) }
                    LabeledContent("Plan") {
                        HStack {
                            Text(me.allowance.plan.name)
                            Button("Manage…") { account.visit("app/plan") }
                        }
                    }
                } footer: {
                    HStack {
                        Spacer()
                        Button("Disconnect This Mac…") { leaving = true }
                    }
                }
            } else if account.connection != nil {
                Section {
                    LabeledContent("Connected") { ProgressView().controlSize(.small) }
                } footer: {
                    HStack {
                        Text("Suddenly on the web can’t be reached right now.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Disconnect This Mac…") { leaving = true }
                    }
                }
            } else {
                Section {
                    ConnectView().padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                } header: {
                    Text("A page of your own")
                } footer: {
                    Text(
                        "Publish comics to a shelf on the web that you design yourself, for everybody, for people with the link, or only for you. An account is free. Suddenly works the same without one."
                    ).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped).frame(width: 540).fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Disconnect this Mac?", isPresented: $leaving) {
            Button("Disconnect") { account.disconnect() }
        } message: {
            Text("Your books stay on the web. You can connect again whenever you like.")
        }
        .onAppear { account.refresh() }
    }
}

extension Notification.Name { static let agentsChanged = Notification.Name("agentsChanged") }

private struct AgentSettings: View {
    private let setup = AgentSetup.standard
    @State private var connected: Set<KnownAgent> = []
    @State private var busy: KnownAgent?
    @State private var said: [KnownAgent: String] = [:]
    @State private var open: String?
    @State private var reach = (with: 0, of: 0)
    /// Claude is asking the person whether to install the add-on.
    @State private var asking: Task<Void, Never>?

    var body: some View {
        let here = KnownAgent.allCases.filter(setup.isHere)
        Form {
            Section {
                if here.isEmpty {
                    Text("Neither Claude, Codex nor Cursor is on this Mac. Another agent can use the command below.").foregroundStyle(
                        .secondary)
                }
                ForEach(here) { a in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(a.name)
                            Spacer()
                            if busy == a { ProgressView().controlSize(.small) }
                            if connected.contains(a) {
                                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary).labelStyle(
                                    .titleAndIcon)
                                Button("Ask for a Comic") { ask(a) }
                                Button("Disconnect") { act(a) { try await setup.disconnect(a) } }.disabled(busy != nil)
                            } else {
                                Button("Connect") { act(a) { try await setup.connect(a) } }.disabled(busy != nil)
                            }
                        }
                        if a == .claude, reach.with > 0, reach.with < reach.of {
                            HStack(alignment: .firstTextBaseline) {
                                Text(
                                    "There are \(reach.of) Claudes on this Mac, and Suddenly is in \(reach.with == 1 ? "one" : "\(reach.with)") of them. To add it to another, quit the ones you don’t mean first."
                                ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Button("Add to Another") { act(a) { try await setup.connect(a) } }.disabled(busy != nil)
                            }
                        }
                        if let text = said[a] {
                            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if open == a.id { ByHand(way: setup.byHand(a)) }
                    }
                }
            } header: {
                Text("Agents on this Mac")
            } footer: {
                Text(
                    "Ask a connected agent for a comic and it asks what your story is about, then makes the whole thing. It can read and change the comics you have, too. If you wrote a book, tell it where the PDF is, and it suggests pictures and a cover. You watch it work, and every step can be undone. It is told to publish only when you ask for that."
                ).foregroundStyle(.secondary)
            }
            Section { DisclosureGroup("Another agent") { ByHand(way: setup.byHand(nil)).padding(.top, 6) } }
        }
        .formStyle(.grouped).frame(width: 540).fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: look)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in look() }
    }

    private func look() {
        setup.settle()
        connected = Set(KnownAgent.allCases.filter(setup.isConnected))
        reach = setup.reach
    }

    /// Opens the agent with a request that gets it going. The person sends it, and answers what it asks.
    private func ask(_ a: KnownAgent) {
        let request = setup.opener(for: a)
        if let link = a.link(asking: request) {
            Browser.open(link)
            said[a] = "Send the request in \(a.name). It asks about your story first."
        } else {
            NSPasteboard.app.put(request)
            said[a] = "The request is copied. Paste it into \(a.name). It asks about your story first."
        }
    }

    /// Until somebody has pressed Install in Claude, or it is plain that nobody will.
    private func wait(for a: KnownAgent, from before: Int) {
        asking?.cancel()
        said[a] = "Claude asks whether to install Suddenly. Press Install there."
        asking = Task {
            for _ in 0..<300 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                guard setup.reach.with > before else { continue }
                look()
                said[a] = a.after
                NotificationCenter.default.post(name: .agentsChanged, object: nil)
                return
            }
            said[a] = nil
        }
    }

    private func act(_ a: KnownAgent, _ body: @escaping () async throws -> Void) {
        busy = a
        said[a] = nil
        open = nil
        asking?.cancel()
        let before = reach.with
        Task {
            do {
                try await body()
                look()
                if a == .claude, reach.with == before {
                    wait(for: a, from: before)
                } else {
                    said[a] = connected.contains(a) ? a.after : nil
                }
            } catch {
                said[a] = error.localizedDescription
                look()
                if (error as? AgentSetup.Failure) != .staysInClaude { open = a.id }
            }
            busy = nil
            NotificationCenter.default.post(name: .agentsChanged, object: nil)
        }
    }

    private struct ByHand: View {
        var way: (how: String, text: String)
        @State private var copied = false
        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(way.how).font(.callout).foregroundStyle(.secondary)
                HStack(alignment: .top) {
                    Text(way.text).font(.system(.callout, design: .monospaced)).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.app.put(way.text)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copied = false
                        }
                    }
                }
                .padding(10).background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.05)))
            }
        }
    }
}
