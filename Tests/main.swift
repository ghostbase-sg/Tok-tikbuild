import Foundation

func rejects(_ test: () throws -> Void) {
    do { try test(); fatalError("Expected validation error") } catch { }
}
var s = Settings()
s[.profiles] = true
s[.active] = true
precondition(s.wantsPrivacy.isEmpty)
s[.ghost] = true
precondition(s.wantsPrivacy == [.profiles,.active])
s[.ghost] = false
precondition(s[.profiles] && s[.active] && s.wantsPrivacy.isEmpty)
s[.tags] = ["#Лето", "#лето", "  ", "Go_1"]
s[.words] = [" some WORD "]
s[.authors] = ["@Sam"]
s[.exceptions] = ["@anna"]
s[.reposts] = true
s[.ads] = true
s[.commentWords] = ["не спам"]
let filters = FilterRules(s)
func reason(_ text:String, _ by:String? = nil, _ types:Set<Flag> = [], _ reposter:String? = nil) -> String? {
    filters.reason(FeedItem(labels:[text],author:by,reposter:reposter,kinds:types))
}
precondition(s[.tags].count == 2)
precondition(reason("Some word here") == "words")
precondition(reason("😎#ЛЕТО!") == "tags" && reason("#летом") == nil && reason("#go_1") != nil)
precondition(reason("hi","sam") == "authors" && reason("hi","samantha") == nil)
precondition(reason("ok",nil,[.reposts],"ANNA") == nil)
precondition(reason("ok",nil,[.reposts],"Alice") == "reposts")
precondition(reason("ok",nil,[.reposts]) == nil)
precondition(reason("ok",nil,[.ads,.reposts],"anna") == "ads")
let repost = FeedItem(labels:[],kinds:[.reposts],reposterID:"9",reposters:["@abc","@Friend"])
var except = s
except[.exceptions] = ["friend"]
precondition(FilterRules(except).reason(repost) == nil)
except[.exceptions] = ["9"]
precondition(FilterRules(except).reason(repost) == nil)
except[.exceptions] = ["other"]
precondition(FilterRules(except).reason(repost) == "reposts")
precondition(filters.rejectComment("НЕ СПАМ!"))
let original = try s.encode()
let restored = try Settings.decode(original)
precondition(s == restored)
var invalid = s
invalid.pinned = [.posts]
rejects { _ = try Settings.decode(invalid.encode()) }
invalid.pinned = [.favorite,.favorite]
rejects { _ = try Settings.decode(invalid.encode()) }
invalid.pinned = nil
invalid.opacity = 0
rejects { _ = try Settings.decode(invalid.encode()) }
rejects { _ = try Settings.decode(Data(repeating:32,count:1_048_577)) }
rejects { _ = try Settings.decode(Data("{}".utf8)) }
let ratherLong = "https://www.tiktok.com/@demo/video/7300000000000000000?utm_medium=x&foo=a%2Bb&_t=42#hi"
let cleaned = CleanLink.make(ratherLong)!
precondition(cleaned.absoluteString == "https://www.tiktok.com/@demo/video/7300000000000000000?foo=a%2Bb#hi")
let photoLink = "https://www.tiktok.com/@demo/photo/98765?share_user_id=78&%75_code=12&photo_id=2&share_scene=1&sender_user_sec_id=xyz&source=h5&foo=a%2Bb"
precondition(CleanLink.make(photoLink)?.absoluteString == "https://www.tiktok.com/@demo/photo/98765?photo_id=2&source=h5&foo=a%2Bb")
for bad in ["https://evil.test/?tiktok.com", "https://faketiktok.com", "http://tiktok.com", "https://x@tiktok.com", "file:///tmp/foo", "https://tiktok.com.evil.test"] {
    precondition(CleanLink.make(bad) == nil)
}
precondition(Recognition.command("отписаться",inComments:false) == .unfollow)
precondition(Recognition.command("Like",inComments:true) == .likeComment)
precondition(Recognition.command("Unlike",inComments:true) == nil)
precondition(Recognition.command("Send",inComments:false) == nil)
precondition(Recognition.numeric("123.5K") && !Recognition.numeric("123 views"))
let item = Recognition.feed(["@anna reposted","@Tom","AI-generated","some words"])
precondition(item.reposter == "@anna" && item.author == "@tom")
precondition(item.kinds == [.ai,.reposts])
precondition(Recognition.feed(["an ad for my live show"]).kinds.isEmpty)
precondition(Recognition.overlay("Comments, 23") == .comments)
precondition(Recognition.counter(for:.comments) == .commentCount)
print("PASS: screen policy and ambiguous action rejection")
for link in ["http://www.tiktok.com/file","https://tiktok.com.evil.com/movie","https://u@tiktok.com/","https://tiktok.com:8000/","https://evilcdn.com/"] {
    precondition(!MyPost.allowed(URL(string:link)!))
}

