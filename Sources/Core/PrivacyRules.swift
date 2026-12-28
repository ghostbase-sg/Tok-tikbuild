import Foundation

enum PrivacyControl: String, CaseIterable {
    case profiles, posts, viewers, active, read
    var required: [Flag] {
        switch self {
        case .profiles: return [.profiles]
        case .posts: return [.posts]
        case .viewers: return [.profiles,.posts]
        case .active: return [.active]
        case .read: return [.read]
        }
    }
    func requested(in c: Settings) -> Bool { c[.ghost] && required.allSatisfy { c[$0] } }
    private static let marks = Set<Character>("„“”«»\"‘’\u{200B}\u{200E}\u{200F}")
    static func label(_ raw: String) -> String {
        String(normal(String(raw.prefix(180))).filter { !marks.contains($0) })
            .split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }
    static func recognize(_ title: String,page: String?,subtitle: String?) -> PrivacyControl? {
        switch label(title) {
        case "история просмотра профиля","история просмотров профиля","profile view history","profile views","просмотры профиля": return .profiles
        case "история просмотра публикаций","история просмотров публикаций","post view history","post views","просмотры публикаций": return .posts
        case "статус активности","activity status","сетевой статус","статус в сети": return .active
        case "статус прочитано","статус прочтения","прочитано","read status","read receipts","отчеты о прочтении",
             "отчёты о прочтении","статус прочтения сообщений","статус прочитано в сообщениях": return .read
        case "viewer history","profile and post view history","история просмотров профиля и публикаций": return .viewers
        case "история просмотров":
            // This wording also appears in the watch-history settings.
            let section = label(page ?? "")
            let hint = normal(subtitle ?? "")
            if ["зрители","просмотры","viewers","viewer history","история зрителей"].contains(section) ||
                (hint.contains("профил") && hint.contains("публикац")) { return .viewers }
            if ["просмотры профиля","история просмотра профиля","история просмотров профиля","profile views"].contains(section) { return .profiles }
            if ["просмотры публикаций","история просмотров публикаций","история просмотра публикаций","post views"].contains(section) { return .posts }
            return nil
        default: return nil
        }
    }
    // Earlier settings layouts use two destinations. Prefer the selected one
    // before falling back to the combined viewer page.
    static let privacyTitles = ["конфиденциальность","privacy"]
    var sections: [String] {
        let shared = ["зрители","просмотры","viewers","viewer history"]
        switch self {
        case .profiles: return ["просмотры профиля","profile views","история просмотров профиля","profile view history"] + shared
        case .posts: return ["просмотры публикаций","post views","история просмотров публикаций","post view history"] + shared
        case .viewers: return shared
        case .read: return ["личные сообщения","direct messages","message settings","настройки сообщений"]
        case .active: return ["статус активности","activity status","сетевой статус","статус в сети"]
        }
    }
    func destination(in labels: [IndexPath:String],includeParent: Bool) -> IndexPath? {
        // Never pick an arbitrary one of several equivalent destinations.
        for title in sections + (includeParent ? Self.privacyTitles:[]) {
            let paths = labels.filter { $0.value == title }
            if !paths.isEmpty { return paths.count == 1 ? paths.keys.first:nil }
        }
        return nil
    }
}
