import SwiftUI

struct PlayerSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var thickness: Double?
    @State private var rate: Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            Card(tr("На видео в ленте","Feed videos")) {
                VStack(spacing:4) {
                    ValueSlider(title:tr("Скорость","Speed"),value:$model.config.speed,range:0.25...3,step:0.25,
                                label:{ PostTools.speedTitle($0) },preview:{ rate = $0 })
                    SettingChoices(columns:3,spacing:5) {
                        ForEach([0.5,1.0,1.5,2.0,3.0],id:\.self) { value in
                            let on = abs((rate ?? c.speed)-value) < 0.001
                            Button { model.config.speed = value } label: {
                                Text(PostTools.speedTitle(value))
                                    .font(.subheadline.monospacedDigit().weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                                    .padding(.vertical,4).frame(maxWidth:.infinity,minHeight:35)
                                    .foregroundColor(on ? c.contrastOnTint:.primary)
                                    .background(on ? c.tint:Color.secondary.opacity(0.09),in:Capsule())
                                    .frame(minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(RowPress()).accessibilityAddTraits(on ? .isSelected:[])
                        }
                    }.padding(.bottom,10)
                }.indexed("speed")
                Divider()
                SettingLine(.remember,hint:tr("После перезапуска скорость останется той же.","Keep this speed when you reopen TikTok."))
                Divider()
                SettingLine(.speedMenu,hint:tr("Меняйте скорость через кнопку JerkTok на видео.",
                                               "Use the JerkTok button on a video to change speed."))
            }
            Card(tr("Перемотка","Seeking")) {
                SettingLine(.progress,hint:tr("Перетаскивайте ползунок на роликах с перемоткой.",
                                              "Drag the slider to seek on videos that allow it."))
                if c[.progress] {
                    VStack(spacing:0) {
                        TimelinePreview(width:CGFloat(thickness ?? c.progressWidth ?? 2),tint:c.tint)
                        ValueSlider(title:tr("Толщина шкалы","Bar thickness"),value:model.preference(\.progressWidth,2),
                                    range:1...6,step:1,label:{ tr("\(Int($0)) пт","\(Int($0)) pt") },preview:{ thickness = $0 })
                    }.indexed("progressWidth")
                }
            }
            Card(tr("За пределами приложения","Outside the app")) {
                SettingLine(.background,symbol:"headphones",hint:tr("Продолжать воспроизведение, когда плеер поддерживает фоновый звук.",
                                                                   "Keep playing when the player supports background audio."))
                Divider().padding(.leading,34)
                SettingLine(.pip,symbol:"pip.enter",hint:tr("Кнопка появится на совместимых роликах.",
                                                          "Show a floating window button on supported videos."))
            }
            Card(tr("Истории","Stories")) {
                SettingLine(.stopStories,hint:tr("Открывайте следующую историю вручную.",
                                                  "Advance to the next story manually."))
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.22),value:c[.progress])
    }
}

private struct TimelinePreview: View {
    let width: CGFloat
    let tint: Color
    @State private var position: CGFloat = 0.37
    var body: some View {
        ZStack(alignment:.bottom) {
            TwilightPreview()
            LinearGradient(colors:[.clear,.black.opacity(0.57)],startPoint:.center,endPoint:.bottom)
            VStack(spacing:7) {
                Text(String(format:"0:%02d / 0:44",Int(position * 44)))
                    .font(.caption.monospacedDigit().weight(.semibold)).foregroundColor(.white)
                    .padding(.horizontal,7).padding(.vertical,4).background(.black.opacity(0.57),in:Capsule())
                GeometryReader { proxy in
                    let length = proxy.size.width * position
                    ZStack(alignment:.leading) {
                        Capsule().fill(.white.opacity(0.38)).frame(height:width)
                        Capsule().fill(tint).frame(width:length,height:width)
                        Circle().fill(.white).frame(width:9,height:9).offset(x:length-4.5)
                    }.frame(height:44).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).onChanged {
                            position = min(1,max(0,$0.location.x / max(1,proxy.size.width)))
                        })
                }.frame(height:44).padding(.vertical,-6)
            }.padding(.horizontal,14).padding(.bottom,4)
        }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(height:105).clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            .accessibilityElement(children:.combine)
            .accessibilityLabel(tr("Предпросмотр шкалы времени","Seek bar preview"))
            .accessibilityValue("\(Int(position*100))%")
            .accessibilityAdjustableAction { change in
                position = max(0,min(1,position + (change == .increment ? 0.1:-0.1)))
            }
    }
}

