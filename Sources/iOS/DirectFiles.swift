import UIKit

@MainActor
extension Media {
    struct Files {
        let options: [DirectVideo]
        let policy: PostPermission
        let duration: Double?
        // The CDN can redirect a clean URL to an ordinary download URL
        // without any identifying query parameter on the latter.
        let ordinary: VideoExclusions

        func ordered(_ size: VideoSize) -> [DirectVideo] {
            DirectVideo.ordered(options,permission:policy,size:size)
        }

        @MainActor func detail(_ size: VideoSize) -> String {
            guard let file = ordered(size).first, file.width > 0, file.height > 0 else { return size.title }
            let w = file.width, h = file.height
            guard size.fits(width:Double(w),height:Double(h)) else { return size.title }
            let resolution = "\(w)×\(h)"
            guard file.bytes > 0 else { return resolution }
            let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
            return resolution + " · " + Int64(file.bytes).formatted(.byteCount(style:.file).locale(locale))
        }
    }

    private static let renditionLists = ["bitrateModels","SDRBitrateModels","HDRBitrateModels","filteredVideoBSModels"]

    private static func eligible(_ post: NSObject,_ video: NSObject) -> Bool {
        guard matches(video,"AWEVideoModel"), !yes(post,"isAdsOrPseudoAds"), !yes(post,"isStory"),
              string(video,"adVideoID") == nil else { return false }
        let status = obj(post,"status")
        return !yes(status,"deleted") && !yes(status,"isProhibited") && !yes(status,"inReviewing")
    }

    private static func permitsAlternates(_ post: NSObject,_ video: NSObject) -> Bool {
        guard let status = obj(post,"status"), matches(status,"AWEAwemeStatusModel"),
              let id = string(post,"itemID"), (string(status,"itemID") ?? id) == id,
              number(status,"isNotPublic")?.boolValue == false,
              number(obj(post,"author"),"isPrivateAccount")?.boolValue == false,
              !yes(video,"isCDNURLExpired"), !yes(video,"needSetToken"), !audioRestricted(post) else { return false }
        for flag in ["isPrivate","isFriendVisible","isSelfSeeing","isPublishExclusion","deleted","inReviewing","isProhibited"] {
            guard number(status,flag)?.boolValue == false else { return false }
        }
        return true
    }

    private static func positive(_ object: NSObject?,_ key: String) -> Int {
        guard let n = number(object,key)?.doubleValue, n.isFinite, n > 0, n <= 1e12 else { return 0 }
        return Int(n)
    }
    private static func fileSize(_ object: NSObject?) -> Int {
        let value = positive(object,"remoteFileSize")
        return value > 0 ? value:positive(object,"sizeByte")
    }

    private static func singleFile(_ format: String?) -> Bool {
        guard let format, !format.isEmpty else { return true }
        let container = normal(String(format.prefix(while:{ $0 != ";" })))
        return ["mp4",".mp4","mpeg-4","mpeg4","video/mp4","video_mp4","video/mpeg4","mov","video/quicktime",
                "h264","h265","avc","avc1","hevc","hvc1","hev1","bytevc1"].contains(container)
    }

    private static func variant(_ entry: NSObject,excluding excluded: VideoExclusions) -> DirectVideo? {
        guard matches(entry,"AWEVideoBSModel"), singleFile(string(entry,"format")) else { return nil }
        let extra = obj(entry,"videoExtra")
        guard singleFile(string(extra,"format")) else { return nil }
        if let media = string(extra,"mediaType"), ["audio","audio_only","video_only","dash"].contains(normal(media)) {
            return nil
        }
        // A separate audio identifier alone doesn't describe which tracks
        // this file contains. Verify the audio track on disk before export.
        // Never join tracks or substitute a different language.
        if obj(entry,"selectedDubbingAudio") != nil { return nil }
        if let selected = obj(entry,"selectedAudio") {
            guard let embedded = string(entry,"audioFileID"), embedded == string(selected,"fileID") else { return nil }
        }
        let address = obj(entry,"playAddr")
        let urls = addresses(address) + addresses(obj(entry,"playURLList"))
        let modelHash = string(address,"fileHash")
        guard !urls.isEmpty, !excluded.contains(fileHash:modelHash,fileID:string(extra,"fileID")) else { return nil }
        let rate = positive(entry,"bitrateV2")
        let bytes = positive(entry,"fileSize")
        let w = positive(entry,"width"), h = positive(entry,"height")
        return DirectVideo(urls,origin:.quality,
            width:w > 0 && h > 0 ? w:positive(address,"imageWidth"),
            height:w > 0 && h > 0 ? h:positive(address,"imageHeight"),
            bitrate:rate > 0 ? rate:positive(entry,"bitrate"),bytes:bytes > 0 ? bytes:fileSize(address),
            requiresAudio:true,excluding:excluded,
            fileHash:VideoExclusions.digest(string(entry,"fileHash")) ?? modelHash,
            fileID:string(entry,"fileID") ?? string(extra,"fileID"),logoType:string(extra,"logoType"))
    }

