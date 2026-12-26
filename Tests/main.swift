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
precondition(CleanLink.postDate(cleaned) != nil)
for bad in ["https://evil.test/?tiktok.com", "https://faketiktok.com", "http://tiktok.com", "https://x@tiktok.com", "file:///tmp/foo", "https://tiktok.com.evil.test"] {
    precondition(CleanLink.make(bad) == nil)
}
let json = #"{"Direct Messages":{"Chat History":{"ChatHistory":{"Chat with A":[{"From":"A","Date":"2025-03-02 12:00:00","Content":"Hi"},{"From":"A","Date":"2025-03-02 12:00:00","Content":"Hi"},{"From":"B","Date":"2024-01-02T03:04:05Z","Deleted":true}]}}}}"#
let imported = try History.parse(Data(json.utf8))
var archive = History()
try archive.merge(imported)
archive.locked.insert("Chat with A")
archive.unread.removeAll()
try archive.merge(imported)
precondition(archive.unread.isEmpty && archive.locked.count == 1)
precondition(archive.chats["Chat with A"]?.count == 3 && archive.chats["Chat with A"]?[0].deleted == true)
rejects { _ = try History.parse(original) }
print("PASS: privacy, feed, lists, settings, links, history")
precondition(!Settings().needsHost)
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
let postsData = #"{"Post":{"Posts":{"PostList":[{"Date":"2025-03-20 18:20:17","Title":"A","Link":"https://www.tiktok.com/media","Location":"L","Likes":17},{"Date":"2025-01-03","Link":"file:///tmp/other"}]}}}"#
let posts = try MyPost.parse(Data(postsData.utf8))
precondition(posts.count == 2 && posts[0].assets.count == 1 && posts[1].assets.isEmpty)
precondition(posts[0].country.isEmpty && posts[0].location == "L" && posts[0].likes == "17")
for link in ["http://www.tiktok.com/file","https://tiktok.com.evil.com/movie","https://u@tiktok.com/","https://tiktok.com:8000/","https://evilcdn.com/"] {
    precondition(!MyPost.allowed(URL(string:link)!))
}
print("PASS: user-export posts, explicit country and download boundaries")
let stats = Recognition.statistics(["23 likes, 4 comments","Просмотров: 305","Today 11:30","2026"])
precondition(stats == ["heart.fill":"23","bubble.left.fill":"4","play.fill":"305"])
precondition(Recognition.statistics(["12","summary of 150 likes","42 followers"]).isEmpty)
print("PASS: explicit profile quantities only")
let originalRow = LocalMessage(date:Date(timeIntervalSince1970:42),from:"Alice",body:"Hello",deleted:false)
let marker = LocalMessage(date:originalRow.date,from:"Alice",body:"",deleted:true)
var messages = History()
try messages.merge(["thread":[originalRow]])
try messages.merge(["thread":[]])
precondition(messages.chats["thread"]?.first?.deleted == false)
try messages.merge(["thread":[marker]])
try messages.merge(["thread":[originalRow]])
precondition(messages.chats["thread"]?.count == 1)
precondition(messages.chats["thread"]?.first?.body == "Hello" && messages.chats["thread"]?.first?.deleted == true)
print("PASS: missing records never imply deletion, explicit markers are preserved")
