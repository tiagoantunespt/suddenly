import Foundation

/// The people somebody makes comics about. They stay on this Mac, so nobody has to be cut out of a photo twice.
public struct People: Sendable {
    public struct Person: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var name: String, role: String, look: String
        /// Their cut-outs, as files next to the list.
        public var photos: [String]
        public var used: Date
    }

    public let folder: URL
    /// More than this of anybody is no use to anyone.
    static let mostPhotos = 6

    public init(_ folder: URL = Self.standard) { self.folder = folder }

    public static var standard: URL {
        #if DEBUG
        // Rehearsals have people of their own.
        if let path = ProcessInfo.processInfo.environment["SUDDENLY_HOME"] {
            return URL(fileURLWithPath: path).appendingPathComponent("People")
        }
        #endif
        return URL.applicationSupportDirectory.appendingPathComponent("Suddenly/People")
    }

    private var list: URL { folder.appendingPathComponent("people.json") }
    private func file(_ photo: String) -> URL { folder.appendingPathComponent(photo) }

    /// Whoever was in a comic last comes first.
    public func all() -> [Person] {
        guard let data = try? Data(contentsOf: list), let found = try? JSONDecoder().decode([Person].self, from: data) else { return [] }
        return found.sorted { $0.used > $1.used }
    }

    /// Their picture to know them by.
    public func portrait(_ p: Person) -> Data? { p.photos.first.flatMap { try? Data(contentsOf: file($0)) } }

    /// Keeps everybody who has a photo. Somebody is the same person as before when it is the same photo: every family has a DAD.
    public func remember(_ cast: [CastMember], from store: AssetStore) throws {
        let new = cast.filter { !$0.photos.isEmpty }
        guard !new.isEmpty else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var all = all()
        for m in new {
            for id in m.photos.prefix(Self.mostPhotos) where !FileManager.default.fileExists(atPath: file(id).path) {
                try store.data(id)?.write(to: file(id), options: .atomic)
            }
            let k = all.firstIndex { !Set($0.photos).isDisjoint(with: m.photos) }
            var p = k.map { all.remove(at: $0) } ?? Person(id: UUID(), name: "", role: "", look: "", photos: [], used: .now)
            p.name = m.name
            p.used = .now
            if !m.role.isEmpty { p.role = m.role }
            if !m.look.isEmpty { p.look = m.look }
            p.photos = Array((m.photos + p.photos.filter { !m.photos.contains($0) }).prefix(Self.mostPhotos))
            all.append(p)
        }
        try write(all)
    }

    /// Somebody from an earlier comic, ready to be in this one.
    public func member(_ p: Person, into store: AssetStore) -> CastMember {
        CastMember(
            name: p.name, look: p.look, role: p.role, photos: p.photos.compactMap { (try? Data(contentsOf: file($0))).flatMap(store.add) })
    }

    public func forget(_ id: UUID) throws { try write(all().filter { $0.id != id }) }
    public func forgetEverybody() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    private func write(_ people: [Person]) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(people).write(to: list, options: .atomic)
        // Photos nobody goes by any more are gone for good.
        let used = Set(people.flatMap(\.photos) + [list.lastPathComponent])
        for old in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !used.contains(old) {
            try? FileManager.default.removeItem(at: file(old))
        }
    }
}

// MARK: Who is who

extension AssetStore {
    /// Everybody in a photo on somebody's desk, cut out of it and added here. The photo itself stays there.
    /// Empty when nobody stands out, nil when it can't be opened.
    public func people(in photo: String, on desk: AssetStore) -> [Comic.Found]? {
        guard let image = desk.image(photo) else { return nil }
        var found = SceneReader.figures(in: image).compactMap { f in
            add(f.image).map { Comic.Found(asset: $0, isPet: f.isPet, height: f.height) }
        }
        // A picture without a background is somebody already, whatever else it is.
        if found.count < 2, desk.comesCutOut(photo) {
            adopt(photo, from: desk)
            found = [Comic.Found(asset: photo, isPet: found.first?.isPet ?? false)]
        }
        // Whoever needs them next won’t have to wait.
        for f in found {
            _ = scene(f.asset)
            _ = extent(f.asset)
        }
        return found
    }
}

