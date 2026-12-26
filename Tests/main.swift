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

// A different declaration, a new prefix, an unrelated group and an
// unavailable comparison have different meanings after signing.
let appInfo = ["CFBundleIdentifier":"org.example.parallel","AppIdentifierPrefix":"ORIGINAL01.",
               "APP_GROUP_NAME":"group.org.example.widgets"]
let signed = "NEWTEAM001.org.example.parallel"
let shared = "NEWTEAM001.org.example.shared"
let config = SigningAssessment(info:appInfo,claims:[
    "application-identifier":signed,"keychain-access-groups":[shared,signed]])
precondition(config.exact == true && config.prefixMatches == false && config.groupDeclared == false)
precondition(config.defaultIsApp == false && config.defaultIsWildcard == false)
let access = config.compare(shared)
precondition(access.matchesDeclaredDefault == true && access.matchesSignedApp == false)
precondition(access.bundleSuffix == false && access.prefixMismatch == nil)
precondition(config.compare(nil).matchesSignedApp == nil)
precondition(config.compare(signed).prefixMismatch == true)
let different = SigningAssessment(info:appInfo,claims:["application-identifier":"NEWTEAM001.org.example.other"])
precondition(different.identity == .different && different.exact == false && different.defaultIsApp == true)
precondition(different.compare("NEWTEAM001.org.example.other").matchesSignedApp == true)
let wildcard = SigningAssessment(info:appInfo,claims:[
    "application-identifier":"NEWTEAM001.*","keychain-access-groups":["NEWTEAM001.*"]])
precondition(wildcard.identity == .wildcard && wildcard.exact == nil && wildcard.defaultIsApp == nil)
precondition(wildcard.compare(signed).matchesDeclaredDefault == nil)
precondition(SigningAssessment(info:appInfo,claims:nil).identity == .unknown)
precondition(SigningAssessment(info:appInfo,claims:["application-identifier":"missing"]).identity == .malformed)
print("PASS: bundle, declared ID, default group and unavailable comparisons stay distinct")

var waiting = SignInWait()
var notices = [Int]()
for second in stride(from:0,through:110,by:2) {
    let busy = (0..<80).contains(second) || second == 96
    if waiting.observe(now:Double(second),sameIndicator:second != 0,loading:busy,offline:false) != nil {
        notices.append(second)
    }
}
precondition(notices == [20])
for second in stride(from:0,through:30,by:2) {
    precondition(waiting.observe(now:Double(second),sameIndicator:second != 16,loading:true,offline:false) == nil)
}
precondition(waiting.observe(now:52,sameIndicator:true,loading:true,offline:false) == nil)
waiting.reset()
precondition(waiting.observe(now:54,sameIndicator:false,loading:true,offline:true) == nil)
precondition(waiting.observe(now:56,sameIndicator:true,loading:true,offline:true) == nil)
precondition(waiting.observe(now:58,sameIndicator:true,loading:true,offline:true) == .offline)
print("PASS: continuous loading, short retry, replacement, observation gap and offline recovery")


let profile = SigningAssessment(info:appInfo,claims:["application-identifier":signed],
                                profileAppID:"NEWTEAM001.org.example.*")
precondition(profile.profileAllowsBundle == true && profile.profileAllowsDeclaration == true)
precondition(profile.profileMatchesPrefix == true && profile.prefixMatches == false)
let another = SigningAssessment(info:appInfo,claims:["application-identifier":signed],
                                profileAppID:"ORIGINAL01.*")
precondition(another.profileMatchesPrefix == false && another.profileAllowsDeclaration == false)
let wrong = SigningAssessment(info:appInfo,claims:["application-identifier":"NEWTEAM001.org.example.other"],
                              profileAppID:signed)
precondition(wrong.profileAllowsBundle == true && wrong.profileAllowsDeclaration == false)
precondition(wrong.profileMatchesPrefix == true && wrong.exact == false)
precondition(config.profileAllowsBundle == nil && config.profileMatchesPrefix == nil)
print("PASS: profile patterns are compared independently from old metadata")
