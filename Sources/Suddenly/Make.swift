import AppKit
import ComicCore
import SwiftUI

/// What somebody asks for on the way to a whole comic.
struct Order: Equatable {
    var idea = "", pages = 2, style = Illustrator.Style.clear, size = PageSize.comicBook
    /// About as many as a page can hold and still be read.
    static let panels = 5
    var pictures: Int { pages * Self.panels }

    /// The same, for somebody’s agent.
    var request: String {
        """
        Make a comic with Suddenly, \(pages) page\(pages == 1 ? "" : "s") long\(size == .comicBook ? "" : ", in the size “\(size.name)”"). Draw every panel yourself as vector art, in this style: \(style.name.lowercased()). Look at the finished pages and fix what isn’t right.

        What happens in it: \(idea)
        """
    }
}

extension Editor {
    /// Writes a comic from an idea and draws it, filling the pages as it goes. It all undoes in one step.
    func make(_ order: Order) {
        let step = "Make Comic", merge = "drag-make-\(UUID().uuidString)", writer = Writer(AI.shared.router)
        run("Writing") { [self] report in
            let (script, cast) = try await writer.write(.init(idea: order.idea, pages: order.pages, panels: Order.panels))
            try Task.checkCancellation()
            change(step, merge: merge) { c in c.cast = cast; c.follow(script, store: store) }
            let plan = drawPlan(.allEmpty)
            guard !plan.isEmpty else { return }
            say(try await draw(plan, style: order.style, reletter: true, step: step, merge: merge, report: report))
        }
    }
}

/// A comic from one sentence. It sits beside the splash, whose robot is the one asking.
struct MakeView: View {
    @Binding var order: Order
    var back: () -> Void
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared
    @AppStorage("handover") private var agent = ""
    @State private var key = ""
    @State private var agents: [KnownAgent] = []
    @State private var copied = false
    @FocusState private var typing: Bool

    /// With neither an account nor a key, a connected agent is who does it.
    private var chosen: KnownAgent? { agents.first { $0.rawValue == agent } ?? (ai.canGenerate ? nil : agents.first) }
    private var isSaid: Bool { !order.idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: back) { Label("Other ways to start", systemImage: "chevron.left") }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.bottom, 12)
            Text("What happens?").font(.title2.weight(.semibold)).padding(.bottom, 12)
            balloon
            if chosen != nil || ai.canGenerate { choices } else { ScrollView { MakerSetup(key: $key).padding(.top, 18) }.scrollBounceBehavior(.basedOnSize) }
        }
        .padding(.leading, 30).padding(.trailing, 28).padding(.top, 40).padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { typing = true; look(); if let left = account.me?.allowance.picturesLeft, ai.maker == .account, left > 0 { order.pages = min(order.pages, max(1, left / Order.panels)) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in look() }
        .onReceive(NotificationCenter.default.publisher(for: .agentsChanged)) { _ in look() }
    }

    private func look() { agents = KnownAgent.allCases.filter(AgentSetup.standard.isConnected) }

    /// Whatever is written here, the robot says it.
    private var balloon: some View {
        let ink = Color(cgColor: Ink.black.cgColor), font = Font.custom(LetteringFonts.defaultFamily, size: 17)
        return ZStack(alignment: .topLeading) {
            if order.idea.isEmpty { Text("A bored cat finds out who turns the lighthouse on every night.").font(font).foregroundStyle(ink.opacity(0.42)).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) }
            TextEditor(text: $order.idea).font(font).foregroundStyle(ink).tint(Color(nsColor: .pencil)).scrollContentBackground(.hidden).focused($typing).accessibilityLabel("What happens in the comic")
        }
        .environment(\.colorScheme, .light)
        .padding(.horizontal, 15).padding(.top, 14).padding(.bottom, 10)
        .frame(height: 132)
        .background(Speech().fill(.white)).overlay(Speech().stroke(ink, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)).allowsHitTesting(false))
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow { Text("Length").foregroundStyle(.secondary); Stepper(order.pages == 1 ? "1 page" : "\(order.pages) pages", value: $order.pages, in: 1...12) }
                GridRow { Text("Page").foregroundStyle(.secondary); Picker("Page", selection: $order.size) { ForEach(PageSize.all, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize() }
                GridRow { Text("Drawn as").foregroundStyle(.secondary); Picker("Drawn as", selection: $order.style) { ForEach(Illustrator.Style.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize() }
                GridRow { Text("By").foregroundStyle(.secondary); who }
            }
            Text(chosen.map(handover) ?? ai.price(pictures: order.pictures)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                if copied { Text("Copied").foregroundStyle(.secondary) }
                Spacer()
                Button(action: go) { Text(label).padding(.horizontal, 6) }.controlSize(.large).keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent).disabled(!isSaid)
            }
        }
        .padding(.top, 20)
    }

    private var who: some View {
        Menu(chosen?.name ?? ai.name(of: ai.maker)) {
            ForEach(Maker.allCases.filter(ai.isReady), id: \.self) { m in Button(ai.name(of: m)) { agent = ""; ai.maker = m } }
            if !agents.isEmpty { Divider(); ForEach(agents) { a in Button(a.name) { agent = a.rawValue; copied = false } } }
            Divider()
            if !ai.isReady(.account), account.connection == nil { Button("Connect an Account…") { SettingsWindow.show(.web) } }
            Button("Connect an Agent…") { SettingsWindow.show(.agents) }
        }.fixedSize()
    }

    private func handover(_ a: KnownAgent) -> String {
        a.link(asking: order.request) == nil ? "Copy your request and paste it into \(a.name). The comic appears here while it works." : "\(a.name) opens with your request in it. You send it, and the comic appears here while it works."
    }

    private var label: String {
        guard let chosen else { return "Make Comic" }
        return chosen.link(asking: order.request) == nil ? "Copy the Request" : "Open \(chosen.name)"
    }

    private func go() {
        guard isSaid else { return }
        if let chosen {
            if let link = chosen.link(asking: order.request) { Browser.open(link) }
            else { NSPasteboard.app.put(order.request); copied = true }
            return
        }
        Welcome.make(order)
    }
}

