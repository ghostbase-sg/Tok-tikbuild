import SwiftUI

struct ChoiceRow<T: Hashable>: View {
    let title: String
    let values: [T]
    let selection: Binding<T>
    let label: (T) -> String
    var body: some View {
        Menu {
            ForEach(values,id:\.self) { value in
                Button { selection.wrappedValue = value } label: {
                    if value == selection.wrappedValue { Label(label(value),systemImage:"checkmark") }
                    else { Text(label(value)) }
                }
            }
        } label: {
            HStack(spacing:8) {
                Text(title).foregroundColor(.primary).multilineTextAlignment(.leading).layoutPriority(1)
                Spacer(minLength:4)
                Text(label(selection.wrappedValue)).font(.subheadline)
                    .foregroundColor(.secondary).multilineTextAlignment(.trailing)
                Image(systemName:"chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundColor(.secondary)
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
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var open = false
    var body: some View {
        let c = model.config
        let left = c[.toolsOnLeft]
        let side: Alignment = left ? .leading:.trailing
        ZStack(alignment:side) {
            LinearGradient(colors:[Color(red:0.11,green:0.13,blue:0.19), Color(red:0.27,green:0.22,blue:0.38),
                                  Color(red:0.09,green:0.10,blue:0.14)],startPoint:.topLeading,endPoint:.bottomTrailing)
            Circle().fill(LinearGradient(colors:[Color(red:0.99,green:0.55,blue:0.46), Color(red:0.56,green:0.27,blue:0.55)],
                                           startPoint:.topLeading,endPoint:.bottomTrailing))
                .frame(width:102,height:102).frame(maxWidth:.infinity).offset(y:24)
            Capsule().fill(.white.opacity(0.8)).frame(width:84,height:4).frame(maxWidth:.infinity).offset(y:67)
            if !open {
                HStack(spacing:5) {
                    if !left { Text(tr("Попробуйте","Try it")); Image(systemName:"arrow.right") }
                    else { Image(systemName:"arrow.left"); Text(tr("Попробуйте","Try it")) }
                }.font(.footnote.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal,70).offset(y:CGFloat(c.toolPosition ?? 0)*80-40)
            } else {
                VStack(alignment:.leading,spacing:9) {
                    Label(c[.saveMedia] ? (c.videoCopy ?? .best).title:tr("Действия","Actions"),systemImage:"arrow.down.circle")
                    Label((c.saveTo ?? .photos).title,systemImage:(c.saveTo ?? .photos).icon)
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
            .padding(.horizontal,12).offset(y:CGFloat(c.toolPosition ?? 0)*80-40)
        }
        .frame(height:156).clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
        .animation(reduceMotion ? nil:.spring(response:0.34,dampingFraction:0.86),value:left)
        .animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:open)
    }
}

struct DownloadSettings: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        let c = model.config
        SettingsPage {
            Card(tr("В меню публикации","In the post menu")) {
                SettingLine(.saveMedia,symbol:"video",hint:tr("Без водяного знака, если автор и TikTok разрешают такую копию.","Includes a watermark-free option when the creator and TikTok allow it."))
                Divider()
                SettingLine(.saveImages,symbol:"photo.on.rectangle",hint:tr("Отдельные снимки и вся карусель. В комментариях — фото и стикеры.","One photo or the full carousel. Includes comment photos and stickers."))
                Divider()
                SettingLine(.saveAudio,symbol:"waveform",hint:tr("Аудиодорожка из разрешённого видео в формате M4A.","Extract M4A audio from a permitted video."))
            }
            if c.hasMedia {
                Card(tr("Куда сохранять","Save to")) {
                    HStack(spacing:6) {
                        ForEach(SaveTo.allCases,id:\.self) { place in destination(place) }
                    }.padding(.vertical,10)
                    if c[.saveAudio] && (c.saveTo ?? .photos) == .photos {
                        Note(tr("Аудио откроется в «Файлах».","Audio opens in Files.")).padding(.bottom,12)
                    }
                }
                if c[.saveMedia] || c[.saveImages] {
                    Card(tr("По умолчанию","Defaults")) {
                        ChoiceRow(title:tr("Копия","Copy"),values:VideoCopy.allCases,
                                  selection:model.preference(\.videoCopy,.best),label:{ $0.title })
                        if c[.saveMedia] {
                            Divider()
                            ChoiceRow(title:tr("Качество","Quality"),values:VideoSize.allCases,
                                      selection:model.preference(\.videoSize,.source),label:{ $0.title })
                        }
                        Divider()
                        SettingLine(.quickSave,symbol:"bolt",hint:tr("Коснитесь для загрузки ролика или всей карусели. Удерживайте для меню.","Tap to save the video or full carousel. Hold for the menu."))
                    }
                    Note(copyHint)
                }
            }
            if c.hasPostMenu {
                Card(tr("Кнопка на видео","Video button")) {
                    PostButtonPreview().padding(.top,13)
                    SettingLine(.toolsOnLeft)
                    Divider()
                    HStack {
                        Text(tr("Высота","Height"))
                        Slider(value:model.preference(\.toolPosition,0),in:0...1,step:0.05)
                            .accessibilityLabel(tr("Отступ сверху","Distance from top"))
                    }.frame(minHeight:52)
                }
            }
        }.animation(reduceMotion ? nil:.easeInOut(duration:0.23),value:c.enabled)
    }
    private var copyHint: String {
        switch model.config.videoCopy ?? .best {
        case .best: return tr("Для быстрой загрузки сначала ищем разрешённую копию без знака. Если её нет, сохраняем обычную.","One-tap save prefers a permitted watermark-free file and otherwise saves the standard copy.")
        case .clean: return tr("Быстрая загрузка остановится, если доступна только обычная копия. Её можно выбрать вручную.","One-tap save stops if only the standard copy is available. You can still select it manually.")
        case .standard: return tr("Быстрая загрузка использует обычный файл TikTok. На нём может быть водяной знак.","One-tap save uses TikTok’s standard download, which may have a watermark.")
        }
    }
    private func destination(_ place: SaveTo) -> some View {
        let selected = (model.config.saveTo ?? .photos) == place
        let tint = model.config.accent.color
        return Button { model.config.saveTo = place } label: {
            VStack(spacing:7) {
                Image(systemName:place.icon).font(.system(size:20,weight:.medium))
                Text(place.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:69)
                .foregroundColor(selected ? tint:.primary)
                .background(selected ? tint.opacity(0.1):Color.secondary.opacity(0.07),
                            in:RoundedRectangle(cornerRadius:11,style:.continuous))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
