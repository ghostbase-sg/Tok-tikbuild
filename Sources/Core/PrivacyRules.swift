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
    private static let marks = Set<Character>("„“”«»\"‘’")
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
        case "viewer history": return .viewers
        case "история просмотров":
            // This wording also appears in the watch-history settings.
            let section = label(page ?? "")
            let hint = normal(subtitle ?? "")
            if ["зрители","просмотры","viewers","история зрителей"].contains(section) ||
                (hint.contains("профил") && hint.contains("публикац")) { return .viewers }
            if ["просмотры профиля","история просмотра профиля"].contains(section) { return .profiles }
            if ["просмотры публикаций","история просмотров публикаций"].contains(section) { return .posts }
            return nil
        default: return nil
        }
    }
    var sections: Set<String> {
        switch self {
        case .profiles,.posts,.viewers: return ["зрители","просмотры","viewers","viewer history","история просмотров профиля","profile views","post views","просмотры профиля","просмотры публикаций"]
        case .read: return ["личные сообщения","direct messages","message settings"]
        case .active: return ["конфиденциальность","privacy","статус активности","activity status"]
        }
    }
}