// Saved Build 4 preferences must remain readable on upgrade.
let build4 = Data(##"{"schema":1,"language":"ru","enabled":["saveMedia","profiles"],"lists":{"tags":["#жара"]},"accent":"rose","mine":"system","others":"circle","myRadius":0.3,"otherRadius":0.3,"opacity":1,"speed":1.5}"##.utf8)
var upgraded = try Settings.decode(build4)
precondition(upgraded.hasPostMenu && upgraded[.tags] == ["#жара"] && upgraded.others == .circle && upgraded.saveTo == nil)
precondition(upgraded.tabIcons == nil)
upgraded.tabIcons = .outline
let roundTrip = try Settings.decode(upgraded.encode())
precondition(roundTrip.tabIcons == .outline)
upgraded[.exactWords] = true
upgraded[.words] = ["чай","no thanks"]
upgraded[.alwaysShow] = ["@friend"]
upgraded[.mutedCommenters] = ["@muted"]
upgraded.minSeconds = 12
upgraded.maxSeconds = 80
let exact = FilterRules(upgraded)
precondition(exact.reason(.init(labels:["случай"],kinds:[])) == nil)
precondition(exact.reason(.init(labels:["чайник, чай!"],kinds:[])) == "words")
precondition(exact.reason(.init(labels:["no thanks."],author:"Friend",kinds:[])) == nil)
precondition(exact.reason(.init(labels:[],kinds:[],duration:11)) == "minSeconds")
precondition(exact.reason(.init(labels:[],kinds:[],duration:80)) == nil)
precondition(exact.reason(.init(labels:[],kinds:[],duration:80.1)) == "maxSeconds")
precondition(exact.rejectComment("OK",author:"muted"))
var mixed = Settings()
mixed[.commentWords] = ["чай","кино вечером","кино завтра","x!да","да","café","🐱"]
mixed[.exactWords] = true
var indexed = FilterRules(mixed)
precondition(!indexed.rejectComment("чайник, кинотеатр, дача, _чай_"))
precondition(indexed.rejectComment("ЧАЙ!") && indexed.rejectComment("Кино вечером?"))
precondition(indexed.rejectComment("xx!да") && indexed.rejectComment("cafe\u{301} ☕️"))
precondition(indexed.rejectComment("— 🐱!"))
mixed[.exactWords] = false
indexed.update(mixed)
precondition(indexed.rejectComment("чайник"))
mixed[.commentWords] = ["какао"]
indexed.update(mixed)
precondition(!indexed.rejectComment("чай") && indexed.rejectComment("КАКАО"))
mixed[.commentWords] = []
indexed.update(mixed)
precondition(!indexed.rejectComment("какао"))
upgraded.minSeconds = 81
rejects { _ = try Settings.decode(upgraded.encode()) }
precondition(!Settings().changesFeed && !Settings().changesComments && !Settings().changesChat)
var editing = Settings()
editing[.noDouble] = true
precondition(!editing.tracksCurrentPost)
editing[.noShift] = true
precondition(editing.tracksCurrentPost && editing.changesComments && !editing.changesCommentCells)
editing[.searchComments] = true
precondition(!editing.changesCommentCells)
editing[.blockMedia] = true
editing[.blockedImages] = [String(repeating:"0",count:64),"s-abc"]
indexed.update(editing)
precondition(editing.changesCommentCells && indexed.hasLegacyArtwork && indexed.blockedArt.count == 2)
editing[.blockedImages] = ["s-abc"]
indexed.update(editing)
precondition(!indexed.hasLegacyArtwork && indexed.blockedArt == ["s-abc"])
let raw = "https://v1.tiktokcdn.com/path?arg=%2F&x=3"
let mirror = MediaSource([raw,raw,"http://example.org/a","https://v2.tiktokcdn.com/file"],kind:.video)!
precondition(mirror.mirrors.count == 2 && mirror.mirrors.first!.absoluteString == raw)
let originOnly = MediaSource(Array(repeating:"",count:24) + [raw],kind:.video)
precondition(originOnly?.mirrors == [URL(string:raw)!])
let ordinary = MediaSource(["https://v3.tiktokcdn.com/file"],kind:.video)!
func variants(_ allowed: Bool?,_ restriction: Int?,_ blocked: Bool,_ clean: Bool?,_ mark: Bool?,_ audio: Bool?) -> VideoRenditions {
    let policy = PostPermission(allow:allowed,restriction:restriction,blocked:blocked,clean:clean,creatorMark:mark,audio:audio)
    return VideoRenditions(permission:policy,clean:mirror,standard:ordinary,h264:nil)
}
for denied in [variants(nil,0,false,true,false,true),variants(true,nil,false,true,false,true),
               variants(true,1,false,true,false,true),variants(true,0,true,true,false,true)] {
    precondition(denied.select(.best) == nil && !denied.canExportAudio)
}
for restricted in [variants(true,0,false,false,false,nil),variants(true,0,false,true,true,false),
                   variants(true,0,false,true,nil,nil)] {
    precondition(restricted.select(.clean) == nil && restricted.select(.best)?.file == ordinary && !restricted.canExportAudio)
}
let both = variants(true,0,false,true,false,true)
precondition(both.select(.clean)?.file == mirror && both.select(.best)?.clean == true && both.select(.standard)?.file == ordinary)
precondition(MediaSource.fileType(Array("....ftypisom".utf8),kind:.video) == "mp4")
precondition(MediaSource.fileType(Array("....ftypheic".utf8),kind:.video) == nil)
precondition(MediaSource.fileType(Array("....ftypheic".utf8),kind:.image) == "heic")
precondition(MediaSource.fileType(Array("<html>404 not found".utf8),kind:.image) == nil)
print("PASS: Build 4 import, creator exceptions, duration boundaries, permission and rendition selection")

// A public resolver can send many encodings of one post. Never confuse the
// ordinary "download" entry or a different post with the selected clean file.
func checkPublicVideo() throws {
    let id = "7412345678901234567"
    let link = "https://www.tiktok.com/@jt_example/video/\(id)"
    let original = PublicVideo(postID:id,shareLink:URL(string:link+"?sender_id=123#share")!,duration:12)!
    precondition(original.url.absoluteString == link)
    for bad in ["https://vm.tiktok.com/x",link+"1",link+"/extra",
                "https://www.tiktok.com.e.invalid/@jt_example/video/\(id)",
                "https://www.tiktok.com/@jt_example/photo/\(id)"] {
        precondition(PublicVideo(postID:id,shareLink:URL(string:bad)!,duration:12) == nil)
    }
    let first = "https://v1.tiktokcdn.com/video/one"
    let second = "https://v2.tiktokcdn.com/video/one"
    let small = "https://v1.tiktokcdn.com/video/low"
    let wrong = "https://v1.tiktokcdn.com/video/ordinary"
    func item(_ source: String, _ w: Int = 1080,_ h: Int = 1920) -> [String:Any] {
        ["quality":"\(h)p","width":w,"height":h,"url":source,"mimeType":"video/mp4",
         "container":"mp4","bitrate":2400000,"size":3600000]
    }
    var flagged = item("https://v1.tiktokcdn.com/video/marked",1440,2560)
    flagged["watermark"] = true
    let variants = [item(first),item(second),item(first),item(small,720,1280),flagged,item(wrong),
                    ["quality":"download","url":wrong],item("https://unrelated.invalid/video/one")]
    func payload(_ clip: Any,_ data: [[String:Any]],_ ms: Int = 12000) throws -> Data {
        let media: [String:Any] = ["type":"video","durationMs":ms,"variants":data]
        let post: [String:Any] = ["id":clip,"url":link,"source":"tiktok","media":[media]]
        return try JSONSerialization.data(withJSONObject:["ok":true,"data":post])
    }
    let preferred = try original.choices(from:payload(id,variants),size:.source)
    precondition(preferred.count == 2 && preferred[0].mirrors.map(\.absoluteString) == [first,second])
    let capped = try original.choices(from:payload(id,variants),size:.hd720)
    precondition(capped.first?.mirrors.first?.absoluteString == small)
    rejects { _ = try original.choices(from:payload("7412345678901234566",variants),size:.source) }
    rejects { _ = try original.choices(from:payload(UInt64(id)!,variants),size:.source) }
    rejects { _ = try original.choices(from:payload(id,variants,32101),size:.source) }
    rejects { _ = try original.choices(from:payload(id,[flagged]),size:.source) }
    rejects { _ = try original.choices(from:payload(id,[item(first+"?watermark=1")]),size:.source) }
    rejects { _ = try original.choices(from:Data(count:524289),size:.source) }
}
try checkPublicVideo()
print("PASS: public URL minimization, carousel/ID rejection, clean variant selection and mirror grouping")

let viewer = PrivacyControl.recognize("История просмотров",page:"Зрители",subtitle:nil)
precondition(viewer == .viewers)
precondition(PrivacyControl.recognize("История просмотров",page:"Центр активности",subtitle:nil) == nil)
precondition(PrivacyControl.recognize("Статус „Прочитано“",page:nil,subtitle:nil) == .read)
precondition(PrivacyControl.recognize("Статус «Прочитано»",page:nil,subtitle:nil) == .read)
precondition(PrivacyControl.recognize("Viewer history",page:nil,subtitle:nil) == .viewers)
precondition(PrivacyControl.recognize("Watch history",page:nil,subtitle:nil) == nil)
let rootPrivacy = IndexPath(indexes:[1,0]), directPrivacy = IndexPath(indexes:[2,4])
let sections = [rootPrivacy:"конфиденциальность",directPrivacy:"зрители"]
precondition(PrivacyControl.posts.destination(in:sections,includeParent:true) == directPrivacy)
precondition(PrivacyControl.read.destination(in:sections,includeParent:true) == rootPrivacy)
precondition(PrivacyControl.read.destination(in:sections,includeParent:false) == nil)
precondition(PrivacyControl.active.destination(in:[rootPrivacy:"activity status",directPrivacy:"activity status"],includeParent:true) == nil)
var ghost = Settings()
ghost[.profiles] = true
ghost[.ghost] = true
precondition(viewer?.requested(in:ghost) == false && PrivacyControl.profiles.requested(in:ghost))
ghost[.posts] = true
precondition(viewer?.requested(in:ghost) == true)
ghost[.ghost] = false
precondition(viewer?.requested(in:ghost) == false && ghost[.profiles] && ghost[.posts])
print("PASS: privacy switch scope, Russian punctuation, merged viewer history and unrelated watch history")

var history = MessageBook()
let date = Date(timeIntervalSince1970:1_780_000_000)
precondition(history.record(["local"],thread:"a",body:"Показанный текст",date:date,outgoing:true))
precondition(history.record(["local","server"],thread:"a",body:"Показанный текст",date:date,outgoing:true))
precondition(history.rows.count == 1)
precondition(!history.record(["local","unexpected"],thread:"a",body:"stale",date:date,outgoing:true))
precondition(history.recall(["local","unexpected"],thread:"a").0 == nil)
precondition(history.record(["another"],thread:"a",body:"Другое сообщение",date:date.addingTimeInterval(-1),outgoing:false))
precondition(history.recall(["local","another"],thread:"a").0 == nil)
let data = try PropertyListEncoder().encode(history.rows)
var afterLaunch = MessageBook(try PropertyListDecoder().decode([String:MessageBook.Entry].self,from:data))
precondition(afterLaunch.recall(["server"],thread:"b").0 == nil)
precondition(afterLaunch.recall(["server"],thread:"a").0?.body == "Показанный текст")
precondition(afterLaunch.recall(["local"],thread:"a").1 == false)
precondition(!afterLaunch.record(["server"],thread:"a",body:"Message removed",date:date,outgoing:true))
precondition(afterLaunch.history("a").first?.recalled == true)
precondition(afterLaunch.record(["other"],thread:"b",body:"Other message",date:date,outgoing:false))
afterLaunch.erase("a")
precondition(afterLaunch.history("a").isEmpty && afterLaunch.history("b").count == 1)
precondition(afterLaunch.recall(["server"],thread:"a").0 == nil)
print("PASS: text recall across a server ID change, scoped history, relaunch and per-chat erase")
