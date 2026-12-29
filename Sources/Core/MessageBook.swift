import Foundation

/// A short history of displayed text and incoming messages in the user's inbox.
/// The caller scopes each key to one account and conversation.
struct MessageBook {
    // Keep an in-flight delivery in another chat valid during a single-chat
    // wipe. Timestamps on disk protect against replays after a relaunch.
    struct Revisions: Sendable {
        private(set) var current: UInt64 = 0
        private var global: UInt64 = 0
        private var chats: [String:UInt64] = [:]
        mutating func clear(_ thread: String?) {
            current &+= 1
            if let thread { chats[thread] = current }
            else {
                global = current
                chats.removeAll()
            }
        }
        func accepts(_ revision: UInt64,thread: String) -> Bool {
            revision <= current && revision >= (chats[thread] ?? global)
        }
    }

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
    // Keep only a cutoff, never old bodies or lists of deleted message IDs.
    // A replay of the same inbox row after a restart must not undo a clear.
    private var cleared: [String:Date] = [:]
    private var clearedAll: Date?
    private struct Archive: Codable {
        let version: Int
        let rows: [String:Entry]
        let cleared: [String:Date]
        let clearedAll: Date?
    }

    static func decode(_ data: Data) throws -> MessageBook {
        let decoder = PropertyListDecoder()
        if let archive = try? decoder.decode(Archive.self,from:data) {
            guard archive.version == 1 else { throw JTError.invalid }
            var book = MessageBook(archive.rows)
            book.cleared = archive.cleared
            book.clearedAll = archive.clearedAll
            return book
        }
        // Up to Build 5.1 the file was a dictionary of entries.
        return MessageBook(try decoder.decode([String:Entry].self,from:data))
    }
    func encoded() throws -> Data {
        try PropertyListEncoder().encode(Archive(version:1,rows:rows,cleared:cleared,clearedAll:clearedAll))
    }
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
    mutating func record(_ ids: [String],thread: String,body: String,date: Date,outgoing: Bool,delivery: Bool = false) -> Bool {
        guard let first = ids.first, !first.isEmpty, !thread.isEmpty, date.timeIntervalSince1970.isFinite,
              date > (clearedAll ?? .distantPast), date > (cleared[thread] ?? .distantPast),
              !delivery || !outgoing,
              !body.isEmpty, body.utf8.count <= 4096,
              !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return false }
        let prior = lookup(ids,thread:thread)
        // A reused local ID or a conflicting server acknowledgement must never
        // overwrite another bubble or reveal somebody else's text on recall.
        if prior == nil, ids.contains(where:{ rows[$0] != nil || aliases[$0] != nil }) { return false }
        let key = prior ?? first
        let old = rows[key]
        guard old?.recalled != true, old?.outgoing == nil || old?.outgoing == outgoing else { return false }
        // A late inbox refresh must not overwrite a newer bubble or an edit.
        if delivery, let old, old.body != body || old.date != date { return false }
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
    // The inbox notification supplies an account-scoped server ID only.
    // Neither create a record nor return/copy a body in this path.
    mutating func markRecalled(serverKey: String,thread: String) -> Bool {
        guard let key = lookup([serverKey],thread:thread), rows[key]?.recalled == false else { return false }
        rows[key]?.recalled = true
        return true
    }
    func history(_ thread: String) -> [Entry] {
        rows.values.filter { $0.thread == thread }.sorted { $0.date > $1.date }
    }
    mutating func erase(_ thread: String,at date: Date = Date()) {
        guard !thread.isEmpty else { return }
        var cutoff = max(date,cleared[thread] ?? .distantPast)
        for (key,value) in rows where value.thread == thread {
            cutoff = max(cutoff,value.date)
            if let alias = value.alias, aliases[alias] == key { aliases[alias] = nil }
            rows[key] = nil
        }
        cleared[thread] = cutoff
    }
    mutating func clear(at date: Date) {
        // Server timestamps can be ahead of the device. Clearing all chats
        // must never shorten an existing per-chat cutoff or revive such rows.
        var cutoff = max(date,clearedAll ?? .distantPast)
        for value in cleared.values { cutoff = max(cutoff,value) }
        for entry in rows.values { cutoff = max(cutoff,entry.date) }
        clearedAll = cutoff
        rows.removeAll()
        aliases.removeAll()
        cleared.removeAll()
    }
}
