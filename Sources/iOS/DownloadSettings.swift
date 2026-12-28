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

struct PostButtonPreview: View {
    @ObservedObject private var model = Model.shared
    var position: Double?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var open = false
    var body: some View {
        let c = model.config
        let left = c[.toolsOnLeft]
        let side: Alignment = left ? .leading:.trailing
        ZStack(alignment:side) {
            TwilightPreview()
            Color.black.opacity(0.13)
            Capsule().fill(.white.opacity(0.8)).frame(width:84,height:4).frame(maxWidth:.infinity).offset(y:67)
            if !open {
                HStack(spacing:5) {
                    if !left { Text(tr("Попробуйте","Try it")); Image(systemName:"arrow.right") }
                    else { Image(systemName:"arrow.left"); Text(tr("Попробуйте","Try it")) }
                }.font(.footnote.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal,10).padding(.vertical,6)
                    .background(.black.opacity(0.46),in:Capsule())
                    .padding(.horizontal,70).offset(y:CGFloat(position ?? c.toolPosition ?? 0)*80-40)
            } else {
                VStack(alignment:.leading,spacing:9) {
                    if c.hasMedia {
                        Label(c[.saveMedia] || c[.saveImages] ? (c.videoCopy ?? .best).title:Flag.saveAudio.title,
                              systemImage:"arrow.down.circle")
                        Label((c.saveTo ?? .photos).title,systemImage:(c.saveTo ?? .photos).icon)
                    } else {
                        Label(tr("Настройки JerkTok","JerkTok settings"),systemImage:"slider.horizontal.3")
                    }
                }.font(.footnote.weight(.medium)).padding(12)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:13,style:.continuous))
                    .padding(.horizontal,68).transition(.opacity.combined(with:.scale(scale:0.96)))
            }
            Button { open.toggle() } label: {
                Image(systemName:open ? "xmark":(c.hasMedia ? "arrow.down.to.line":"ellipsis"))
                    .font(.system(size:18,weight:.semibold)).foregroundColor(.white)
                    .frame(width:44,height:44).background(.black.opacity(0.47),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.20),lineWidth:0.5))
            }
            .accessibilityLabel(tr("Предпросмотр кнопки на видео","Preview video button"))
            .padding(.horizontal,12).offset(y:CGFloat(position ?? c.toolPosition ?? 0)*80-40)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height:156).clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
        .animation(reduceMotion ? nil:.spring(response:0.34,dampingFraction:0.86),value:left)
        .animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:open)
    }
}

struct DownloadSettings: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var size
    @State private var draft: Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            Card(tr("Кнопка JerkTok на публикациях","JerkTok button on posts")) {
                SettingLine(.saveMedia,symbol:"video",hint:tr("Без водяного знака, если автор и TikTok разрешают такую копию.","Includes a watermark-free option when the creator and TikTok allow it."))
                Divider().padding(.leading,34)
                SettingLine(.saveImages,symbol:"photo.on.rectangle",hint:tr("Один снимок или вся карусель. В комментариях откройте ••• для фото и стикеров.","Choose one photo or the full carousel. Tap ••• on a comment to save a photo or sticker."))
                Divider().padding(.leading,34)
                SettingLine(.saveAudio,symbol:"waveform",hint:tr("Сохранять звук из видео в M4A, когда это разрешено.","Save the audio as M4A when the video allows it."))
            }
            if c[.saveMedia] || c[.saveImages] {
                Card(tr("Копия для загрузки","Download preference")) {
                    VStack(spacing:0) {
                        ForEach(VideoCopy.allCases,id:\.self) { choice in
                            if choice != .best { Divider().padding(.leading,32) }
                            copyRow(choice)
                        }
                        Note(copyHint).padding(.bottom,12)
                    }.indexed("videoCopy")
                    if c[.saveMedia] {
                        Divider()
                        ChoiceRow(title:tr("Качество видео","Video quality"),values:VideoSize.allCases,
                                  selection:model.preference(\.videoSize,.source),label:{ $0.title }).indexed("videoQuality")
                    }
                    Divider()
                    SettingLine(.quickSave,symbol:"bolt",hint:tr("Коснитесь кнопки, чтобы сохранить видео или всю карусель. Удерживайте её для вызова меню.","Tap to save the video or full carousel. Hold for the menu."))
                }
            }
            if c.hasMedia {
                Card(tr("Куда сохранять","Save to")) {
                    let columns = Array(repeating:GridItem(.flexible(),spacing:6),count:size.isAccessibilitySize ? 1:3)
                    LazyVGrid(columns:columns,spacing:6) {
                        ForEach(SaveTo.allCases,id:\.self) { place in destination(place) }
                    }.padding(.vertical,10)
                    if c[.saveAudio] && (c.saveTo ?? .photos) == .photos {
                        Note(tr("Аудио откроется в «Файлах».","Audio opens in Files.")).padding(.bottom,12)
                    }
                }.indexed("saveTo")
            }
            if c.hasPostMenu {
                Card(tr("Кнопка на видео","Video button")) {
                    PostButtonPreview(position:draft).padding(.top,13).indexed("videoButton")
                    SettingLine(.toolsOnLeft)
                    Divider()
                    ValueSlider(title:tr("Отступ сверху","Distance from top"),value:model.preference(\.toolPosition,0),
                                range:0...1,step:0.05,label:{ "\(Int(($0*100).rounded()))%" },preview:{ draft = $0 })
                }
            }
        }.animation(reduceMotion ? nil:.easeInOut(duration:0.23),value:c.enabled)
    }
    private func copyRow(_ choice:VideoCopy) -> some View {
        let selected = choice == (model.config.videoCopy ?? .best)
        return Button { model.config.videoCopy = choice } label: {
            HStack(spacing:11) {
                Image(systemName:selected ? "checkmark.circle.fill":"circle")
                    .font(.system(size:19,weight:.medium))
                    .foregroundColor(selected ? model.config.readableTint:Color.secondary.opacity(0.6))
                    .frame(width:21)
                Text(choice.title).foregroundColor(.primary).multilineTextAlignment(.leading)
                Spacer(minLength:4)
            }.padding(.vertical,10).frame(minHeight:51).contentShape(Rectangle())
        }.buttonStyle(RowPress())
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier("JerkTok.download."+choice.rawValue)
    }
    private var copyHint: String {
        switch model.config.videoCopy ?? .best {
        case .best: return tr("В меню первой идёт разрешённая копия без знака. Если её нет, быстрая загрузка сохранит обычную.",
                              "A permitted watermark-free copy comes first in the menu. One-tap save falls back to the standard file.")
        case .clean: return tr("Быстрая загрузка сохранит только файл без знака. Обычную копию можно выбрать вручную в меню.",
                               "One-tap save requires a watermark-free file. You can still choose the standard copy in the menu.")
        case .standard: return tr("На первом месте обычный файл TikTok. На нём может быть водяной знак.",
                                  "Show TikTok’s standard file first. It may have a watermark.")
        }
    }
    private func destination(_ place: SaveTo) -> some View {
        let selected = (model.config.saveTo ?? .photos) == place
        let tint = model.config.tint
        return Button { model.config.saveTo = place } label: {
            VStack(spacing:7) {
                Image(systemName:place.icon).font(.system(size:20,weight:.medium))
                Text(place.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:69)
                .foregroundColor(selected ? model.config.contrastOnTint:.primary)
                .background(selected ? tint:Color.secondary.opacity(0.07),
                            in:RoundedRectangle(cornerRadius:11,style:.continuous))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
