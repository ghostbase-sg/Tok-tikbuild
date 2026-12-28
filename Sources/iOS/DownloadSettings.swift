import SwiftUI

struct ChoiceRow<T: Hashable>: View {
    let title: String
    let values: [T]
    let selection: Binding<T>
    let label: (T) -> String
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        Menu {
            ForEach(values,id:\.self) { value in
                Button { selection.wrappedValue = value } label: {
                    if value == selection.wrappedValue { Label(label(value),systemImage:"checkmark") }
                    else { Text(label(value)) }
                }
            }
        } label: {
            SettingValue {
                Text(title).foregroundColor(.primary).multilineTextAlignment(.leading).layoutPriority(1)
            } value: {
                HStack(spacing:8) {
                    Text(label(selection.wrappedValue)).font(.subheadline)
                        .foregroundColor(TokPalette.detail).multilineTextAlignment(size.isAccessibilitySize ? .leading:.trailing)
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:12,weight:.semibold)).foregroundColor(.secondary)
                }
            }.fixedSize(horizontal:false,vertical:true).padding(.vertical,10).frame(minHeight:52).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

extension Model {
    func preference<T>(_ path: WritableKeyPath<Settings,T?>,_ fallback: T) -> Binding<T> {
        Binding(get:{ self.config[keyPath:path] ?? fallback },set:{ self.config[keyPath:path] = $0 })
    }
}

private struct PostButtonPreview: View {
    @ObservedObject private var model = Model.shared
    var position: Double?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var open = false
    var body: some View {
        let c = model.config
        let left = c[.toolsOnLeft]
        let side: Alignment = left ? .leading:.trailing
        let y = CGFloat(position ?? c.toolPosition ?? 0)*72 - 36
        let place = c.saveTo ?? .photos
        let quality = c.videoSize ?? .source
        ZStack(alignment:side) {
            TwilightPreview().accessibilityHidden(true)
            Color.black.opacity(0.13)
            Capsule().fill(.white.opacity(0.8)).frame(width:84,height:4).frame(maxWidth:.infinity).offset(y:61)
            if !open {
                HStack(spacing:5) {
                    if left { Image(systemName:"arrow.left") }
                    Text(tr("Попробуйте","Try it"))
                    if !left { Image(systemName:"arrow.right") }
                }.font(.footnote.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal,10).padding(.vertical,6)
                    .background(.black.opacity(0.46),in:Capsule())
                    .padding(.horizontal,67).offset(y:y).accessibilityHidden(true)
            } else {
                VStack(alignment:.leading,spacing:9) {
                    Label(quality.title,systemImage:"video")
                    Label(place.title,systemImage:place.icon)
                }.font(.footnote.weight(.medium)).padding(12)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:13,style:.continuous))
                    .padding(.leading,left ? 66:12).padding(.trailing,left ? 12:66)
                    .transition(.opacity).accessibilityHidden(true)
            }
            Button { open.toggle() } label: {
                Image(systemName:open ? "xmark":"arrow.down.to.line")
                    .font(.system(size:18,weight:.semibold)).foregroundColor(.white)
                    .frame(width:44,height:44).background(.black.opacity(0.47),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.20),lineWidth:0.5))
            }
            .accessibilityLabel(tr("Предпросмотр кнопки на видео","Preview video button"))
            .accessibilityValue(open ? quality.title + ", " + place.title:
                (left ? tr("Слева","On the left"):tr("Справа","On the right")))
            .accessibilityHint(open ? tr("Закрыть пример","Close preview"):
                tr("Показать качество и место сохранения. Файл не загружается.","Preview quality and destination without downloading."))
            .padding(.horizontal,12).offset(y:y)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height:144).clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))
        .animation(reduced ? nil:.spring(response:0.34,dampingFraction:0.86),value:left)
        .animation(reduced ? nil:.easeInOut(duration:0.2),value:open)
    }
}

