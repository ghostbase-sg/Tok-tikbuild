import SwiftUI
import UIKit
import UniformTypeIdentifiers
import SafariServices

extension Tint {
    var color: Color {
        switch self {
        case .rose: return Color(red:0.98,green:0.15,blue:0.34)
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
            changed?()
        }
    }
    var changed: (() -> Void)?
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

struct WebPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url:url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct LinkTools: View {
    @ObservedObject var model = Model.shared
    @State private var input = ""
    @State private var web = false
    @State private var copied = false
    var clean: URL? { CleanLink.make(input) }
    var body: some View {
        Form {
            Section {
                TextField("https://www.tiktok.com/…",text:$input)
                    .keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
                    .onChange(of:input) { _ in copied = false }
                Button { input = UIPasteboard.general.string ?? "" } label: {
                    Label(tr("Вставить ссылку","Paste link"),systemImage:"doc.on.clipboard")
                }
            } footer: {
                Text(tr("Обработка на устройстве. Сокращённые ссылки не разворачиваются.","Cleaned on this device. Short links are not expanded."))
            }
            if let url = clean {
                Section {
                    Text(url.absoluteString).font(.callout).textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = url.absoluteString
                        copied = true
                    } label: {
                        Label(copied ? tr("Скопировано","Copied") : tr("Копировать","Copy"),systemImage:copied ? "checkmark":"doc.on.doc")
                    }
                    Button { web = true } label: { Label(tr("Открыть в Safari","Open in Safari"),systemImage:"safari") }
                }
                if let date = CleanLink.postDate(url) {
                    Section {
                        Text(date.formatted(date:.long,time:.standard)).monospacedDigit()
                    } header: { Text(tr("Оценка времени по ID","Time estimated from ID")) }
                    footer: { Text(tr("Фактическое время публикации может отличаться.","The actual publication time may differ.")) }
                }
            } else if !input.isEmpty {
                Text(tr("Нужна HTTPS-ссылка на TikTok.","Enter a TikTok HTTPS URL.")).foregroundColor(.secondary)
            }
        }
        .navigationTitle(tr("Чистые ссылки","Clean links"))
        .sheet(isPresented:$web) { if let url = clean { WebPage(url:url).ignoresSafeArea() } }
    }
}