struct CommentSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.colorScheme) var scheme
    @State private var opacity: Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            Card {
                SettingLine(.searchComments,symbol:"magnifyingglass",hint:tr("Поиск по тексту и автору среди загруженных комментариев.",
                                                                            "Search loaded comments by text or author."))
                Divider().padding(.leading,34)
                SettingLine(.expand,symbol:"arrowshape.turn.up.left",hint:tr("Открывать первую группу ответов в каждой видимой ветке.",
                                                                             "Load the first group of replies in each visible thread."))
                Divider().padding(.leading,34)
                SettingLine(.commentTime,symbol:"clock")
            }
            Card(tr("Меню комментария","Comment menu")) {
                SettingLine(.copyText,symbol:"doc.on.doc")
                Divider().padding(.leading,34)
                SettingLine(.commentAuthors,symbol:"person.crop.circle.badge.minus",
                            hint:tr("Скрывайте все комментарии автора через меню •••.","Mute all comments by an author from the ••• menu."))
                Divider().padding(.leading,34)
                SettingLine(.blockMedia,symbol:"photo",hint:tr("Скрывайте отдельные изображения, даже в подборках.",
                                                               "Hide an individual image, including one in a set."))
            }
            Note(tr("Откройте меню ••• рядом со временем. Удержание комментария по-прежнему открывает меню TikTok.",
                    "Tap ••• by the time. Touch and hold a comment to open TikTok’s own menu."))
            Card(tr("Фильтры комментариев","Comment filters")) {
                ListLink(.commentWords)
                Divider()
                ListLink(.mutedCommenters)
                if c[.blockMedia] || !c[.blockedImages].isEmpty {
                    Divider()
                    ListLink(.blockedImages)
                }
            }
            Card(tr("Окно комментариев","Comments panel")) {
                VStack(spacing:0) {
                    ZStack(alignment:.bottom) {
                        TwilightPreview()
                        VStack(alignment:.leading,spacing:9) {
                            Capsule().fill(Color.primary.opacity(0.28)).frame(width:29,height:4).frame(maxWidth:.infinity)
                            HStack(spacing:10) {
                                Image(systemName:"person.crop.circle.fill").font(.title2).foregroundColor(.secondary)
                                VStack(alignment:.leading,spacing:4) {
                                    Text("@sunrise").font(.caption2.weight(.medium)).foregroundColor(.secondary)
                                    Text(tr("Где это снято?","Where was this filmed?")).font(.footnote.weight(.medium))
                                }
                                Spacer(minLength:0)
                                Image(systemName:"heart").font(.body)
                            }
                        }.padding(.horizontal,15).padding(.top,8).padding(.bottom,14)
                            .background(TokPalette.surface(scheme).opacity(opacity ?? c.opacity),
                                        in:RoundedRectangle(cornerRadius:13,style:.continuous))
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(height:121).clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                    .accessibilityHidden(true).padding(.top,12)
                    ValueSlider(title:tr("Непрозрачность фона","Background opacity"),value:$model.config.opacity,
                                range:0.15...1,step:0.05,label:{ "\(Int(($0*100).rounded()))%" },preview:{ opacity = $0 })
                }.indexed("opacity")
                Divider()
                SettingLine(.noShift)
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.22),value:c[.blockMedia])
    }
}

struct PostSettings: View {
    @ObservedObject var model = Model.shared
    var body: some View {
        let c = model.config
        SettingsPage {
            Card(tr("На видео","On videos")) {
                if c[.date] || c[.region] {
                    let parts = [c[.date] ? PostDate.format(Date().timeIntervalSince1970):nil,
                                 c[.region] ? tr("Италия","Italy"):nil].compactMap { $0 }
                    ZStack(alignment:.topLeading) {
                        TwilightPreview()
                        Text(parts.joined(separator:" · ")).font(.system(size:11,weight:.semibold).monospacedDigit())
                            .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.75)
                            .padding(.horizontal,7).frame(height:21)
                            .background(.black.opacity(0.6),in:RoundedRectangle(cornerRadius:6,style:.continuous))
                            .padding(13)
                    }.accessibilityLabel(tr("Пример метки публикации","Sample post label"))
                        .frame(height:106).clipShape(RoundedRectangle(cornerRadius:12,style:.continuous)).padding(.top,13)
                }
                SettingLine(.date,symbol:"calendar",hint:tr("Местное время с точностью до секунды.","Local time, down to the second."))
                Divider().padding(.leading,34)
                SettingLine(.region,symbol:"globe",hint:tr("Страна из данных публикации, когда TikTok её указывает.",
                                                           "Show the post’s region when TikTok provides one."))
            }
            Card(tr("В меню ролика","In the post menu")) {
                SettingLine(.copyCaption,symbol:"doc.on.doc")
                Divider().padding(.leading,34)
                SettingLine(.links,symbol:"safari",hint:tr("Скопируйте ссылку без меток отслеживания, поделитесь ею или откройте в Safari.",
                                                           "Copy, share or open a link in Safari without tracking tags."))
            }
            if c.hasPostMenu {
                NavigationLink(destination:PanelScreen(panel:.media,target:"videoButton")) {
                    Label(tr("Настроить кнопку на видео","Customize the post button"),systemImage:"slider.horizontal.3")
                        .font(.subheadline.weight(.medium)).frame(minHeight:44)
                }
            }
        }
    }
}
