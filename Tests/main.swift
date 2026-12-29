import Foundation

try checkMessageDelivery()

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
for value in [0.0,0.01,0.15,0.4,1.0] {
    invalid.opacity = value
    let restoredOpacity = try Settings.decode(invalid.encode())
    precondition(restoredOpacity.opacity == value)
}
for value in [-0.01,1.01] {
    invalid.opacity = value
    rejects { _ = try Settings.decode(invalid.encode()) }
}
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
precondition(upgraded.enabled == [.profiles] && upgraded[.tags] == ["#жара"] && upgraded.others == .circle && upgraded.saveTo == nil)
precondition(upgraded.tabIcons == nil)
let oldDownloadJSON = String(decoding:build4,as:UTF8.self).replacingOccurrences(of:"\"profiles\"",
    with:#""quickSave","profiles"],"videoCopy":"standard","videoSize":"hd720","pinned":["saveMedia","ads""#)
let previousDownloads = try Settings.decode(Data(oldDownloadJSON.utf8))
precondition(previousDownloads.pinned == [.ads] && previousDownloads.videoSize == .hd720)
let migratedSettings = String(decoding:try previousDownloads.encode(),as:UTF8.self)
precondition(!["videoCopy","saveMedia","quickSave"].contains(where:{ migratedSettings.contains($0) }))
rejects { _ = try Settings.decode(Data(oldDownloadJSON.replacingOccurrences(of:"quickSave",with:"unknownFlag").utf8)) }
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
precondition(!Settings().extraPostActions && !Settings().wantsPlayer && !Settings().filtersFeed && !Settings().changesComments && !Settings().changesChat)
var editing = Settings()
editing[.noDouble] = true
precondition(!editing.extraPostActions && !editing.wantsPlayer)
editing[.noShift] = true
precondition(editing.changesComments && !editing.changesCommentCells)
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
func permission(_ allowed: Bool?,_ restriction: Int?,_ blocked: Bool,_ clean: Bool?,_ mark: Bool?,_ audio: Bool?) -> PostPermission {
    PostPermission(allow:allowed,restriction:restriction,blocked:blocked,clean:clean,creatorMark:mark,audio:audio)
}
for denied in [permission(nil,0,false,true,false,true),permission(true,nil,false,true,false,true),
               permission(true,1,false,true,false,true),permission(true,0,true,true,false,true)] {
    precondition(!denied.save && !denied.clean && !denied.audio)
}
for restricted in [permission(true,0,false,false,false,nil),permission(true,0,false,true,true,false),
                   permission(true,0,false,true,nil,nil)] {
    precondition(restricted.save && !restricted.clean && !restricted.audio)
}
let both = permission(true,0,false,true,false,true)
precondition(both.save && both.clean && both.audio)
precondition(MediaSource.fileType(Array("....ftypisom".utf8),kind:.video) == "mp4")
precondition(MediaSource.fileType(Array("....ftypheic".utf8),kind:.video) == nil)
precondition(MediaSource.fileType(Array("....ftypheic".utf8),kind:.image) == "heic")
precondition(MediaSource.fileType(Array("<html>404 not found".utf8),kind:.image) == nil)
print("PASS: Build 4 import, creator exceptions, duration boundaries, download permissions and media types")

let cleanOK = PostPermission(allow:true,restriction:0,blocked:false,clean:true,creatorMark:false,audio:nil)
let noClean = PostPermission(allow:true,restriction:0,blocked:false,clean:false,creatorMark:false,audio:true)
let cleanDownload = DirectVideo(mirror.mirrors.map(\.absoluteString),origin:.dedicated,width:576,height:1024)!
func actualVideo(_ w: Int,_ h: Int,_ bps: Int,_ mediaID: Int) -> DirectVideo {
    let file = ["https://v1.tiktokcdn.com/video/\(mediaID).mp4?mime_type=video_mp4"]
    return DirectVideo(file,origin:.quality,width:w,height:h,bitrate:bps,requiresAudio:true)!
}
let fullHD = actualVideo(1080,1920,3_100_000,1)
let hd = actualVideo(720,1280,2_000_000,2)
let horizontal = actualVideo(1280,720,2_400_000,3)
let ultra = actualVideo(2160,3840,7_000_000,4)
let list = [cleanDownload,fullHD,hd,horizontal,hd,ultra]
let ranked = DirectVideo.ordered(list,permission:cleanOK,size:.source)
precondition(ranked == [ultra,fullHD,horizontal,hd,cleanDownload] && ranked.first!.file.requiresAudio)
precondition(DirectVideo.ordered(list,permission:cleanOK,size:.hd1080).first == fullHD)
precondition(DirectVideo.ordered(list,permission:cleanOK,size:.hd720).first == horizontal)
precondition(DirectVideo.ordered(list,permission:noClean,size:.source).isEmpty)
// A lower bitrate on a stated clean file must not lose a tie to a
// generic playback model. Missing dimensions are not a known lower size.
let explicitHD = DirectVideo([raw],origin:.dedicated,width:720,height:1280,bitrate:800_000)!
let explicitUnknown = DirectVideo([raw],origin:.dedicated)!
let cleanQuality = DirectVideo([raw],origin:.quality,width:720,height:1280,logoType:"no_logo")!
precondition(DirectVideo.ordered([hd,explicitHD],permission:cleanOK,size:.source).first == explicitHD)
precondition(DirectVideo.ordered([hd,cleanQuality],permission:cleanOK,size:.source).first == cleanQuality)
precondition(DirectVideo.ordered([fullHD,explicitUnknown],permission:cleanOK,size:.source).first == explicitUnknown)
precondition(DirectVideo.ordered([explicitHD,fullHD],permission:cleanOK,size:.source).first == fullHD)
precondition(DirectVideo.ordered([explicitHD,fullHD],permission:cleanOK,size:.hd720).first == explicitHD)
let playbackOnly = DirectVideo([raw],origin:.primary,requiresAudio:true)!
precondition(DirectVideo.ordered([playbackOnly],permission:cleanOK,size:.source) == [playbackOnly])
precondition(DirectVideo.ordered([playbackOnly],permission:noClean,size:.source).isEmpty)
precondition(DirectVideo([raw],origin:.quality,logoType:"watermark") == nil)
let cleanMirror = "https://v1.tiktokcdn.com/video/good.mp4?wm=0"
let mirrorsWithFlags = DirectVideo((1...6).map { "https://v\($0).tiktokcdn.com/plain" } + [cleanMirror],origin:.quality)!
precondition(mirrorsWithFlags.file.mirrors.count == 4 && mirrorsWithFlags.file.mirrors.first?.absoluteString == cleanMirror)
// The menu, rendition ranking and AVFoundation output check must agree
// about both axes, including very wide or tall videos.
for (limit,short,long) in [(VideoSize.hd720,720.0,1280.0),(.hd1080,1080.0,1920.0)] {
    precondition(limit.fits(width:short,height:long) && limit.fits(width:long,height:short))
    precondition(!limit.fits(width:short+1,height:long) && !limit.fits(width:long+1,height:short))
    precondition(!limit.fits(width:long+1,height:short/2) && !limit.fits(width:short+1,height:short+1))
}
precondition(VideoSize.source.fits(width:3840,height:2160) && !VideoSize.source.fits(width:.nan,height:1080))
precondition(!VideoSize.hd720.fits(width:720,height:0) && !VideoSize.hd1080.fits(width:.infinity,height:1080))
let many = (5...14).map { actualVideo(720,1280,2_000_000,$0) }
let reserve = DirectVideo.ordered(many + [cleanDownload],permission:cleanOK,size:.source)
precondition(reserve.count == 6 && reserve.last == cleanDownload)
var ordinaryFiles = VideoExclusions()
ordinaryFiles.record(ordinary.mirrors.map(\.absoluteString))
precondition(DirectVideo(ordinary.mirrors.map(\.absoluteString),origin:.quality,excluding:ordinaryFiles) == nil)
// A marker-free URL can still be the known ordinary download. Apply the
// same policy to the initial request and to an otherwise valid redirect.
let ordinaryRedirect = ordinary.mirrors[0]
precondition(DirectVideo.allows(ordinaryRedirect))
precondition(!DirectVideo.allows(ordinaryRedirect,excluding:ordinaryFiles))
precondition(DirectVideo.allows(mirror.mirrors[0],excluding:ordinaryFiles))
var firstExcluded = VideoExclusions()
firstExcluded.record([raw])
let backupOnly = DirectVideo(mirror.mirrors.map(\.absoluteString),origin:.primary,excluding:firstExcluded)
precondition(backupOnly?.file.mirrors == [mirror.mirrors[1]])
let knownHash = String(repeating:"0123456789abcdef",count:2)
let differentHash = String(repeating:"1234567890abcdef",count:2)
let ordinaryObject = "https://v1.tiktokcdn.com/edge1/video/tos/a/long_object_key_0001?expires=1"
let sameObject = "https://v2.tiktokcdn.com/edge2/video/tos/a/long_object_key_0001?expires=2"
let otherObject = "https://v2.tiktokcdn.com/edge2/video/tos/a/long_object_key_0002?expires=2"
var knownOrdinary = VideoExclusions()
knownOrdinary.record([ordinaryObject],fileHash:knownHash.uppercased(),fileID:"file00001")
precondition(!DirectVideo.allows(URL(string:sameObject)!,excluding:knownOrdinary))
precondition(DirectVideo.allows(URL(string:otherObject)!,excluding:knownOrdinary))
precondition(!DirectVideo.allows(URL(string:raw+"&file_id=file00001")!,excluding:knownOrdinary))
precondition(!DirectVideo.allows(URL(string:raw+"&file_hash="+knownHash)!,excluding:knownOrdinary))
precondition(DirectVideo([raw],origin:.primary,excluding:knownOrdinary,fileHash:knownHash) == nil)
precondition(DirectVideo([raw],origin:.quality,excluding:knownOrdinary,fileID:"file00001") == nil)
precondition(DirectVideo([raw],origin:.quality,excluding:knownOrdinary,fileHash:differentHash) != nil)
// The same post ID can point at two different complete renditions.
let serving = "https://v1.tiktokcdn.com/play?video_id=12345678"
knownOrdinary.record([serving+"&wm=1"])
precondition(DirectVideo.allows(URL(string:serving+"&wm=0")!,excluding:knownOrdinary))
let approved = DirectVideo([raw],origin:.dedicated,fileHash:differentHash)!
let additionalMirror = DirectVideo([otherObject],origin:.quality,requiresAudio:true,fileHash:differentHash)!
let merged = DirectVideo.ordered([additionalMirror,approved],permission:cleanOK,size:.source)
precondition(merged.count == 1 && merged[0].origin == .dedicated && !merged[0].file.requiresAudio)
precondition(merged[0].file.mirrors.map(\.absoluteString) == [raw,otherObject])
let nonVideo = (0...8).map { "https://v1.tiktokcdn.com/v/\($0)?wm=1" }
let lateFile = DirectVideo(nonVideo + [raw],origin:.quality,width:1280,height:720,requiresAudio:true)!
precondition(lateFile.file.mirrors == [mirror.mirrors[0]])
let preserved = DirectVideo.ordered(many + [lateFile,cleanDownload],permission:cleanOK,size:.source)
precondition(preserved.count == 6 && preserved.last == cleanDownload && !preserved.contains(lateFile))
for denied in ["index.m3u8","seg.m4s","track.mpd","audio/x","preview/x","file?wm=1","file?logo_type=1",
               "playwm/file","file?logoType=1","file?wm=0&hasWatermark=1",
               "x.mov?miMe_type=audio_mp4","x?is_watermark=1","x?watermark_type=none&wm=true","x#fragment"] {
    precondition(!DirectVideo.allows(URL(string:"https://v1.tiktokcdn.com/"+denied)!))
}
precondition(!DirectVideo.allows(URL(string:"https://www.tiktok.com/@demo/video/7300000000000000000")!))
precondition(!DirectVideo.allows(URL(string:"https://v1.tiktokcdn.com.example.com/x.mp4")!))
precondition(DirectVideo.allows(URL(string:raw)!))
print("PASS: direct-video permission, source quality, size caps, reserved copy, duplicate and marked files")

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
