import UIKit

@MainActor
extension Media {
    struct Files {
        let options: [DirectVideo]
        let policy: PostPermission
        let duration: Double?

        func ordered(_ size: VideoSize) -> [DirectVideo] {
            DirectVideo.ordered(options,permission:policy,size:size)
        }

        @MainActor func detail(_ size: VideoSize) -> String {
            guard let file = ordered(size).first, file.width > 0, file.height > 0 else { return size.title }
            let w = file.width, h = file.height
            if (size == .hd720 && (min(w,h) > 720 || max(w,h) > 1280)) ||
                (size == .hd1080 && (min(w,h) > 1080 || max(w,h) > 1920)) { return size.title }
            let resolution = "\(w)×\(h)"
            guard file.bytes > 0 else { return resolution }
            let locale = Locale(identifier:Model.shared.ru ? "ru":"en")
            return resolution + " · " + Int64(file.bytes).formatted(.byteCount(style:.file).locale(locale))
        }
    }

    private static let renditionLists = ["bitrateModels","SDRBitrateModels","HDRBitrateModels"]

    // Cheap presence check for a feed button. Sorting and URL parsing happen
    // only on a user-initiated save or when opening the context menu.
    static func canOfferVideo(_ video: NSObject) -> Bool {
        if obj(video,"downloadNoWatermarkURL") != nil { return true }
        for field in renditionLists {
            if let list = obj(video,field) as? NSArray, list.count > 0 { return true }
        }
        return obj(video,"playURL") != nil || obj(video,"h264URL") != nil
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
        return ["mp4",".mp4","mpeg-4","video/mp4","video_mp4","mov","video/quicktime",
                "h264","h265","avc","hevc","bytevc1"].contains(container)
    }

    private static func variant(_ entry: NSObject,excluding excluded: Set<URL>) -> DirectVideo? {
        guard matches(entry,"AWEVideoBSModel"), singleFile(string(entry,"format")) else { return nil }
        let extra = obj(entry,"videoExtra")
        guard singleFile(string(extra,"format")) else { return nil }
        if let label = string(extra,"logoType"), !["0","none","false","no_logo"].contains(normal(label)) { return nil }
        if let media = string(extra,"mediaType"), ["audio","audio_only","video_only","dash"].contains(normal(media)) {
            return nil
        }
        // A separate audio identifier alone doesn't describe which tracks
        // this file contains. Verify the audio track on disk before export.
        // Never join tracks or substitute a different language.
        if obj(entry,"selectedAudio") != nil || obj(entry,"selectedDubbingAudio") != nil { return nil }
        let address = obj(entry,"playAddr")
        let nested = source(address,.video)
        let flat = source(obj(entry,"playURLList"),.video)
        let urls = (nested?.mirrors ?? []) + (flat?.mirrors ?? [])
        guard !urls.isEmpty else { return nil }
        let input = MediaSource(urls.map(\.absoluteString),kind:.video)
        let rate = positive(entry,"bitrateV2")
        let bytes = positive(entry,"fileSize")
        let w = positive(entry,"width"), h = positive(entry,"height")
        return DirectVideo(input,origin:.quality,
            width:w > 0 && h > 0 ? w:positive(address,"imageWidth"),
            height:w > 0 && h > 0 ? h:positive(address,"imageHeight"),
            bitrate:rate > 0 ? rate:positive(entry,"bitrate"),bytes:bytes > 0 ? bytes:fileSize(address),
            requiresAudio:true,excluding:excluded)
    }

    static func directFiles(_ post: NSObject,permission policy: PostPermission) -> Files {
        let empty = Files(options:[],policy:policy,duration:nil)
        guard policy.clean, let video = obj(post,"video"), matches(video,"AWEVideoModel"),
              !yes(post,"isAdsOrPseudoAds"), !yes(post,"isStory"), string(video,"adVideoID") == nil else { return empty }
        let seconds = number(video,"durationS")?.doubleValue
        let duration = seconds.flatMap { $0.isFinite && $0 > 0 ? $0:nil }
        let down = source(obj(video,"downloadURL"),.video)
        let other = source(obj(video,"h264DownloadURL"),.video)
        let ordinary = Set((down?.mirrors ?? []) + (other?.mirrors ?? []))
        var options: [DirectVideo] = []
        let explicit = obj(video,"downloadNoWatermarkURL")
        if let file = DirectVideo(source(explicit,.video),origin:.dedicated,width:positive(explicit,"imageWidth"),
                                  height:positive(explicit,"imageHeight"),bytes:fileSize(explicit),excluding:ordinary) {
            options.append(file)
        }
        let official = Files(options:options,policy:policy,duration:duration)
        // The extra choices are only complete public files of this same
        // permitted video, never a stream, preview, story or private message.
        guard let status = obj(post,"status"), matches(status,"AWEAwemeStatusModel"),
              let id = string(post,"itemID"), (string(status,"itemID") ?? id) == id,
              number(status,"isNotPublic")?.boolValue == false,
              number(obj(post,"author"),"isPrivateAccount")?.boolValue == false,
              !yes(video,"isCDNURLExpired"), !yes(video,"needSetToken") else { return official }
        for flag in ["isPrivate","isFriendVisible","isSelfSeeing","isPublishExclusion","deleted","inReviewing","isProhibited"] {
            guard number(status,flag)?.boolValue == false else { return official }
        }
        var seen = Set<ObjectIdentifier>()
        for key in renditionLists {
            guard let values = obj(video,key) as? NSArray else { continue }
            for case let entry as NSObject in values.prefix(20) {
                guard seen.insert(ObjectIdentifier(entry)).inserted, seen.count <= 32 else { continue }
                if let file = variant(entry,excluding:ordinary) { options.append(file) }
            }
        }
        if singleFile(string(video,"format")) && !yes(video,"isVideoH266") {
            for (key,origin) in [("playURL",DirectVideo.Origin.primary),("h264URL",.h264)] {
                guard let address = obj(video,key) else { continue }
                if let item = DirectVideo(source(address,.video),origin:origin,width:positive(address,"imageWidth"),
                                          height:positive(address,"imageHeight"),bytes:fileSize(address),
                                          requiresAudio:true,excluding:ordinary) {
                    options.append(item)
                }
            }
        }
        return Files(options:options,policy:policy,duration:duration)
    }

    static func saveDirect(_ post: NSObject,in view: UIView,size: VideoSize,stillCurrent: @escaping Validity,
                           prepared: Files? = nil) {
        guard stillCurrent(), Model.shared.config[.saveMedia], let video = obj(post,"video") else { return }
        let allowed = permission(post)
        guard allowed.clean else { Notice.show(noClean,in:view); return }
        let files = prepared ?? directFiles(post,permission:allowed)
        let selected = files.ordered(size)
        guard !selected.isEmpty else { Notice.show(noClean,in:view); return }
        let valid: Validity = { [weak post,weak video] in
            guard let post, let video, stillCurrent(), Model.shared.config[.saveMedia],
                  obj(post,"video") === video else { return false }
            return permission(post).clean
        }
        Transfer.start(selected.map(\.file),from:view,size:size,clean:true,stillCurrent:valid,
                       expectedDuration:files.duration)
    }
}