    // Collect marked entries before testing any playable model. The same
    // file can show up under playURL, h264URL or an earlier bitrate entry.
    private static func renditions(_ video: NSObject,excluding ordinary: inout VideoExclusions) -> [NSObject] {
        var seen = Set<ObjectIdentifier>()
        var entries: [NSObject] = []
        for key in renditionLists {
            guard let values = obj(video,key) as? NSArray else { continue }
            for case let entry as NSObject in values.prefix(32) {
                guard seen.insert(ObjectIdentifier(entry)).inserted, matches(entry,"AWEVideoBSModel") else { continue }
                let extra = obj(entry,"videoExtra")
                if DirectVideo.logo(string(extra,"logoType")) == .ordinary {
                    let address = obj(entry,"playAddr")
                    ordinary.record(addresses(address),fileHash:string(address,"fileHash"),fileID:string(extra,"fileID"))
                    ordinary.record(addresses(obj(entry,"playURLList")),fileHash:string(entry,"fileHash"),fileID:string(entry,"fileID"))
                } else { entries.append(entry) }
            }
        }
        return entries
    }

    // The arrow uses this same resolver, stopping at the first viable
    // rendition without sorting the menu or making a network request.
    static func directFiles(_ post: NSObject,permission policy: PostPermission,firstOnly: Bool = false) -> Files {
        let empty = Files(options:[],policy:policy,duration:nil,ordinary:.init())
        guard policy.clean, let video = obj(post,"video"), eligible(post,video) else { return empty }
        let seconds = number(video,"durationS")?.doubleValue
        let duration = seconds.flatMap { $0.isFinite && $0 > 0 ? $0:nil }
        var ordinary = VideoExclusions()
        for field in ["downloadURL","h264DownloadURL"] {
            guard let model = obj(video,field) else { continue }
            ordinary.record(addresses(model),fileHash:string(model,"fileHash"))
        }
        let alternatives = permitsAlternates(post,video)
        let entries = alternatives ? renditions(video,excluding:&ordinary):[]
        var options: [DirectVideo] = []
        let explicit = obj(video,"downloadNoWatermarkURL")
        if let file = DirectVideo(addresses(explicit),origin:.dedicated,width:positive(explicit,"imageWidth"),
                                  height:positive(explicit,"imageHeight"),bytes:fileSize(explicit),excluding:ordinary,
                                  fileHash:string(explicit,"fileHash")) {
            options.append(file)
        }
        let official = Files(options:options,policy:policy,duration:duration,ordinary:ordinary)
        // The extra choices are only complete public files of this same
        // permitted video, never a stream, preview, story or private message.
        guard alternatives, !firstOnly || options.isEmpty else { return official }
        for entry in entries {
            if let file = variant(entry,excluding:ordinary) {
                options.append(file)
                if firstOnly { return Files(options:options,policy:policy,duration:duration,ordinary:ordinary) }
            }
        }
        for (key,origin) in [("playURL",DirectVideo.Origin.primary),("h264URL",.h264),
                             ("playURL3DFallback",.fallback),("playLowBitURL",.fallback)] {
            guard let address = obj(video,key) else { continue }
            var width = positive(address,"imageWidth"), height = positive(address,"imageHeight")
            if origin == .primary {
                guard singleFile(string(video,"format")), !yes(video,"isVideoH266") else { continue }
                if width == 0 || height == 0 {
                    width = positive(video,"width")
                    height = positive(video,"height")
                }
            }
            if let item = DirectVideo(addresses(address),origin:origin,width:width,height:height,
                                      bytes:fileSize(address),requiresAudio:true,excluding:ordinary,
                                      fileHash:string(address,"fileHash")) {
                options.append(item)
                if firstOnly { break }
            }
        }
        return Files(options:options,policy:policy,duration:duration,ordinary:ordinary)
    }

    static func saveDirect(_ post: NSObject,in view: UIView,size: VideoSize,stillCurrent: @escaping Validity) {
        guard stillCurrent() else { return }
        guard let video = obj(post,"video") else { Notice.show(noClean,in:view); return }
        let allowed = permission(post)
        guard allowed.clean else { Notice.show(noClean,in:view); return }
        let files = directFiles(post,permission:allowed)
        let selected = files.ordered(size)
        guard !selected.isEmpty else { Notice.show(noClean,in:view); return }
        let usesAlternates = selected.contains { $0.origin != .dedicated }
        let valid: Validity = { [weak post,weak video] in
            guard let post, let video, stillCurrent(),
                  obj(post,"video") === video, permission(post).clean, eligible(post,video) else { return false }
            return !usesAlternates || permitsAlternates(post,video)
        }
        Transfer.saveVideo(selected,from:view,size:size,stillCurrent:valid,expectedDuration:files.duration,
                           excluding:files.ordinary)
    }
}
