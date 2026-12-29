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
                Button {
                    if selection.wrappedValue != value { selection.wrappedValue = value }
                } label: {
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
            }.fixedSize(horizontal:false,vertical:true).padding(.vertical,9).frame(minHeight:49).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(label(selection.wrappedValue))
    }
}

extension Model {
    func preference<T>(_ path: WritableKeyPath<Settings,T?>,_ fallback: T) -> Binding<T> {
        Binding(get:{ self.config[keyPath:path] ?? fallback },set:{ self.config[keyPath:path] = $0 })
    }
}

// The menu gesture is shared by the dedicated download, playback and feed pages.
var postMenuHint:String {
    tr("Коснитесь видео двумя пальцами или удерживайте стрелку загрузки.",
       "Tap the video with two fingers or hold the download arrow.")
}

/// Show the current value here, but edit it in the section that owns it.
struct RelatedSetting: View {
    @ObservedObject private var model = Model.shared
    let flag: Flag
    let title: String
    let hint: String

    init(_ flag: Flag,title: String,hint: String) {
        self.flag = flag
        self.title = title
        self.hint = hint
    }

    var body: some View {
        let value = model.config[flag] ? tr("Вкл.","On"):tr("Выкл.","Off")
        NavigationLink {
            PanelScreen(panel:flag.section,target:flag.rawValue)
        } label: {
            SettingValue {
                VStack(alignment:.leading,spacing:4) {
                    Text(title).foregroundColor(.primary)
                    Text(hint).tokFont(13).foregroundColor(TokPalette.detail).lineSpacing(1)
                }.fixedSize(horizontal:false,vertical:true).multilineTextAlignment(.leading)
            } value: {
                HStack(spacing:8) {
                    Text(value).font(.subheadline).foregroundColor(TokPalette.detail).fixedSize()
                    NextArrow()
                }
            }
            .padding(.vertical,12).frame(minHeight:50).contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .accessibilityLabel(title).accessibilityValue(value).accessibilityHint(hint)
        .accessibilityIdentifier("JerkTok.related."+flag.rawValue)
        .indexed(flag.rawValue)
    }
}

private struct PostButtonPreview: View {
    @ObservedObject private var model = Model.shared
    var position:Double?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var drag:CGPoint?
    @Namespace private var preview
    private func height(_ point:CGPoint,in size:CGSize) -> Double {
        let p = (point.y-28)/max(1,size.height-56)
        return (min(1,max(0,Double(p)))*20).rounded()/20
    }
    var body: some View {
        let config = model.config
        GeometryReader { proxy in
            let size = proxy.size
            let left = drag.map { $0.x < size.width/2 } ?? config[.toolsOnLeft]
            let value = drag.map { height($0,in:size) } ?? position ?? config.toolPosition ?? 0
            ZStack {
                TwilightPreview()
                Color.black.opacity(0.17)
                Text(drag == nil ? tr("Перетащите стрелку","Drag the arrow"):"\(Int((value*100).rounded()))%")
                    .tokFont(13,weight:570).monospacedDigit()
                    .multilineTextAlignment(.center).foregroundColor(.white)
                    .shadow(color:.black.opacity(0.55),radius:3,y:1)
                    .padding(.horizontal,52).allowsHitTesting(false)
                Image(systemName:"arrow.down.to.line")
                    .font(.system(size:24,weight:.semibold)).foregroundColor(.white)
                    .shadow(color:.black.opacity(0.55),radius:2,y:1)
                    .frame(width:44,height:44).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:3,coordinateSpace:.named(preview))
                        .updating($drag) { value,state,_ in state = value.location }
                        .onEnded { value in
                            var updated = model.config
                            updated[.toolsOnLeft] = value.location.x < size.width/2
                            updated.toolPosition = height(value.location,in:size)
                            guard updated != model.config else { return }
                            model.config = updated
                            if model.config == updated { UISelectionFeedbackGenerator().selectionChanged() }
                        })
                    .position(x:left ? 30:size.width-30,y:28+CGFloat(value)*(size.height-56))
                    .animation(reduced || drag != nil ? nil:.easeInOut(duration:0.18),value:left)
            }.coordinateSpace(name:preview)
        }
        // The switch and slider expose the same choices to VoiceOver.
        .accessibilityHidden(true).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height:135).clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
    }
}

