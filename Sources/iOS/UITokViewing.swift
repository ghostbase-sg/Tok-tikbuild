import SwiftUI

struct PlayerSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var thickness: Double?
    @State private var rate: Double?
    var body: some View {
        let c = model.config
        SettingsPage {
            Card {
                VStack(spacing:4) {
                    ValueSlider(title:tr("Скорость","Speed"),value:$model.config.speed,range:0.25...3,step:0.25,
                                label:{ PostTools.speedTitle($0) },preview:{ rate = $0 })
                    SettingChoices(columns:3,spacing:5) {
                        ForEach([0.5,1.0,1.5,2.0,3.0],id:\.self) { value in
                            let on = abs((rate ?? c.speed)-value) < 0.001
                            Button { if !on { model.config.speed = value } } label: {
                                Text(PostTools.speedTitle(value))
                                    .font(.subheadline.monospacedDigit().weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                                    .padding(.vertical,4).frame(maxWidth:.infinity,minHeight:32)
                                    .foregroundColor(on ? c.contrastOnTint:.primary)
                                    .background(on ? c.tint:Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:7,style:.continuous))
                                    .frame(minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(RowPress()).accessibilityAddTraits(on ? .isSelected:[])
                        }
                    }.padding(.bottom,10)
                }.indexed("speed")
                Divider()
                SettingLine(.remember,hint:tr("Сохранять при перезапуске TikTok.","Keep this speed when you reopen TikTok."))
                Divider()
                SettingLine(.speedMenu,hint:c[.speedMenu] ? postMenuHint:nil)
            }
            Card(tr("Перемотка","Seeking")) {
                SettingLine(.progress,hint:c[.progress] ? tr("Для видео с перемоткой.","On videos that allow seeking."):
                    tr("Толщину можно выбрать заранее. Шкала появится после включения на видео с перемоткой.",
                       "Choose the thickness now. Turn this on to show the bar on videos that allow seeking."))
                VStack(spacing:0) {
                    TimelinePreview(width:CGFloat(thickness ?? c.progressWidth ?? 2),tint:c.tint)
                    ValueSlider(title:tr("Толщина шкалы","Bar thickness"),value:model.preference(\.progressWidth,2),
                                range:1...6,step:1,label:{ tr("\(Int($0)) пт","\(Int($0)) pt") },preview:{ thickness = $0 })
                }.indexed("progressWidth")
            }
            Card(tr("Просмотр","Viewing")) {
                SettingLine(.background,hint:tr("Продолжать слушать вне TikTok, если плеер поддерживает фоновый звук.",
                                               "Keep listening outside TikTok when the player supports background audio."))
                Divider()
                SettingLine(.pip,hint:tr("Кнопка на совместимых видео.","Show a button on supported videos."))
                Divider()
                SettingLine(.stopStories)
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.22),value:c[.progress])
            .animation(reduced ? nil:.easeInOut(duration:0.18),value:c[.speedMenu])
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

private struct CommentBackdropPreview: View {
    let transparency:Double
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        ZStack(alignment:.bottom) {
            TwilightPreview().accessibilityHidden(true)
            VStack(spacing:9) {
                Capsule().fill(Color(white:scheme == .dark ? 0.37:0.80)).frame(width:31,height:3)
                caption(tr("12 комментариев","12 comments"),weight:650)
                    .frame(maxWidth:.infinity)
                    .overlay(alignment:.trailing) {
                        Image(systemName:"xmark").font(.system(size:12,weight:.semibold))
                    }
                comment(sticker:false)
                comment(sticker:true)
            }
            .padding(.horizontal,13).padding(.top,7).padding(.bottom,9)
            // The sheet alone changes alpha. Keep the two avatars, text,
            // native actions and the sticker in a separate foreground layer.
            .background {
                RoundedRectangle(cornerRadius:13,style:.continuous)
                    .fill(TokPalette.surface(scheme).opacity(1-transparency/100))
                    .padding(.bottom,-14)
            }
            .padding(.top,29)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(tr("Пример комментариев","Comment preview"))
        .accessibilityValue("\(Int(transparency.rounded()))%")
        .accessibilityIdentifier("JerkTok.comments.preview")
    }

    // At full transparency the same line can cross both sky and mountains.
    // Keep an opaque glyph and a small contrasting edge at every setting.
    private func caption(_ text: String,size: CGFloat = 12,weight: Int = 560) -> some View {
        let edge = scheme == .dark ? Color.black:Color.white
        return Text(text).tokFont(size,weight:weight).foregroundColor(.primary)
            .shadow(color:edge,radius:0.8)
            .shadow(color:edge,radius:1.4)
    }

    private func comment(sticker:Bool) -> some View {
        HStack(alignment:.top,spacing:9) {
            if sticker {
                Text("M").font(.system(size:14,weight:.bold)).foregroundColor(.white)
                    .frame(width:29,height:29)
                    .background(Color(red:0.28,green:0.43,blue:0.68),in:Circle())
            } else {
                TwilightPreview().frame(width:29,height:29).clipShape(Circle())
            }
            VStack(alignment:.leading,spacing:3) {
                caption(sticker ? tr("Мира","Mira"):tr("Лев","Leo"),weight:650)
                if sticker {
                    ZStack {
                        Image(systemName:"star.fill").font(.system(size:33,weight:.bold)).foregroundColor(.white)
                        Image(systemName:"star.fill").font(.system(size:30,weight:.heavy)).foregroundColor(.yellow)
                        Image(systemName:"face.smiling").font(.system(size:14,weight:.bold)).foregroundColor(.black)
                    }.rotationEffect(.degrees(-11)).frame(width:43,height:38)
                } else {
                    caption(tr("Какой закат!","What a sunset!"),size:13,weight:470)
                    caption(tr("2 ч.   Ответить","2h   Reply"),size:11)
                }
            }.fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            VStack(spacing:3) {
                Image(systemName:sticker ? "heart":"heart.fill").font(.system(size:15))
                    .foregroundColor(sticker ? Color.primary:TokPalette.coral)
                caption(sticker ? "8":"24",size:11)
                    .foregroundColor(TokPalette.detail)
            }.padding(.top,11)
        }
    }
}

struct CommentSettings: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var draft:Double?
    private var transparency:Binding<Double> {
        Binding(get:{ ((1-model.config.opacity)*100).rounded() },
                set:{ model.config.opacity = (100-min(100,max(0,$0)))/100 })
    }
    var body: some View {
        let c = model.config
        SettingsPage {
            Card {
                VStack(alignment:.leading,spacing:0) {
                    CommentBackdropPreview(transparency:draft ?? transparency.wrappedValue).padding(.top,12)
                    ValueSlider(title:tr("Прозрачность фона","Background transparency"),value:transparency,
                                range:0...100,step:1,label:{ "\(Int($0.rounded()))%" },preview:{ draft = $0 })
                        .accessibilityIdentifier("JerkTok.comments.transparency")
                    Note(tr("При 0% фон как в TikTok. Текст, аватары и стикеры не меняются.",
                            "At 0%, TikTok uses its usual background. Text, avatars and stickers stay unchanged."))
                        .padding(.vertical,8)
                }.indexed("opacity")
                Divider()
                SettingLine(.noShift)
            }
            Card(tr("Комментарии и ответы","Comments and replies")) {
                SettingLine(.searchComments,hint:tr("По тексту и автору в загруженных комментариях.",
                                                    "Search loaded comments by text or author."))
                Divider()
                SettingLine(.expand,hint:tr("Открывать первую группу ответов в каждой ветке.",
                                            "Show the first group of replies in each thread."))
                Divider()
                SettingLine(.commentTime)
            }
            Card(tr("Меню комментария","Comment menu")) {
                Switches([.copyText,.commentAuthors,.blockMedia])
                if c[.copyText] || c[.commentAuthors] || c[.blockMedia] || c[.saveImages] {
                    Note(tr("Нажмите ••• у комментария. Если места мало, попробуйте нажать на время. Удержание открывает меню TikTok.",
                            "Tap ••• on a comment. If space is tight, try tapping the timestamp. Hold the comment for TikTok’s own menu."))
                        .padding(.bottom,12)
                }
                Divider()
                RelatedSetting(.saveImages,title:tr("Фото и стикеры из комментариев","Comment photos and stickers"),
                               hint:tr("Сохранение включается в «Загрузках» вместе с обложками и аватарами.",
                                       "Turn on saving in Downloads. The same switch covers photos, stickers and avatars."))
            }
            Card(tr("Фильтры","Filters")) {
                ListLink(.commentWords)
                Divider()
                SettingLine(.exactWords,hint:tr("«Чай» скроет «чай», но оставит «чайник». Правило действует и в ленте.",
                                               "“Tea” won’t match “teacher”. Applies to feed filters too."))
                Divider()
                ListLink(.mutedCommenters)
                Divider()
                ListLink(.blockedImages)
            }
        }.animation(reduced ? nil:.easeInOut(duration:0.2),value:c[.blockMedia])
    }
}

struct PostSettings: View {
    @ObservedObject var model = Model.shared
    var body: some View {
        let c = model.config
        SettingsPage {
            Card(tr("На видео","On videos")) {
                SettingLine(.date,hint:c[.date] ? PostDate.format(Date().timeIntervalSince1970):
                            tr("Местное время с точностью до секунды.","Local time, down to the second."))
                Divider()
                SettingLine(.region,hint:tr("Страна публикации, если TikTok её указывает.",
                                           "Show the country when TikTok provides it."))
            }
            Card(tr("Меню видео","Video menu")) {
                SettingLine(.copyCaption)
                Divider()
                SettingLine(.links,hint:tr("Копируйте, отправляйте и открывайте в Safari ссылки без меток отслеживания.",
                                           "Copy, share or open links in Safari without tracking tags."))
                if c[.links] || c[.copyCaption] { Note(postMenuHint).padding(.bottom,12) }
                Divider()
                NavigationLink(destination:PanelScreen(panel:.media,target:"videoButton")) {
                    HStack {
                        Text(tr("Стрелка загрузки","Download arrow"))
                            .foregroundColor(.primary).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        NextArrow()
                    }.padding(.vertical,8).frame(minHeight:49).contentShape(Rectangle())
                }.buttonStyle(RowPress())
            }
        }
    }
}
