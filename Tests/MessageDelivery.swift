import Foundation

func checkMessageDelivery() throws {
    let start = Date(timeIntervalSince1970:1_780_000_000)
    let sent = start.addingTimeInterval(0.75)
    let first = ["local-1","server-1"]
    let second = ["local-2","server-2"]

    // Load the bare dictionary saved by 5.1. A list refresh must not replace
    // text the user already saw, including an edited message with the same ID.
    var displayed = MessageBook()
    precondition(displayed.record(first,thread:"a",body:"видимая версия",date:start,outgoing:false))
    let legacy = try PropertyListEncoder().encode(displayed.rows)
    var book = try MessageBook.decode(legacy)
    precondition(!book.record(["server-1"],thread:"a",body:"старая версия",date:start,outgoing:false,delivery:true))
    precondition(!book.record(first,thread:"b",body:"чужой чат",date:sent,outgoing:false,delivery:true))
    precondition(book.history("a").first?.body == "видимая версия" && book.history("b").isEmpty)
    // A recall event can arrive before the first display of the withdrawn
    // bubble. Only an existing record with the scoped server ID can change.
    precondition(!book.markRecalled(serverKey:"unknown",thread:"a"))
    precondition(!book.markRecalled(serverKey:"server-1",thread:"b"))
    precondition(book.markRecalled(serverKey:"server-1",thread:"a"))
    precondition(!book.markRecalled(serverKey:"server-1",thread:"a"))
    book = try MessageBook.decode(book.encoded())
    precondition(book.history("a").first?.recalled == true && book.history("a").first?.body == "видимая версия")
    precondition(book.rows.count == 1)

    var versions = MessageBook.Revisions()
    let batch = versions.current
    versions.clear("a")
    precondition(!versions.accepts(batch,thread:"a") && versions.accepts(batch,thread:"b"))
    let next = versions.current
    versions.clear("b")
    precondition(versions.accepts(next,thread:"a") && !versions.accepts(next,thread:"b"))
    versions.clear(nil)
    precondition(!versions.accepts(next,thread:"a") && !versions.accepts(batch,thread:"b"))
    precondition(versions.accepts(versions.current,thread:"a"))

    // The insertion can arrive before the list supplies the client-side ID.
    precondition(book.record(["server-2"],thread:"a",body:"доставлено",date:sent,outgoing:false,delivery:true))
    precondition(book.record(second,thread:"a",body:"доставлено",date:sent,outgoing:false,delivery:true))
    precondition(!book.record(second,thread:"a",body:"доставлено",date:sent,outgoing:false,delivery:true))
    precondition(!book.record(["other"],thread:"a",body:"отправлено",date:sent,outgoing:true,delivery:true))
    precondition(book.history("a").count == 2)
    precondition(book.record(second,thread:"a",body:"исправлено",date:sent,outgoing:false))
    precondition(!book.record(second,thread:"a",body:"доставлено",date:sent,outgoing:false,delivery:true))
    book = try MessageBook.decode(book.encoded())
    precondition(book.recall(["local-2"],thread:"a").0?.body == "исправлено")
    precondition(book.recall(["server-2"],thread:"a").1 == false)
    precondition(!book.record(second,thread:"a",body:"доставлено",date:sent,outgoing:false,delivery:true))

    // Clear one chat, then clear the whole history. Old rows must stay gone
    // on subsequent list redraws, on opening the chat and across a relaunch.
    let clear = start.addingTimeInterval(1)
    book.erase("a",at:clear)
    book = try MessageBook.decode(book.encoded())
    precondition(book.history("a").isEmpty && book.recall(["server-2"],thread:"a").0 == nil)
    precondition(!book.markRecalled(serverKey:"server-1",thread:"a"))
    precondition(!book.record(first,thread:"a",body:"старая версия",date:start,outgoing:false))
    precondition(!book.record(second,thread:"a",body:"доставлено",date:sent,outgoing:false,delivery:true))
    precondition(book.record(["other"],thread:"b",body:"второй аккаунт",date:sent,outgoing:false,delivery:true))
    let later = clear.addingTimeInterval(1)
    precondition(book.record(["new"],thread:"a",body:"новое",date:later,outgoing:false,delivery:true))
    book.clear(at:later)
    book = try MessageBook.decode(book.encoded())
    precondition(book.rows.isEmpty)
    precondition(!book.record(["other"],thread:"b",body:"второй аккаунт",date:sent,outgoing:false,delivery:true))
    precondition(!book.record(["new"],thread:"a",body:"новое",date:later,outgoing:false,delivery:true))
    precondition(book.record(["final"],thread:"b",body:"после очистки",date:later.addingTimeInterval(1),outgoing:false,delivery:true))
    let ahead = later.addingTimeInterval(4)
    precondition(book.record(["ahead"],thread:"a",body:"сервер спешит",date:ahead,outgoing:false,delivery:true))
    book.erase("a",at:later)
    book.clear(at:later)
    book = try MessageBook.decode(book.encoded())
    precondition(!book.record(["ahead"],thread:"a",body:"сервер спешит",date:ahead,outgoing:false,delivery:true))
    print("PASS: 5.1 history migration, incoming deduplication, visible edits, persisted per-thread and global clear")
}
