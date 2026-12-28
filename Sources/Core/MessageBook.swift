import Foundation

/// A short history of rendered text. The keys are scoped to one account and
/// conversation by the caller. A server ID can arrive after the local bubble.
struct MessageBook {
    struct Entry: Codable, Equatable, Sendable {
        let body: String
        let date: Date
        let thread: String
        var recalled: Bool
        var outgoing: Bool?
        var alias: String?
    }
    private(set) var rows: [String:Entry]
    private var aliases: [String:String]
    init(_ values: [String:Entry] = [:]) {
        rows = values
        aliases = [:]
        for (id,entry) in values {
            if let alias = entry.alias { aliases[alias] = id }
        }
    }
    private func lookup(_ ids: [String],thread: String) -> String? {
        for id in ids {
            let key = aliases[id] ?? id
            if rows[key]?.thread == thread { return key }
        }
        return nil
    }
    mutating func record(_ ids: [String],thread: String,body: String,date: Date,outgoing: Bool) -> Bool {
        guard let first = ids.first, !first.isEmpty, !thread.isEmpty, !body.isEmpty, body.utf8.count <= 4096,
              !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        let key = lookup(ids,thread:thread) ?? first
        let old = rows[key]
        guard old?.recalled != true, old == nil || old?.thread == thread else { return false }
        let alias = ids.first { $0 != key && !$0.isEmpty } ?? old?.alias
        if let alias, let collision = aliases[alias], collision != key { return false }
        let next = Entry(body:body,date:date,thread:thread,recalled:false,outgoing:outgoing,alias:alias)
        if old == next { return false }
        if let prior = old?.alias, alias != prior { aliases[prior] = nil }
        rows[key] = next
        if let alias { aliases[alias] = key }
        if rows.count > 1500 {
            let oldest = rows.sorted { $0.value.date < $1.value.date }.prefix(rows.count - 1400)
            for (key,value) in oldest {
                if let alias = value.alias { aliases[alias] = nil }
                rows.removeValue(forKey:key)
            }
        }
        return true
    }
    mutating func recall(_ ids: [String],thread: String) -> (Entry?,Bool) {
        guard let key = lookup(ids,thread:thread) else { return (nil,false) }
        let changed = rows[key]?.recalled != true
        rows[key]?.recalled = true
        return (rows[key],changed)
    }
    func history(_ thread: String) -> [Entry] {
        rows.values.filter { $0.thread == thread }.sorted { $0.date > $1.date }
    }
    mutating func erase(_ thread: String) {
        self = MessageBook(rows.filter { $0.value.thread != thread })
    }
}
