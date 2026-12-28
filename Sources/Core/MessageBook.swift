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
        var conflicts = Set<String>()
        for (id,entry) in values {
            guard let alias = entry.alias, !alias.isEmpty, values[alias] == nil, !conflicts.contains(alias) else { continue }
            if aliases[alias] != nil {
                conflicts.insert(alias)
                aliases[alias] = nil
            } else { aliases[alias] = id }
        }
    }
    private func lookup(_ ids: [String],thread: String) -> String? {
        var found: String?
        for id in ids {
            let key = aliases[id] ?? id
            guard let row = rows[key] else { continue }
            guard row.thread == thread, found == nil || found == key else { return nil }
            found = key
        }
        if let found, let alias = rows[found]?.alias,
           ids.contains(where:{ !$0.isEmpty && $0 != found && $0 != alias }) { return nil }
        return found
    }
    mutating func record(_ ids: [String],thread: String,body: String,date: Date,outgoing: Bool) -> Bool {
        guard let first = ids.first, !first.isEmpty, !thread.isEmpty, date.timeIntervalSince1970.isFinite,
              !body.isEmpty, body.utf8.count <= 4096,
              !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        let prior = lookup(ids,thread:thread)
        // A reused local ID or a conflicting server acknowledgement must never
        // overwrite another bubble or reveal somebody else's text on recall.
        if prior == nil, ids.contains(where:{ rows[$0] != nil || aliases[$0] != nil }) { return false }
        let key = prior ?? first
        let old = rows[key]
        guard old?.recalled != true, old?.outgoing == nil || old?.outgoing == outgoing else { return false }
        let alias = ids.first { $0 != key && !$0.isEmpty } ?? old?.alias
        if let alias, rows[alias] != nil || (old?.alias != nil && old?.alias != alias) { return false }
        let next = Entry(body:body,date:date,thread:thread,recalled:false,outgoing:outgoing,alias:alias)
        if old == next { return false }
        rows[key] = next
        if let alias { aliases[alias] = key }
        if rows.count > 1500 {
            let oldest = rows.sorted { $0.value.date < $1.value.date }.prefix(rows.count - 1400)
            for (key,value) in oldest {
                if let alias = value.alias, aliases[alias] == key { aliases[alias] = nil }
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
