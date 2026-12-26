import SwiftUI
import UIKit
import UniformTypeIdentifiers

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