struct DownloadSettings: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var size
    @State private var draft: Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            Card {
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:9) {
                        Image(systemName:"arrow.down.circle.fill")
                            .font(.system(size:21,weight:.medium))
                            .foregroundColor(c.readableTint).accessibilityHidden(true)
                        Text(tr("Видео без водяного знака","Watermark-free videos"))
                            .tokFont(17,weight:650).fixedSize(horizontal:false,vertical:true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Note(tr("Нажмите на стрелку в ленте, чтобы сохранить доступную копию без знака. Удерживайте стрелку для меню.",
                            "Tap the arrow in the feed to save a watermark-free copy when available. Touch and hold for the menu."))
                }.padding(.vertical,13).accessibilityIdentifier("JerkTok.download.video")
                Divider()
                VStack(alignment:.leading,spacing:0) {
                    ChoiceRow(title:tr("Качество видео","Video quality"),values:VideoSize.allCases,
                              selection:model.preference(\.videoSize,.source),label:{ $0.title })
                    Note(qualityHint).padding(.bottom,12)
                }.indexed("videoQuality")
            }
            Card(tr("Куда сохранять","Save to")) {
                let columns = Array(repeating:GridItem(.flexible(),spacing:6),count:size.isAccessibilitySize ? 1:3)
                LazyVGrid(columns:columns,spacing:6) {
                    ForEach(SaveTo.allCases,id:\.self) { place in destination(place) }
                }.padding(.vertical,10)
                if c[.saveAudio] && (c.saveTo ?? .photos) == .photos {
                    Note(tr("Аудио откроется в «Файлах».","Audio opens in Files.")).padding(.bottom,12)
                }
            }.indexed("saveTo")
            Card(tr("Кнопка на видео","Video button")) {
                PostButtonPreview(position:draft).padding(.top,13).indexed("videoButton")
                SettingLine(.toolsOnLeft)
                Divider()
                ValueSlider(title:tr("Отступ сверху","Distance from top"),value:model.preference(\.toolPosition,0),
                            range:0...1,step:0.05,label:{ "\(Int(($0*100).rounded()))%" },preview:{ draft = $0 })
            }
            Card(tr("Дополнительно","More downloads")) {
                SettingLine(.saveImages,symbol:"photo.on.rectangle",
                    hint:tr("Нажмите на стрелку для всей карусели, удерживайте для выбора фото. Если копии без знака нет, на фото может остаться водяной знак.",
                            "Tap for the full carousel or hold to pick a photo. Photos may include a watermark when a clean copy isn’t available."))
                if c[.saveImages] {
                    Note(tr("Фото и стикеры из комментариев можно сохранить через меню ••• рядом со временем.",
                            "Use ••• next to the time on a comment to save a photo or sticker."))
                        .padding(.bottom,12)
                }
                Divider().padding(.leading,34)
                SettingLine(.saveAudio,symbol:"waveform",
                    hint:tr("Сохранять звук из видео в M4A, когда это разрешено.",
                            "Save audio as M4A when the video allows it."))
            }
            HStack(alignment:.top,spacing:5) {
                Image(systemName:"lock").font(.footnote.weight(.medium))
                    .foregroundColor(TokPalette.detail).accessibilityHidden(true)
                Note(tr("Файлы загружаются напрямую с серверов TikTok. JerkTok не передаёт ссылки сторонним сервисам.",
                        "Files come directly from TikTok. JerkTok doesn’t send links to other services."))
            }.padding(.horizontal,3)
        }.animation(reduced ? nil:.easeInOut(duration:0.2),value:c[.saveAudio])
            .animation(reduced ? nil:.easeInOut(duration:0.2),value:c[.saveImages])
    }
    private var qualityHint: String {
        switch model.config.videoSize ?? .source {
        case .source:
            return tr("Исходный размер — лучшее доступное качество без перекодирования.",
                      "Original size keeps the best available quality without re-encoding.")
        case .hd1080,.hd720:
            return tr("Видео большего размера уменьшится на устройстве. Для остальных сохранится исходное качество.",
                      "Larger videos are resized on this device. Smaller videos keep their original quality.")
        }
    }
    private func destination(_ place: SaveTo) -> some View {
        let selected = (model.config.saveTo ?? .photos) == place
        let tint = model.config.tint
        return Button {
            guard !selected else { return }
            model.config.saveTo = place
            if model.config.saveTo == place { UISelectionFeedbackGenerator().selectionChanged() }
        } label: {
            VStack(spacing:7) {
                Image(systemName:place.icon).font(.system(size:20,weight:.medium)).accessibilityHidden(true)
                Text(place.title).font(.footnote.weight(.medium))
                    .lineLimit(size.isAccessibilitySize ? nil:1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:69)
                .foregroundColor(selected ? model.config.contrastOnTint:.primary)
                .background(selected ? tint:Color.secondary.opacity(0.07),
                            in:RoundedRectangle(cornerRadius:11,style:.continuous))
        }.buttonStyle(RowPress())
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier("JerkTok.download.destination."+place.rawValue)
    }
}
