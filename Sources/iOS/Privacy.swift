import SwiftUI

struct PrivacyView: View {
    @ObservedObject var model = Model.shared
    @State private var found: [Flag:Bool] = [:]
    @State private var confirm: Flag?
    @State private var submitted: Flag?
    @State private var failed = false
    var body: some View {
        Form {
            Section {
                Toggle(Flag.ghost.title,isOn:model.toggle(.ghost))
                if model.config[.ghost] {
                    Switches([.profiles,.posts,.active,.read])
                }
            } footer: {
                Text(tr("Помощник для штатных переключателей TikTok. Выберите, что хотите отключить. Этот режим сохраняет ваш выбор, сам по себе не скрывает действия и не меняет аккаунт.",
                        "Assistant for TikTok’s native switches. Choose what you want to disable. This saves your choices. It does not conceal activity or update the account on its own."))
            }
            if model.config[.ghost] {
                Section {
                    ForEach(model.config.wantsPrivacy,id:\.self) { f in
                        HStack {
                            Text(f.title)
                            Spacer()
                            if let isOn = found[f] {
                                if isOn {
                                    Button(tr("Отключить","Turn off")) { confirm = f }.buttonStyle(.borderless)
                                } else { Text(tr("Выключено","Off")).foregroundColor(.secondary) }
                            } else { Text(tr("Не найдено","Not found")).foregroundColor(.secondary) }
                        }
                    }
                    Button(tr("Проверить открытый экран","Check current screen")) { scan() }
                    if let submitted {
                        Text(submitted.title + " · " + tr("Запрос передан. Проверьте результат в TikTok.","Action sent. Verify the result in TikTok."))
                            .font(.footnote).foregroundColor(.secondary)
                    }
                } footer: {
                    Text(tr("Откройте нужный раздел приватности в TikTok, затем вызовите JerkTok поверх него. Доступны только однозначно распознанные переключатели. Выключение режима не отменяет сделанные изменения.",
                            "Open the relevant privacy page in TikTok, then open JerkTok over it. Only uniquely identified switches can be used. Turning off this mode does not undo account changes."))
                }
            }
            Section {
                Text(tr("Для историй, репостов, ленты друзей, набора текста и исключений по пользователям подходящих штатных переключателей не подтверждено.",
                        "No verified native controls for stories, reposts, Friends feed, typing or per-user exceptions."))
                    .font(.callout).foregroundColor(.secondary)
            }
        }
        .onAppear(perform:scan)
        .onChange(of:model.config.enabled) { _ in scan() }
        .animation(.easeInOut(duration:0.22),value:model.config[.ghost])
        .confirmationDialog(tr("Изменить настройку аккаунта TikTok?","Change this TikTok account setting?"),
                            isPresented:Binding(get:{confirm != nil},set:{ if !$0 { confirm = nil } }),
                            titleVisibility:.visible,presenting:confirm) { flag in
            Button(tr("Отключить","Turn off") + " · " + flag.title) {
                guard model.config.wantsPrivacy.contains(flag), let control = Visible.privacy(flag), control.isOn else {
                    failed = true; scan(); return
                }
                control.setOn(false,animated:true)
                control.sendActions(for:.valueChanged)
                submitted = flag
                scan()
            }
            Button(tr("Отмена","Cancel"),role:.cancel) {}
        }
        .alert(tr("Экран изменился","Screen changed"),isPresented:$failed) { Button("OK") {} }
    }
    func scan() {
        found = [:]
        for flag in model.config.wantsPrivacy {
            if let control = Visible.privacy(flag) { found[flag] = control.isOn }
        }
    }
}

struct CommentSample: Identifiable {
    let id = UUID()
    let text: String
    let image: UIImage?
    let fingerprint: String?
}

struct DiscussionView: View {
    @ObservedObject var model = Model.shared
    @State private var samples: [CommentSample] = []
    @State private var query = ""
    @State private var copied: UUID?
    var body: some View {
        Form {
            Section {
                ListLink(.commentWords)
                ListLink(.blockedImages)
                Switches([.expand])
                VStack {
                    HStack { Text(tr("Непрозрачность фона","Background opacity")); Spacer()
                        Text(model.config.opacity,format:.percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                    Slider(value:$model.config.opacity,in:0.15...1,step:0.05)
                }
            } footer: {
                Text(tr("Распознаются только видимые строки стандартных списков. Автораспознавание изображений зависит от их размера. Ответы открываются через видимые кнопки.",
                        "Only visible native list rows are recognized. Image detection depends on size. Replies expand through visible buttons."))
            }
            Section {
                Button(tr("Обновить список","Refresh list")) { read() }
                if samples.isEmpty {
                    Text(tr("Откройте JerkTok поверх комментариев к ролику.","Open JerkTok while video comments are visible.")).foregroundColor(.secondary)
                }
                ForEach(samples.filter { query.isEmpty || normal($0.text).contains(normal(query)) }) { sample in
                    VStack(alignment:.leading,spacing:10) {
                        if !sample.text.isEmpty {
                            Text(sample.text).textSelection(.enabled)
                            Button {
                                UIPasteboard.general.string = sample.text
                                copied = sample.id
                            } label: { Label(copied == sample.id ? tr("Скопировано","Copied"):tr("Копировать текст","Copy text"),systemImage:"doc.on.doc") }
                        }
                        if let image = sample.image, let id = sample.fingerprint {
                            HStack {
                                Image(uiImage:image).resizable().scaledToFit().frame(width:62,height:62)
                                Spacer()
                                let blocked = model.config[.blockedImages].contains(id)
                                Button(blocked ? tr("Разблокировать","Unblock"):tr("Заблокировать","Block")) {
                                    if blocked {
                                        model.config[.blockedImages].removeAll { $0 == id }
                                        Visible.blockedPreviews.removeObject(forKey:id as NSString)
                                    } else {
                                        _ = Visible.imageID(image,remember:true)
                                        model.config[.blockedImages].append(id)
                                    }
                                }.disabled(!blocked && model.config[.blockedImages].count >= 500)
                            }
                        }
                    }.buttonStyle(.borderless)
                }
            } header: { Text(tr("На экране","On screen")) }
        }.searchable(text:$query,prompt:tr("Поиск по тексту","Find in comments"))
            .onAppear(perform:read)
    }
    func read() {
        samples = []
        guard Host.supported, let root = Visible.source, let list = Visible.commentsRoot(Visible.nodes(root)) else { return }
        samples = Visible.commentRows(list).compactMap { cell in
            let row = Visible.nodes(cell,budget:90)
            let image = Visible.sticker(row)
            let text = Visible.text(row) ?? ""
            guard !text.isEmpty || image != nil else { return nil }
            return CommentSample(text:text,image:image,fingerprint:image.flatMap { Visible.imageID($0) })
        }
    }
}
