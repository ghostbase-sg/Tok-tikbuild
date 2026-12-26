import ImageIO
import AVKit
import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ExportFiles: UIViewControllerRepresentable {
    let files: SharedFiles
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:files.urls,applicationActivities:nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

final class MediaWorkspace: ObservableObject {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("JerkTok-\(UUID().uuidString)",isDirectory:true)
    @Published var files: [URL] = []
    @Published var busy = false
    @Published var error = false
    @Published var output: SharedFiles?
    @Published private var export: AVAssetExportSession?
    deinit {
        export?.cancelExport()
        let url = folder
        DispatchQueue.global(qos:.utility).async { try? FileManager.default.removeItem(at:url) }
    }
    func stage(_ url: URL) throws -> URL {
        let fm = FileManager.default
        guard url.isFileURL, let type = UTType(filenameExtension:url.pathExtension),
              type.conforms(to:.image) || type.conforms(to:.movie) || type.conforms(to:.audio) else { throw JTError.invalid }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let props = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard props.isRegularFile == true, props.isSymbolicLink != true else { throw JTError.invalid }
        let dir = folder.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        let target = dir.appendingPathComponent(url.lastPathComponent)
        try fm.copyItem(at:url,to:target)
        return target
    }
    func importFiles(_ input: [URL]) {
        guard !input.isEmpty, input.count <= 100 else { error = true; return }
        busy = true
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let copies = try input.map(self.stage)
                DispatchQueue.main.async { self.files = copies; self.busy = false }
            } catch { DispatchQueue.main.async { self.busy = false; self.error = true } }
        }
    }
    func fromPhotos(_ items: [PHPickerResult]) {
        guard !items.isEmpty else { return }
        busy = true
        let results = items.map(\.itemProvider)
        func next(_ ix: Int,_ collected: [URL]) {
            if ix == results.count {
                self.files = collected
                self.busy = false
                self.error = collected.count != results.count
                return
            }
            let provider = results[ix]
            guard let type = provider.registeredTypeIdentifiers.first(where:{ id in
                guard let t = UTType(id) else { return false }
                return t.conforms(to:.movie) || t.conforms(to:.image)
            }) else { next(ix+1,collected); return }
            provider.loadFileRepresentation(forTypeIdentifier:type) { url,_ in
                let url = url.flatMap { try? self.stage($0) }
                DispatchQueue.main.async { next(ix+1,collected + (url.map { [$0] } ?? [])) }
            }
        }
        next(0,[])
    }
    func convert(_ url: URL, preset: String) {
        guard !busy, files.contains(url) else { return }
        busy = true
        let audio = preset == AVAssetExportPresetAppleM4A
        let type: AVFileType = audio ? .m4a:.mp4
        let output = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(audio ? "m4a":"mp4")
        let asset = AVURLAsset(url:url)
        Task { @MainActor in
            let presets = await AVAssetExportSession.compatibility(ofExportPreset:preset,with:asset,outputFileType:type)
            guard presets, let export = AVAssetExportSession(asset:asset,presetName:preset) else {
                busy = false; error = true; return
            }
            self.export = export
            export.outputURL = output
            export.outputFileType = type
            await export.export()
            self.export = nil
            busy = false
            if export.status == .completed { self.output = SharedFiles(urls:[output]) }
            else if export.status != .cancelled { error = true }
        }
    }
    func cancel() { export?.cancelExport() }
    var canCancel: Bool { export != nil }
    func cover(_ url: URL, at time: CMTime) {
        guard !busy else { return }
        busy = true
        let target = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let g = AVAssetImageGenerator(asset:AVURLAsset(url:url))
                g.appliesPreferredTrackTransform = true
                g.requestedTimeToleranceAfter = .zero
                g.requestedTimeToleranceBefore = .zero
                let frame = try g.copyCGImage(at:time.isNumeric ? time:.zero,actualTime:nil)
                guard let jpeg = UIImage(cgImage:frame).jpegData(compressionQuality:0.98) else { throw JTError.invalid }
                try jpeg.write(to:target,options:[.atomic,.completeFileProtection])
                DispatchQueue.main.async { self.busy = false; self.output = SharedFiles(urls:[target]) }
            } catch { DispatchQueue.main.async { self.busy = false; self.error = true } }
        }
    }
}

struct PhotoAccess: UIViewControllerRepresentable {
    let workspace: MediaWorkspace
    final class Handler: NSObject, PHPickerViewControllerDelegate {
        let owner: MediaWorkspace
        init(_ value: MediaWorkspace) { owner = value }
        func picker(_ picker: PHPickerViewController,didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated:true)
            owner.fromPhotos(results)
        }
    }
    func makeCoordinator() -> Handler { Handler(workspace) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.selectionLimit = 100
        config.selection = .ordered
        config.filter = .any(of:[.images,.videos])
        config.preferredAssetRepresentationMode = .current
        let controller = PHPickerViewController(configuration:config)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: PHPickerViewController,context: Context) {}
}