/// A speech balloon whose tail reaches over the edge of its half of the window, to the robot on the other side.
private struct Speech: Shape {
    func path(in r: CGRect) -> Path {
        let k: CGFloat = 20, tip = CGPoint(x: r.minX - 94, y: r.maxY + 34)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + k, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + k), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addQuadCurve(to: CGPoint(x: r.maxX - k, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - k), control: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: tip, control: CGPoint(x: r.minX - 34, y: r.maxY + 16))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - k - 26), control: CGPoint(x: r.minX - 48, y: r.maxY - 8))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
        p.addQuadCurve(to: CGPoint(x: r.minX + k, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Addresses that start with suddenly:// come from web pages, which can be anybody’s. They fill things in and show things, and never start anything.
@MainActor
enum Links {
    static func open(_ url: URL) {
        var q: [String: String] = [:]
        // On the web a plus is a space, and a real one is written %2B.
        for i in URLComponents(string: url.absoluteString.replacingOccurrences(of: "+", with: "%20"))?.queryItems ?? [] { q[i.name] = i.value }
        switch url.host() {
        case "make":
            var o = Order()
            o.idea = String((q["idea"] ?? "").prefix(2000))
            if let n = q["pages"].flatMap(Int.init) { o.pages = min(12, max(1, n)) }
            if let s = q["style"].flatMap(Illustrator.Style.init(rawValue:)) { o.style = s }
            Welcome.show(o)
        case "agents": SettingsWindow.show(.agents)
        case "connect": SettingsWindow.show(.web)
        case "publish":
            let front = NSApp.orderedDocuments.compactMap { $0 as? ComicDocument }.first
            if let front, let w = front.windowControllers.first?.window { w.makeKeyAndOrderFront(nil); PublishPanel.show(for: front, over: w) } else { Welcome.show() }
        default: if NSApp.orderedDocuments.isEmpty { Welcome.show() }
        }
        NSApp.activate()
    }
}
