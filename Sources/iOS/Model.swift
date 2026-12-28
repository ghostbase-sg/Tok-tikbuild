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

final class Model: ObservableObject {
    static let shared = Model()
    private let defaults = UserDefaults.standard
    private let key = "sg.ghostbase.JerkTok.v1"
    @Published var config: Settings {
        didSet {
            guard config != oldValue else { return }
            if let data = try? config.encode() { defaults.set(data,forKey:key) }
            rules = FilterRules(config)
            NotificationCenter.default.post(name:.jtChanged,object:nil)
        }
    }
    private(set) var rules: FilterRules
    var ru: Bool {
        config.language == .ru || (config.language == .auto && (Locale.preferredLanguages.first ?? "").hasPrefix("ru"))
    }
    func t(_ ru: String,_ en: String) -> String { self.ru ? ru : en }
    init() {
        var c = defaults.data(forKey:key).flatMap { try? Settings.decode($0) } ?? Settings()
        if !c[.remember] { c.speed = 1 }
        config = c
        rules = FilterRules(c)
    }
    func toggle(_ flag: Flag) -> Binding<Bool> {
        Binding(get:{self.config[flag]},set:{self.config[flag] = $0})
    }
    func setPinned(_ flag: Flag,_ on: Bool) {
        var values = config.pinned ?? []
        if on {
            guard !values.contains(flag), values.count < 5 else { return }
            values.append(flag)
        } else { values.removeAll { $0 == flag } }
        config.pinned = values.isEmpty ? nil:values
    }
}

func tr(_ ru: String,_ en: String) -> String { Model.shared.t(ru,en) }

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

extension Notification.Name { static let jtChanged = Notification.Name("sg.ghostbase.JerkTok.settings") }

@MainActor
enum TypeScale {
    // Resolve only fonts already registered in the current process. The fallback respects Dynamic Type.
    static func text(_ size: CGFloat,weight: Int = 400) -> UIFont {
        let scale = UIFontMetrics(forTextStyle:.body)
        for family in ["TikTok2026060101VF-Light","TikTokSans-Light"] {
            guard let variable = UIFont(name:family,size:size) else { continue }
            let variation = UIFontDescriptor.AttributeName(rawValue:kCTFontVariationAttribute as String)
            let axes: [NSNumber:NSNumber] = [NSNumber(value:0x77676874):NSNumber(value:weight)]
            let descriptor = variable.fontDescriptor.addingAttributes([variation:axes])
            return scale.scaledFont(for:UIFont(descriptor:descriptor,size:size))
        }
        let level: UIFont.Weight = weight >= 600 ? .semibold:(weight > 400 ? .medium:.regular)
        return scale.scaledFont(for:.systemFont(ofSize:size,weight:level))
    }
}