struct MediaView: View {
    @StateObject var workspace = MediaWorkspace()
    @State private var browse = false
    @State private var photos = false
    var body: some View {
        List {
            Section {
                NavigationLink { PostList(workspace:workspace) } label: {
                    Label(tr("Мои публикации в TikTok","My TikTok posts"),systemImage:"rectangle.stack.person.crop")
                }
                Button { browse = true } label: { Label(tr("Из файлов","From Files"),systemImage:"folder") }
                Button { photos = true } label: { Label(tr("Из медиатеки","From Photos"),systemImage:"photo.on.rectangle") }
            } footer: {
                Text(tr("Используйте материалы, которые разрешено сохранять. Выберите оригиналы, сохранённые в TikTok, или свои файлы. До 100 объектов за раз. Можно экспортировать по одному или вместе.",
                        "Use media you have permission to save. Choose originals saved via TikTok or your own files. Up to 100 items per batch. Export separately or together."))
            }
            if workspace.busy { ProgressView() }
            if !workspace.files.isEmpty {
                Section {
                    Button { workspace.output = SharedFiles(urls:workspace.files) } label: {
                        Label(tr("Сохранить все оригиналы","Export all originals"),systemImage:"square.and.arrow.up")
                    }
                    ForEach(workspace.files,id:\.self) { url in
                        NavigationLink { AssetPage(workspace:workspace,url:url).id(url) } label: {
                            Label(url.lastPathComponent,systemImage:"doc").lineLimit(2)
                        }
                    }
                }
            }
        }.disabled(workspace.busy)
            .fileImporter(isPresented:$browse,allowedContentTypes:[.movie,.audio,.image],allowsMultipleSelection:true) { r in
                switch r {
                case .success(let files): workspace.importFiles(files)
                case .failure: workspace.error = true
                }
            }
            .sheet(isPresented:$photos) { PhotoAccess(workspace:workspace).ignoresSafeArea() }
            .sheet(item:$workspace.output) { ExportFiles(files:$0) }
            .alert(tr("Не удалось обработать медиа","Media processing failed"),isPresented:$workspace.error) {
                Button("OK") {}
            } message: { Text(tr("Проверьте доступ, свободное место и поддержку выбранного формата.","Check access, available storage and format support.")) }
    }
}

struct AssetPage: View {
    @ObservedObject var workspace: MediaWorkspace
    let url: URL
    @State private var thumb: UIImage?
    @State private var player: AVPlayer?
    var body: some View {
        let type = UTType(filenameExtension:url.pathExtension)
        let movie = type?.conforms(to:.movie) == true
        let image = type?.conforms(to:.image) == true
        List {
            if image {
                if let thumb { Image(uiImage:thumb).resizable().scaledToFit().frame(maxHeight:340) }
            } else if let player {
                LibraryPlayer(player:player)
            }
            if workspace.busy {
                HStack {
                    ProgressView()
                    Spacer()
                    if workspace.canCancel { Button(tr("Отмена","Cancel")) { workspace.cancel() } }
                }
            } else {
                Button(tr("Сохранить оригинал","Export original")) { workspace.output = SharedFiles(urls:[url]) }
                if movie {
                    Section {
                        Button(tr("Сохранить звук M4A","Export audio as M4A")) { workspace.convert(url,preset:AVAssetExportPresetAppleM4A) }
                        Button(tr("Сохранить текущий кадр","Save current frame")) {
                            workspace.cover(url,at:player?.currentTime() ?? .zero)
                        }
                        Button("1080p") { workspace.convert(url,preset:AVAssetExportPreset1920x1080) }
                        Button("720p") { workspace.convert(url,preset:AVAssetExportPreset1280x720) }
                        Button("480p") { workspace.convert(url,preset:AVAssetExportPreset640x480) }
                    } header: { Text(tr("Конвертация","Conversion")) }
                    footer: { Text(tr("Профиль экспорта не повышает детализацию исходника.","Transcoding cannot add detail to the source.")) }
                }
            }
        }.navigationTitle(url.lastPathComponent)
            .onAppear {
                if !image && player == nil { player = AVPlayer(url:url) }
                if image { loadThumbnail() }
            }
            .onDisappear { player?.pause() }
    }
    func loadThumbnail() {
        DispatchQueue.global(qos:.userInitiated).async {
            let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                           kCGImageSourceCreateThumbnailWithTransform:true,
                           kCGImageSourceThumbnailMaxPixelSize:1200] as CFDictionary
            guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src,0,options) else { return }
            DispatchQueue.main.async { thumb = UIImage(cgImage:cg) }
        }
    }
}
