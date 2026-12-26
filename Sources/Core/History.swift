import Foundation

struct LocalMessage: Codable, Equatable, Hashable {
    let date: Date
    let from: String
    let body: String
    var deleted: Bool
}

struct History: Codable, Equatable {
    var chats: [String:[LocalMessage]] = [:]
    var locked = Set<String>()
    var unread = Set<String>()

    static func parse(_ data: Data) throws -> [String:[LocalMessage]] {
        guard data.count <= 32 * 1024 * 1024 else { throw JTError.tooLarge }
        typealias Dict = [String:Any]
        guard let root = try JSONSerialization.jsonObject(with:data) as? Dict else { throw JTError.invalid }
        var branch = root
        let names = ["Direct Messages","Direct Message","Chat History","ChatHistory","Личные сообщения","История чата","История чатов"]
        for _ in 0..<6 {
            guard let nested = names.lazy.compactMap({ branch[$0] as? Dict }).first else { break }
            branch = nested
        }
        let plain = DateFormatter()
        plain.locale = Locale(identifier:"en_US_POSIX")
        plain.calendar = Calendar(identifier:.gregorian)
        plain.timeZone = TimeZone(secondsFromGMT:0)
        plain.dateFormat = "yyyy-MM-dd HH:mm:ss"
        plain.isLenient = false
        let iso = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var result: [String:[LocalMessage]] = [:]
        var size = 0
        for (thread,value) in branch {
            guard !thread.isEmpty, thread.count <= 500, let rows = value as? [Dict] else { continue }
            for row in rows {
                guard let stamp = (row["Date"] ?? row["Дата"]) as? String, stamp.utf8.count < 64,
                      let date = plain.date(from:stamp) ?? iso.date(from:stamp) ?? fractional.date(from:stamp),
                      let from = (row["From"] ?? row["От"]) as? String, !from.isEmpty, from.count <= 500 else { continue }
                let deleted = (row["Deleted"] ?? row["Удалено"]) as? Bool == true
                let content = (row["Content"] ?? row["Содержание"] ?? row["Сообщение"]) as? String ?? ""
                guard deleted || !content.isEmpty, content.utf8.count <= 100_000 else { continue }
                size += 1
                guard size <= 100_000, result.count <= 5000 else { throw JTError.tooLarge }
                result[thread,default:[]].append(LocalMessage(date:date,from:from,body:content,deleted:deleted))
            }
        }
        guard !result.isEmpty else { throw JTError.missing }
        return result
    }

    mutating func merge(_ incoming: [String:[LocalMessage]]) throws {
        struct Stamp: Hashable {
            let date: Date
            let sender: String
            init(_ message: LocalMessage) { date = message.date; sender = message.from }
        }
        var next = self
        for (thread, additions) in incoming {
            var rows = next.chats[thread, default:[]]
            // Treat equal timestamps and equal texts as a multiset, preserving repeated messages.
            var seen: [LocalMessage:Int] = [:]
            var matches: [Stamp:[Int]] = [:]
            for (i,old) in rows.enumerated() {
                seen[old, default:0] += 1
                matches[Stamp(old),default:[]].append(i)
            }
            for item in additions {
                if seen[item,default:0] > 0 { seen[item,default:0] -= 1 }
                else if item.deleted, let possible = matches[Stamp(item)], possible.count == 1,
                        let index = possible.first, item.body.isEmpty || item.body == rows[index].body {
                    if !rows[index].deleted {
                        rows[index].deleted = true
                        next.unread.insert(thread)
                    }
                }
                else if !item.deleted, let possible = matches[Stamp(item)], possible.count == 1,
                        let index = possible.first, rows[index].deleted, rows[index].body == item.body {
                    continue
                }
                else { rows.append(item); next.unread.insert(thread) }
            }
            next.chats[thread] = rows.sorted { $0.date < $1.date }
        }
        guard next.chats.count <= 5000, next.chats.values.reduce(0, { $0 + $1.count }) <= 100_000 else { throw JTError.tooLarge }
        self = next
    }
}