struct DownloadSettings: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var draft:Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            Card(tr("Видео без водяного знака","Watermark-free videos")) {
                Note(tr("Нажмите «Поделиться» → «Сохранить видео» или удерживайте ролик и выберите сохранение. Если доступна только обычная копия TikTok, приложение спросит перед загрузкой.",
                        "Tap Share → Save video, or hold the video and choose Save. If only TikTok’s standard copy is available, you’ll be asked before downloading it."))
                    .padding(.top,12)
                VStack(alignment:.leading,spacing:0) {
                    ChoiceRow(title:tr("Качество видео","Video quality"),values:VideoSize.allCases,
                              selection:model.preference(\.videoSize,.source),label:{ $0.title })
                    Note(qualityHint).padding(.bottom,12)
                }.indexed("videoQuality")
                Divider()
                ChoiceRow(title:tr("Сохранять в","Save to"),values:SaveTo.allCases,
                          selection:model.preference(\.saveTo,.photos),label:{ $0.title }).indexed("saveTo")
                if c[.saveAudio] && (c.saveTo ?? .photos) == .photos {
                    Note(tr("Для аудио откроются «Файлы».","Audio opens in Files.")).padding(.bottom,12)
                }
            }
            Card(tr("Стрелка загрузки","Download arrow")) {
                VStack(alignment:.leading,spacing:10) {
                    Note(tr("Нажмите, чтобы скачать видео. Удерживайте для разового выбора качества.",
                            "Tap to save the video. Hold to choose the quality for this download."))
                    PostButtonPreview(position:draft)
                    Note(tr("Стрелки может не быть, если автор ограничил загрузку или нет копии без водяного знака. Чтобы открыть меню без стрелки, коснитесь видео двумя пальцами.",
                            "The arrow may be hidden if the creator restricts downloads or there’s no watermark-free copy. Tap the video with two fingers to open the menu without the arrow."))
                }.padding(.top,12).indexed("videoButton")
                SettingLine(.toolsOnLeft)
                Divider()
                ValueSlider(title:tr("Отступ сверху","Distance from top"),value:model.preference(\.toolPosition,0),
                            range:0...1,step:0.05,label:{ "\(Int(($0*100).rounded()))%" },preview:{ draft = $0 })
            }
            Card(tr("Фото и звук","Photos and audio")) {
                SettingLine(.saveImages,
                    hint:tr("Нажмите на стрелку, чтобы сохранить карусель. Удерживайте для выбора фото. На некоторых снимках может остаться водяной знак.",
                            "Tap the arrow to save a carousel. Hold it to pick a photo. Some photos may include a watermark."))
                if c[.saveImages] {
                    Note(tr("Для фото и стикеров нажмите ••• у комментария.",
                            "To save a photo or sticker, tap ••• on a comment."))
                        .padding(.bottom,12)
                }
                Divider()
                SettingLine(.saveAudio,hint:tr("Добавить в меню сохранение звука в M4A.",
                                               "Add an option to save audio as M4A."))
                Divider()
                RelatedSetting(.voiceNotes,title:tr("Голосовые сообщения","Voice messages"),
                               hint:tr("Кнопка сохранения в чатах настраивается в разделе «Сообщения».",
                                       "Set up the save button for chats in Direct messages."))
            }
            Note(tr("Файлы загружаются напрямую из TikTok, если автор разрешил сохранение.",
                    "Files come directly from TikTok when the creator allows downloads."))
        }.animation(reduced ? nil:.easeInOut(duration:0.2),value:c[.saveAudio])
            .animation(reduced ? nil:.easeInOut(duration:0.2),value:c[.saveImages])
    }
    private var qualityHint: String {
        switch model.config.videoSize ?? .source {
        case .source:
            return tr("Лучшее доступное качество без перекодирования.",
                      "Best available quality without re-encoding.")
        case .hd1080,.hd720:
            return tr("Видео с большим разрешением уменьшатся на устройстве. Остальные сохранятся как есть.",
                      "Larger videos are resized on this device. Smaller videos keep their original quality.")
        }
    }
}
