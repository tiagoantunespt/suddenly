import ComicCore
import Foundation

private func note(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

private func connected() throws -> Connection {
    guard let c = Connection.load() else {
        throw Cloud.Failure(code: "signed_out", message: "This Mac isn't connected yet. Run: suddenly connect")
    }
    return c
}

func online(_ command: String, _ files: [String], _ options: [String: String]) async throws {
    switch command {
    case "connect":
        let cloud = Cloud(base: options["--server"].flatMap(URL.init) ?? Cloud.standard)
        let pairing = try await cloud.pair(as: Host.current().localizedName ?? "A Mac")
        print("Open this page and check that it shows \(pairing.user_code):\n\n  \(pairing.url)\n")
        let end = Date.now.addingTimeInterval(pairing.expires_in)
        while Date.now < end {
            try await Task.sleep(for: .seconds(pairing.interval))
            guard let token = try await cloud.collect(pairing) else { continue }
            var c = Connection(server: cloud.base, token: token)
            c.account = try await c.cloud.account()
            try c.save()
            print("Connected as \(c.account?.profile?.name ?? c.account?.email ?? "you").")
            return
        }
        throw Cloud.Failure(code: "expired", message: "Nobody said yes in time. Run the command again.")

    case "account":
        let a = try await connected().cloud.account()
        let left = a.allowance
        print("\(a.profile.map { "\($0.name), \($0.url)" } ?? a.email)")
        print(
            "\(left.plan.name): \(left.picturesLeft) of \(left.plan.pictures) pictures and \(left.scriptsLeft) of \(left.plan.scripts) scripts left"
        )
        if let s = a.sharing { print("Others can read \(s.used)\(s.most.map { " of \($0)" } ?? "") comics") }

    case "disconnect":
        let c = try connected()
        try? await c.cloud.disconnect()
        Connection.forget()
        print("Disconnected.")

    default:
        guard let path = files.first else { throw Cloud.Failure(code: "usage", message: "Which comic?") }
        let c = try connected()
        let url = URL(fileURLWithPath: path)
        note("Drawing the pages and sending them")
        let book = try await c.cloud.publish(url, visibility: options["--visibility"] ?? "public", by: "The command line")
        print("\(book.new ? "Published" : "Published edition \(book.edition)"): \(book.url)")
    }
}