extension Comic {
    /// Somebody found in a photo, already added to the comic's pictures.
    public struct Found: Equatable, Sendable {
        public var asset: String, isPet: Bool, height: Double
        public init(asset: String, isPet: Bool = false, height: Double = 1) {
            self.asset = asset
            self.isPet = isPet
            self.height = height
        }

        /// Tells people apart in a photo they are all in: animals are animals, and of the others the tall ones are the grown-ups.
        /// nil for whoever there is nobody left for.
        static func match(_ meant: [CastMember], in found: [Found]) -> [Found?] {
            if meant.count == 1, found.count == 1 { return found }
            var pets = found.filter(\.isPet)
            var people = found.filter { !$0.isPet }.sorted { $0.height > $1.height }
            var out = [Found?](repeating: nil, count: meant.count)
            for i in meant.indices where meant[i].build == .pet && !pets.isEmpty { out[i] = pets.removeFirst() }
            for i in meant.indices where meant[i].build == .grown && !people.isEmpty { out[i] = people.removeFirst() }
            for i in meant.indices where meant[i].build == .child && !people.isEmpty { out[i] = people.removeLast() }
            return out
        }
    }

    /// Finds a place in the cast for everybody in one photo: animals play animals, and of several people the tall ones are the grown-ups.
    /// Whoever there is no part for joins the cast. Returns their names, in the order of `found`.
    @discardableResult
    public mutating func seat(_ found: [Found]) -> [String] {
        var names = [String](repeating: "", count: found.count)
        let people = found.indices.filter { !found[$0].isPet }.sorted { found[$0].height > found[$1].height }
        // One person alone could be anybody, so they get the first part that is free.
        for k in found.indices.filter({ found[$0].isPet }) + people {
            let f = found[k]
            let open = cast.indices.filter { cast[$0].photos.isEmpty }
            // The same photo is the same person.
            if let there = cast.first(where: { $0.photos.contains(f.asset) }) {
                names[k] = there.name
                continue
            }
            let fits = open.filter { (cast[$0].build == .pet) == f.isPet }
            let order: [Int] =
                f.isPet || people.count < 2
                ? fits : fits.sorted { (cast[$0].build == .child ? 1 : 0, $0) < (cast[$1].build == .child ? 1 : 0, $1) }
            if let i = order.first {
                cast[i].photos = [f.asset]
                names[k] = cast[i].name
            } else {
                names[k] = join(CastMember(name: "", role: f.isPet ? "a pet" : "a friend", photos: [f.asset]))
            }
        }
        return names
    }

    /// Somebody from another comic takes over from one of the `stand-ins`, whose part they play from now on. Without one like them they join.
    @discardableResult
    public mutating func invite(_ m: CastMember, for standIns: [String] = []) -> String {
        if let there = cast.first(where: { !Set($0.photos).isDisjoint(with: m.photos) }) { return there.name }
        let free = cast.indices.filter {
            standIns.contains(cast[$0].name) && cast[$0].photos.isEmpty && (cast[$0].build == .pet) == (m.build == .pet)
        }
        guard let i = free.first(where: { cast[$0].build == m.build }) ?? free.first else { return join(m) }
        let old = cast[i]
        let name = member(m.name) == nil || m.name == old.name ? m.name : old.name
        cast[i] = CastMember(name: old.name, look: m.look, role: old.role, photos: m.photos, player: m.player ?? old.player)
        rename(old.name, to: name)
        return name
    }

    /// Adds somebody, under a name nobody else has.
    @discardableResult
    public mutating func join(_ m: CastMember) -> String {
        var m = m
        let spare =
            m.build == .pet
            ? ["BISCUIT", "PEPPER", "WAFFLES", "PICKLE"]
            : m.build == .child ? ["MIA", "LEO", "ZOE", "BEN", "IDA"] : ["ALEX", "SAM", "ROBIN", "KIM", "JO", "CHARLIE"]
        let wanted = m.name.isEmpty ? spare : [m.name]
        m.name = wanted.first { member($0) == nil } ?? (2...).lazy.map { "\(wanted[0]) \($0)" }.first { member($0) == nil }!
        cast.append(m)
        return m.name
    }
}
