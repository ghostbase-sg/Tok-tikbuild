import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CoreText

extension Tint {
    var color: Color {
        switch self {
        case .rose: return Color(red:0.996,green:0.173,blue:0.333)
        case .blue: return .blue
        case .mint: return .teal
        case .violet: return .purple
        case .amber: return .orange
        }
    }
}
extension Settings {
    var tint: Color {
        guard let hex = customColor else { return accent.color }
        return Color(.sRGB,red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255,opacity:1)
    }
    var contrastOnTint: Color {
        guard let hex = customColor else { return accent == .amber || accent == .mint ? .black:.white }
        func linear(_ n: Int) -> Double {
            let v = Double(n&255)/255
            return v <= 0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)
        }
        let luma = 0.2126*linear(hex>>16) + 0.7152*linear(hex>>8) + 0.0722*linear(hex)
        return luma > 0.179 ? .black:.white
    }
}

// Export and file callbacks can need a localized error outside the UI actor.
// Keep just the resolved language under a lock, separate from the live model.
private final class TextLanguage: @unchecked Sendable {
    static let current = TextLanguage()
    private let lock = NSLock()
    private var russian = systemRussian
    private static var systemRussian: Bool {
        let primary = Locale.preferredLanguages.first ?? "en"
        return primary == "ru" || primary.hasPrefix("ru-") || primary.hasPrefix("ru_")
    }

    @discardableResult
    func update(_ choice: LocaleChoice) -> Bool {
        let resolved = choice == .ru || (choice == .auto && Self.systemRussian)
        lock.lock()
        defer { lock.unlock() }
        guard russian != resolved else { return false }
        russian = resolved
        return true
    }

    var isRussian: Bool {
        lock.lock()
        defer { lock.unlock() }
        return russian
    }
}

enum VideoBackup: String, CaseIterable, Sendable { case ask, automatic, never }

@MainActor
final class Model: ObservableObject {
    static let shared = Model()
    private let defaults = UserDefaults.standard
    private let key = "sg.ghostbase.JerkTok.v1"
    // Permission to share public links belongs to this installation. A
    // third-party preset must never be able to grant it through import.
    private static let consentKey = "sg.ghostbase.JerkTok.publicVideo.drummerDuck.v1"
    @Published var videoBackup: VideoBackup {
        didSet {
            guard oldValue != videoBackup else { return }
            if videoBackup == .ask { defaults.removeObject(forKey:Self.consentKey) }
            else { defaults.set(videoBackup.rawValue,forKey:Self.consentKey) }
            NotificationCenter.default.post(name:.jtVideoBackupChanged,object:nil)
        }
    }
    @Published private var stored: Settings
    var config: Settings {
        get { stored }
        set {
            let oldValue = stored
            guard newValue != oldValue else { return }
            // Never display a preference that cannot survive a relaunch.
            guard let data = try? newValue.encode() else {
                DispatchQueue.main.async {
                    Notice.show(tr("Настройки не сохранены. Сократите списки фильтров до 1 МБ.",
                                   "Changes weren’t saved. Reduce filter lists to fit within 1 MB."))
                }
                return
            }
            defaults.set(data,forKey:key)
            if oldValue.language != newValue.language { TextLanguage.current.update(newValue.language) }
            stored = newValue
            rules.update(newValue)
            var comparable = oldValue
            comparable.pinned = newValue.pinned
            if comparable == newValue { return }
            NotificationCenter.default.post(name:.jtChanged,object:nil)
        }
    }
    private(set) var rules: FilterRules
    var ru: Bool { TextLanguage.current.isRussian }
    init() {
        var c = defaults.data(forKey:key).flatMap { try? Settings.decode($0) } ?? Settings()
        if !c[.remember] { c.speed = 1 }
        stored = c
        rules = FilterRules(c)
        videoBackup = VideoBackup(rawValue:defaults.string(forKey:Self.consentKey) ?? "") ?? .ask
        TextLanguage.current.update(c.language)
        NotificationCenter.default.addObserver(self,selector:#selector(refreshLanguage),
                                               name:NSLocale.currentLocaleDidChangeNotification,object:nil)
    }
    @objc nonisolated private func refreshLanguage() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.config.language == .auto, TextLanguage.current.update(.auto) else { return }
            self.objectWillChange.send()
            NotificationCenter.default.post(name:.jtChanged,object:nil)
        }
    }
    func toggle(_ flag: Flag) -> Binding<Bool> {
        Binding(get:{self.config[flag]},set:{self.config[flag] = $0})
    }
    func setPinned(_ flag: Flag,_ on: Bool) {
        var values = config.pinned ?? []
        if on {
            guard flag.canPin, !values.contains(flag), values.count < 5 else { return }
            values.append(flag)
        } else { values.removeAll { $0 == flag } }
        config.pinned = values.isEmpty ? nil:values
    }
}

func tr(_ ru: String,_ en: String) -> String { TextLanguage.current.isRussian ? ru : en }

struct Payload: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw JTError.invalid }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:data)
    }
}

func readLocal(_ url: URL, max: Int) throws -> Data {
    guard url.isFileURL else { throw JTError.invalid }
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
    let attrs = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
    guard attrs.isRegularFile == true, let size = attrs.fileSize, size <= max else { throw JTError.tooLarge }
    let handle = try FileHandle(forReadingFrom:url)
    defer { try? handle.close() }
    guard let bytes = try handle.read(upToCount:max+1), bytes.count == size else { throw JTError.invalid }
    return bytes
}

extension Notification.Name {
    static let jtChanged = Notification.Name("sg.ghostbase.JerkTok.settings")
    static let jtVideoBackupChanged = Notification.Name("sg.ghostbase.JerkTok.videoBackupChanged")
}

@MainActor
enum TypeScale {
    // Resolve only fonts already registered in the current process. The fallback respects Dynamic Type.
    static func text(_ size: CGFloat,weight: Int = 400) -> UIFont {
        let scale = UIFontMetrics(forTextStyle:.body)
        for family in ["TikTok2026060101VF-Light","TikTokSans-Light"] {
            guard let variable = UIFont(name:family,size:size) else { continue }
            let variation = UIFontDescriptor.AttributeName(rawValue:kCTFontVariationAttribute as String)
            // Both registered variable fonts expose optical size and weight.
            let point = max(family == "TikTokSans-Light" ? 17:12,min(size,family == "TikTokSans-Light" ? 28:36))
            let axes: [NSNumber:NSNumber] = [NSNumber(value:0x77676874):NSNumber(value:max(300,min(900,weight))),
                                             NSNumber(value:0x6f70737a):NSNumber(value:Double(point))]
            let descriptor = variable.fontDescriptor.addingAttributes([variation:axes])
            return scale.scaledFont(for:UIFont(descriptor:descriptor,size:size))
        }
        let face = weight >= 650 ? "Bold":(weight >= 500 ? "Medium":"Regular")
        let fallback = (size > 18 ? "TikTokSansDisplay-":"TikTokSansText-") + face
        if let font = UIFont(name:fallback,size:size) { return scale.scaledFont(for:font) }
        let level: UIFont.Weight = weight >= 600 ? .semibold:(weight > 400 ? .medium:.regular)
        return scale.scaledFont(for:.systemFont(ofSize:size,weight:level))
    }
}
