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
precondition(filters.rejectComment("НЕ СПАМ!"))
let original = try s.encode()
let restored = try Settings.decode(original)
precondition(s == restored)
var invalid = s
invalid.opacity = 0
rejects { _ = try Settings.decode(invalid.encode()) }
rejects { _ = try Settings.decode(Data(repeating:32,count:1_048_577)) }
rejects { _ = try Settings.decode(Data("{}".utf8)) }
let ratherLong = "https://www.tiktok.com/@demo/video/7300000000000000000?utm_medium=x&foo=a%2Bb&_t=42#hi"
let cleaned = CleanLink.make(ratherLong)!
precondition(cleaned.absoluteString == "https://www.tiktok.com/@demo/video/7300000000000000000?foo=a%2Bb#hi")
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
