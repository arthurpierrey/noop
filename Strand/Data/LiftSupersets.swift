import Foundation

/// Which program lines are done as a superset with the line after them.
///
/// A link belongs to a line's id, and lines keep their id when a program is edited, so it is stored beside
/// the database instead of in it: no migration, and a program without supersets stores nothing.
enum LiftSupersets {
    static let defaultsKey = "lift.supersetWithNext"

    static func load(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: defaultsKey) ?? [])
    }

    /// Store the links of one program. `lines` are its line ids in order, `previous` the ones it had before.
    static func save(_ links: Set<String>, lines: [String], previous: [String] = [],
                     in defaults: UserDefaults = .standard) {
        var all = load(defaults).subtracting(lines).subtracting(previous)
        all.formUnion(valid(links, in: lines))
        if all.isEmpty { defaults.removeObject(forKey: defaultsKey) }
        else { defaults.set(all.sorted(), forKey: defaultsKey) }
    }

    /// The links that mean something for `lines`: the last line has nothing after it to be linked to.
    static func valid(_ links: Set<String>, in lines: [String]) -> Set<String> {
        links.intersection(lines.dropLast())
    }

    /// The links after lines were moved or removed. Two lines stay linked when they were in the same
    /// superset and are still next to each other, so taking the middle one out joins the other two, and a
    /// line moved away leaves its superset instead of pulling a stranger into it.
    static func rearranged(_ links: Set<String>, from before: [String], to after: [String]) -> Set<String> {
        var group: [String: Int] = [:]
        var current = 0
        for (index, id) in before.enumerated() {
            if index > 0, !links.contains(before[index - 1]) { current += 1 }
            group[id] = current
        }
        return Set(zip(after, after.dropFirst()).compactMap { line, next in
            guard let a = group[line], a == group[next] else { return nil }
            return line
        })
    }
}
