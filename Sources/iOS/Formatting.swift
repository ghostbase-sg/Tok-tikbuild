import Foundation

@MainActor
enum PostDate {
    private static let ru = formatter("ru_RU")
    private static let en = formatter("en_US")
    private static func formatter(_ locale: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier:locale)
        f.timeZone = .autoupdatingCurrent
        f.setLocalizedDateFormatFromTemplate("dMMMyHHmmss")
        return f
    }
    static func format(_ timestamp: Double) -> String {
        guard timestamp.isFinite, timestamp > 0 else { return "" }
        var seconds = timestamp
        while seconds >= 1e11 { seconds /= 1000 }
        return (Model.shared.ru ? ru:en).string(from:Date(timeIntervalSince1970:seconds))
    }
}
