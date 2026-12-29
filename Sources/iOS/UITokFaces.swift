import SwiftUI

struct AvatarControls: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.dynamicTypeSize) var size
    @State private var mineDraft:Double?
    @State private var othersDraft:Double?
    var body: some View {
        let c = model.config
        Card(tr("Форма аватаров","Avatar shapes")) {
            VStack(alignment:.leading,spacing:10) {
                SettingChoices(spacing:8) {
                    face(true,mode:c.mine,radius:mineDraft ?? c.myRadius)
                    face(false,mode:c.others,radius:othersDraft ?? c.otherRadius)
                }
                Note(tr("Нажмите на аватар, чтобы выбрать его форму. Вариант «\(AvatarStyle.custom.title)» откроет ползунок радиуса.",
                        "Tap either avatar to choose its shape. Select “\(AvatarStyle.custom.title)” to show the radius slider."))
            }.padding(.top,18).padding(.bottom,12).indexed("shape")
            if c.mine == .custom {
                Divider()
                ValueSlider(title:tr("Радиус моего аватара","My corner radius"),value:$model.config.myRadius,
                            range:0...0.5,step:0.01,label:percent,preview:{ mineDraft = $0 })
                    .accessibilityIdentifier("JerkTok.avatar.mine.radius")
            }
            if c.others == .custom {
                Divider()
                ValueSlider(title:tr("Радиус других аватаров","Others’ corner radius"),value:$model.config.otherRadius,
                            range:0...0.5,step:0.01,label:percent,preview:{ othersDraft = $0 })
                    .accessibilityIdentifier("JerkTok.avatar.others.radius")
            }
            Divider()
            NavigationLink { AvatarHandle() } label: {
                SettingValue {
                    Text(tr("Мой аккаунт","My account")).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                } value: {
                    HStack(spacing:10) {
                        let handle = c[.myHandle].first
                        Text(handle.map { "@"+account($0) } ?? tr("Авто","Auto"))
                            .font(.subheadline).foregroundColor(TokPalette.detail).lineLimit(size.isAccessibilitySize ? nil:1)
                            .truncationMode(.middle)
                        NextArrow()
                    }
                }.padding(.vertical,7).frame(minHeight:53).foregroundColor(.primary).contentShape(Rectangle())
            }.buttonStyle(RowPress()).indexed(Group.myHandle.rawValue)
        }
        .animation(reduced ? nil:.easeInOut(duration:0.2),value:c.mine)
        .animation(reduced ? nil:.easeInOut(duration:0.2),value:c.others)
    }
    private func percent(_ value:Double) -> String { "\(Int((value*100).rounded()))%" }

    // Each sample opens its own menu. Changing one can never redirect a
    // pending slider edit to the other set of avatars.
    private func face(_ mine:Bool,mode:AvatarStyle,radius:Double) -> some View {
        let label = mine ? tr("Мой аватар","My avatar"):tr("Другие","Others")
        let current = mode == .custom ? mode.title + ", " + percent(radius):mode.title
        return Menu {
            ForEach(AvatarStyle.allCases,id:\.self) { style in
                Button {
                    if mine {
                        if style != model.config.mine { model.config.mine = style }
                    } else if style != model.config.others { model.config.others = style }
                } label: {
                    if style == mode { Label(style.title,systemImage:"checkmark") }
                    else { Text(style.title) }
                }
            }
        } label: {
            VStack(spacing:11) {
                sample(mine,shape:AvatarShape(kind:mode,radius:radius))
                VStack(spacing:3) {
                    Text(label).tokFont(15,weight:570).foregroundColor(.primary)
                    HStack(spacing:4) {
                        Text(mode.title).tokFont(13)
                        Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold))
                    }.foregroundColor(TokPalette.detail)
                }
                .fixedSize(horizontal:false,vertical:true).multilineTextAlignment(.center)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(current)
        .accessibilityHint(tr("Выбрать форму аватара","Choose an avatar shape"))
        .accessibilityIdentifier(mine ? "JerkTok.avatar.mine":"JerkTok.avatar.others")
    }
    private func sample(_ mine:Bool,shape:AvatarShape) -> some View {
        let colors:[Color] = mine ? [TokPalette.ice,Color.blue,TokPalette.ice]:[.orange,TokPalette.coral,.pink,.orange]
        return ZStack {
            shape.stroke(AngularGradient(colors:colors,center:.center),lineWidth:3)
            TwilightPreview().scaleEffect(x:mine ? 1:-1,y:1).hueRotation(.degrees(mine ? -95:0))
                .clipShape(shape).padding(5)
        }
        .frame(width:73,height:73)
        .overlay(alignment:.bottom) {
            if !mine {
                Text("LIVE").font(.system(size:10,weight:.heavy)).foregroundColor(.white)
                    .padding(.horizontal,4).frame(height:15)
                    .background(TokPalette.coral,in:RoundedRectangle(cornerRadius:4)).offset(y:5)
            }
        }.accessibilityHidden(true)
    }
}

private struct AvatarHandle: View {
    @ObservedObject var model = Model.shared
    @Environment(\.dismiss) private var dismiss
    @State private var handle = Model.shared.config[.myHandle].first.map(account) ?? ""
    @FocusState private var focused: Bool
    var body: some View {
        let valid = normal(handle).isEmpty || Group.myHandle.entry(handle) != nil
        SettingsPage {
            Card {
                HStack(spacing:12) {
                    Image(systemName:"person.crop.circle").font(.title2).foregroundColor(.secondary)
                    VStack(alignment:.leading,spacing:4) {
                        Text(tr("Распознавание профиля","Profile matching")).font(.body.weight(.medium))
                        Text(TabLayout.me != nil ? tr("Ваш профиль распознан","Your profile is recognized"):
                                tr("Откройте свой профиль в TikTok","Open your own profile in TikTok"))
                            .foregroundColor(.secondary).font(.footnote)
                    }
                }.padding(.vertical,14)
            }
            Card(tr("Мой ник вручную","Manual username")) {
                HStack(spacing:7) {
                    Text("@").foregroundColor(.secondary)
                    TextField(tr("ник","username"),text:$handle)
                        .focused($focused).textInputAutocapitalization(.never).disableAutocorrection(true)
                        .submitLabel(.done).onSubmit { if valid { save() } }
                    if !handle.isEmpty {
                        Button { handle = ""; focused = true } label: {
                            Image(systemName:"xmark.circle.fill").font(.system(size:18)).frame(width:44,height:44).foregroundColor(.secondary)
                        }.accessibilityLabel(tr("Очистить","Clear"))
                    }
                }.frame(minHeight:54)
            }
            if !valid { Note(tr("Проверьте ник, пробелы и ссылку на профиль вводить не нужно.",
                                "Check the username and leave out spaces and profile links.")) }
            Note(tr("Ник помогает отличить ваш аватар от чужих, пока приложение не распознало профиль. Оставьте поле пустым для автоматического выбора.",
                    "The username helps identify your avatar until TikTok recognizes your profile. Leave it empty for automatic matching."))
        }
        .navigationTitle(tr("Мой аккаунт","My account")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.confirmationAction) {
                Button(tr("Готово","Done"),action:save).disabled(!valid)
            }
        }
    }
    private func save() {
        let value = Group.myHandle.entry(handle).map { [$0] } ?? []
        model.config[.myHandle] = value
        guard model.config[.myHandle] == value else { return }
        dismiss()
    }
}
