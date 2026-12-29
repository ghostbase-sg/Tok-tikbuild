import Foundation

/// Only redraw surfaces affected by a change. In particular, changing a
/// message preference must not reset a video, PiP or a temporary filter reveal.
struct HostChanges {
    private let old: Settings?
    private let new: Settings
    private let flags: Set<Flag>
    private let lists: Set<Group>
    private let theme: Bool
    private let locks: Bool
    init(from old: Settings?,to new: Settings) {
        self.old = old
        self.new = new
        flags = new.enabled.symmetricDifference(old?.enabled ?? [])
        lists = Set(Group.allCases.filter { old?[$0] != new[$0] })
        theme = old?.customColor != new.customColor || old?.accent != new.accent
        // A pin-only edit sends no host event. If a chat is then locked, the
        // host's previous snapshot can differ solely in the pins.
        var comparable = old
        comparable?.pinned = new.pinned
        locks = comparable == new
    }
    func refreshes(_ role: String) -> Bool {
        guard let old else { return true }
        let locale = old.language != new.language
        switch role {
        case "privacy","privacyPage": return old.wantsPrivacy != new.wantsPrivacy
        case "avatar":
            return lists.contains(.myHandle) || old.mine != new.mine || old.others != new.others ||
                old.myRadius != new.myRadius || old.otherRadius != new.otherRadius
        case "tabs":
            return theme || locale || old.barScale != new.barScale || old.barSpacing != new.barSpacing ||
                old.tabIcons != new.tabIcons || !lists.isDisjoint(with:[.tabOrder,.hiddenTabs]) ||
                !flags.isDisjoint(with:[.dock,.glass,.centered,.noTitles,.tabIndicator])
        case "cover": return locale || flags.contains(.profileStats)
        case "feedAvatar": return !flags.isDisjoint(with:[.hideAvatar,.hideFollow])
        case "feedAuthor","feedDisc","feedSound","feedCaption","feedPOI": return false
        case "header":
            return lists.contains(.topTabs) || !flags.isDisjoint(with:[.hideTako,.hideSearch,.hideLive,.oled])
        case "profileSurface","commentPhoto":
            return locale || !flags.isDisjoint(with:[.oled,.saveImages]) || old.saveTo != new.saveTo
        case "chatPreview": return locks || locale || flags.contains(.lockChats)
        case "message":
            return locks || locale || theme || !flags.isDisjoint(with:[.keepText,.exactTime,.voiceNotes,.lockChats])
        case "inbox": return locks || locale || theme || flags.contains(.markRead)
        case "commentCell","discussion","replies","commentSection":
            return theme || locale || old.opacity != new.opacity || old.saveTo != new.saveTo ||
                !lists.isDisjoint(with:[.commentWords,.blockedImages,.mutedCommenters]) ||
                !flags.isDisjoint(with:[.copyText,.searchComments,.blockMedia,.expand,.saveImages,
                                        .noShift,.commentAuthors,.commentTime,.exactWords])
        case "post":
            return theme || locale || old.minSeconds != new.minSeconds || old.maxSeconds != new.maxSeconds ||
                old.speed != new.speed || old.progressWidth != new.progressWidth || old.toolPosition != new.toolPosition ||
                old.videoSize != new.videoSize || old.saveTo != new.saveTo ||
                !lists.isDisjoint(with:[.tags,.words,.authors,.exceptions,.alwaysShow,.topTabs]) ||
                !flags.isDisjoint(with:[.ads,.live,.shop,.accounts,.ai,.reposts,.exactWords,.holdFiltered,.noRefresh,
                    .progress,.background,.pip,.date,.region,.copyCaption,.filterShortcuts,.focusMode,.speedMenu,
                    .saveImages,.saveAudio,.toolsOnLeft,.links,.hideTako,.hideSearch,.hideLive,.oled,
                    .likes,.comments,.saves,.shares,.author,.music,.description,.likeCount,.commentCount,.saveCount,
                    .shareCount,.hideDisc,.hideFollow,.hideAvatar,.hideRepost,.hideLocation])
        case "likes","saves","comments","shares":
            guard let icon = Flag(rawValue:role), let counter = Recognition.counter(for:icon) else { return true }
            return flags.contains(icon) || flags.contains(counter)
        default: return true
        }
    }
}
