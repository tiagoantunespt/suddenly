import Foundation

/// How a comic gets made together with somebody. It comes with the tools, so nobody has to install a skill as well.
enum Playbook {
    static let text = """
        How to make a comic with somebody, from start to finish. They tell you the story. You do the rest with these tools, and they watch the pages fill in.

        1. ASK WHAT ONLY THEY KNOW
        Skip whatever they told you already. If something here is still open, ask about it in one message: four short questions at most, each with a suggestion they can just say yes to. If you have a way to ask with choices to pick from, use it.
        - Who is in it? Names, and who they are to each other. They can look like themselves: that takes a photo of each, as a file on this Mac. You can't pass on a picture that only exists in the chat. Ask where the file is.
        - What happens? One sentence will do, best with something that goes wrong. True details make it theirs: what somebody always says, where it was.
        - Who will read it? A child at bedtime, a class, old friends. It sets the tone.
        - How long? Suggest two pages.
        Ask once, not in rounds. “Surprise me”, or no answer to a question, means you decide. Don't ask about files, tools, layouts or balloons: that is your part. Settle small things yourself and say at the end what you chose.
        If a comic is named or open already, read_comic comes first, then look_at with cast true. What is in it has been decided.

        2. WRITE THE SCRIPT
        - Four or five panels on a page. The first shows where we are, the last makes you turn the page, and the very last one lands: a joke, a hug, a surprise.
        - One thing happens in a panel. Say what a camera would see: who, where, how close, how they feel. “Close on Mia. The kitchen at night. She is worried.” The cast is placed from these words.
        - One or two balloons in a panel, fifteen words at most in each. Leave a panel or two silent. A caption never says what the picture shows already.
        - Everybody wants something, and talks in a way of their own. For small children: short sentences, a line that comes back, a calm end.
        - A story to be read aloud is better as a storybook (storybook true): one panel on each of eight to sixteen pages, and one to three sentences of CAPTION that go on from the page before. They are set under the picture. Keep balloons for the odd line.

        3. MAKE IT
        make_comic with the script, and everybody in characters: role (the dad, a girl, a dog), look (age, hair, clothes, colors) and photos. If the comic is there already, write_script.

        4. FILL THE PANELS
        - stage_cast first. It is free and quick, and everybody looks the same all the way through: cut out of their photos, or played by drawn actors, in one of these places: \(Place.allCases.map(\.rawValue).joined(separator: ", ")).
        - A drawn actor has hair and clothes of its own. If how somebody looks matters and there is no photo, draw that person yourself, the same way in every panel.
        - What it can't show, a dragon say, or a place that isn't on the list, you draw as SVG with add_pictures. Draw it without the cast, then call stage_cast for that panel to have them stand in front.
        - draw_panels has an image model paint, and uses up pictures they pay for. You can offer it. Don't start it unasked.

        5. LOOK AND FIX
        look_at every page, the way a reader would. Are there words over faces? Is anybody in the wrong panel, or cut off? Does the picture show what the script says? Is each line said by the right mouth? Fix it and look again, until you would show it to a friend.

        6. HAND IT OVER
        It is open in Suddenly. Say what it is called and what happens in it, in a sentence or two, and what you decided yourself. Offer two or three things you could change, or a cover if it is longer than a page: change_pages, cover and back_cover, once the panels are filled. Export or publish only when they ask.

        NEVER
        - open or write a .suddenly file yourself, or steer the app with the mouse. These tools are the way in, and whatever they do can be undone.
        - ask them to cut panels, place balloons or save. You can do all of it.
        - stop at a script in the chat. They came for the comic.
        """
}

extension AgentServer {
    /// The same tools from a terminal, one at a time, for an agent that can run commands but was never connected.
    /// No arguments gets it told how.
    public static func once(
        _ arguments: [String], input: () -> String = { String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) }
    ) async -> (text: String, worked: Bool) {
        let me = "\"\(Bundle.main.executablePath ?? CommandLine.arguments[0])\" agent"
        guard let name = arguments.first, name != "help" || arguments.count > 1 else {
            return (
                """
                Suddenly is a comic maker for this Mac. These commands make and change real comics, and the person sees each change in the app as you make it.

                  \(me) <tool> '<JSON>'     Use a tool. A dash instead of the JSON reads it from standard input: best for scripts and drawings.
                  \(me) help <tool>         What a tool takes

                Name the comic by its path every time. Pictures come back as files: open them to see them.

                Tools
                \(Tools.all.filter { $0.name != "start_here" }.map { "  \($0.name): \($0.about.prefix { $0 != "." })." }.joined(separator: "\n"))

                \(Playbook.text)
                """, true
            )
        }
        let wanted = name == "help" ? arguments[1] : name
        guard let tool = Tools.all.first(where: { $0.name == wanted }) else {
            return ("There is no tool called \(wanted). There is \(Tools.all.map(\.name).joined(separator: ", ")).", false)
        }
        if name == "help" {
            let takes =
                (try? JSONSerialization.data(
                    withJSONObject: tool.listing["inputSchema"] ?? [:], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
                .map { String(decoding: $0, as: UTF8.self) } ?? ""
            return ("\(tool.name): \(tool.about)\n\nIt takes this, as JSON:\n\(takes)", true)
        }
        let text = arguments.count > 1 ? arguments[1] == "-" ? input() : arguments[1] : "{}"
        guard let raw = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
            return ("That isn't a JSON object. \(me) help \(wanted) shows what it takes.", false)
        }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("suddenly-looks-\(UUID().uuidString.prefix(8))")
            var out: [String] = []
            for (n, c) in try await tool.run(Bench(), tool.tidied(raw), { _, _ in }).enumerated() {
                switch c {
                case .text(let t): out.append(t)
                case .picture(let d):
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let file = folder.appendingPathComponent("\(n).jpg")
                    try d.write(to: file)
                    out.append("Picture: \(file.path)")
                }
            }
            return (out.joined(separator: "\n"), true)
        } catch { return (explain(error), false) }
    }
}
