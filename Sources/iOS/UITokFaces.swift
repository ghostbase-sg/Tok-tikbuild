import SwiftUI

struct AvatarControls: View {
    @ObservedObject var model = Model.shared
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.dynamicTypeSize) var size
    @State private var own = true
    @State private var draft: Double?
    private var mode:AvatarStyle { own ? model.config.mine:model.config.others }
    var body: some View {
        let c = model.config
        Card(tr("Форма аватаров","Avatar shapes")) {
            VStack(spacing:16) {
                SettingChoices(spacing:8) {
                    face(true,mode:c.mine,radius:own ? draft ?? c.myRadius:c.myRadius)
                    face(false,mode:c.others,radius:!own ? draft ?? c.otherRadius:c.otherRadius)
                }
                let columns = Array(repeating:GridItem(.flexible(),spacing:6),count:size >= .accessibility3 ? 1:(size.isAccessibilitySize ? 2:3))
                LazyVGrid(columns:columns,spacing:7) {
                    ForEach(AvatarStyle.allCases,id:\.self) { style in
                        shapeButton(style)
                    }
                }
            }.padding(.top,18).padding(.bottom,13).indexed("shape")
            if mode == .custom {
                ValueSlider(title:tr("Радиус углов","Corner radius"),value:own ? $model.config.myRadius:$model.config.otherRadius,
                            range:0...0.5,step:0.01,label:{ "\(Int(($0*100).rounded()))%" },preview:{ draft = $0 })
            }
            Divider()
            NavigationLink { AvatarHandle() } label: {
                SettingValue {
                    HStack(spacing:10) {
                        Image(systemName:"at").font(.system(size:17,weight:.medium)).frame(width:22)
                        Text(tr("Мой аккаунт","My account")).fixedSize(horizontal:false,vertical:true)
                    }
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
        .animation(reduced ? nil:.easeInOut(duration:0.22),value:own)
        .animation(reduced ? nil:.easeInOut(duration:0.22),value:c.mine)
        .animation(reduced ? nil:.easeInOut(duration:0.22),value:c.others)
    }
    private func face(_ mine:Bool,mode:AvatarStyle,radius:Double) -> some View {
        let selected = own == mine
        let config = model.config
        let shape = AvatarShape(kind:mode,radius:radius)
        let colors: [Color] = mine ? [TokPalette.ice,Color.blue,TokPalette.ice]:[.orange,TokPalette.coral,.pink,.orange]
        let label = mine ? tr("Мой аватар","Mine"):tr("Другие","Others")
        return Button {
            draft = nil
            own = mine
        } label: {
            VStack(spacing:12) {
                ZStack {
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
                }
                Text(label).font(.footnote.weight(.semibold))
                    .foregroundColor(selected ? config.contrastOnTint:.secondary)
                    .padding(.horizontal,12).padding(.vertical,6)
                    .background(selected ? config.tint:Color.secondary.opacity(0.07),in:Capsule())
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(RowPress()).accessibilityLabel(label)
            .accessibilityValue(mode.title).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func shapeButton(_ style:AvatarStyle) -> some View {
        let selected = style == mode
        let config = model.config
        let radius = draft ?? (own ? config.myRadius:config.otherRadius)
        return Button {
            if own { model.config.mine = style } else { model.config.others = style }
        } label: {
            VStack(spacing:7) {
                let shape = AvatarShape(kind:style,radius:radius)
                ZStack {
                    if style == .system {
                        Circle().stroke(style:StrokeStyle(lineWidth:1.75,dash:[4,2]))
                    } else {
                        shape.stroke(lineWidth:1.75)
                        if style == .custom {
                            Image(systemName:"slider.horizontal.3").font(.system(size:10,weight:.semibold))
                        }
                    }
                }.frame(width:23,height:23)
                Text(style.title).font(.caption.weight(selected ? .semibold:.medium))
                    .multilineTextAlignment(.center).lineLimit(size.isAccessibilitySize ? nil:2).minimumScaleFactor(0.76)
            }.padding(.vertical,7).padding(.horizontal,2).frame(maxWidth:.infinity,minHeight:72)
                .foregroundColor(.primary)
                .background(selected ? config.readableTint.opacity(0.11):Color.secondary.opacity(0.06),
                            in:RoundedRectangle(cornerRadius:12,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:12,style:.continuous)
                    .strokeBorder(selected ? config.readableTint:.clear,lineWidth:1.6))
        }.buttonStyle(RowPress()).accessibilityAddTraits(selected ? .isSelected:[])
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
        model.config[.myHandle] = Group.myHandle.entry(handle).map { [$0] } ?? []
        dismiss()
    }
}
