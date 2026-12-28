import SwiftUI

struct BilingualLabel {
    let ru: String
    let en: String
    init(_ ru:String,_ en:String) { self.ru = ru; self.en = en }
    var text: String { tr(ru,en) }
    var both: String { ru + " " + en }
}

extension Flag {
    var title: String { label.text }
    var label: BilingualLabel {
        switch self {
        case .ghost: return BilingualLabel("Режим невидимки","Ghost Mode")
        case .markRead: return BilingualLabel("Прочитать все","Mark all as read button")
        case .keepText: return BilingualLabel("Антиудаление","Anti-Delete")
        case .lockChats: return BilingualLabel("Face ID для отдельных чатов","Chat lock with Face ID")
        case .exactTime: return BilingualLabel("Время с секундами","Show seconds")
        case .saveMedia: return BilingualLabel("Загрузка видео","Video downloads")
        case .quickSave: return BilingualLabel("Сохранять одним нажатием","One-tap save")
        case .toolsOnLeft: return BilingualLabel("Кнопка слева","Button on the left")
        case .copyCaption: return BilingualLabel("Копировать описание","Copy caption")
        case .filterShortcuts: return BilingualLabel("Фильтры прямо в ленте","Filter from a post")
        case .focusMode: return BilingualLabel("Чистый экран","Clear display")
        case .speedMenu: return BilingualLabel("Скорость в меню ролика","Speed in video menu")
        case .holdFiltered: return BilingualLabel("Шторка вместо пропуска","Cover instead of skipping")
        case .exactWords: return BilingualLabel("Только целые слова","Match whole words")
        case .voiceNotes: return BilingualLabel("Сохранять голосовые","Save voice messages")
        case .commentAuthors: return BilingualLabel("Скрывать комментаторов","Mute from a comment")
        case .commentTime: return BilingualLabel("Точное время комментария","Exact comment time")
        case .tabIndicator: return BilingualLabel("Индикатор вкладки","Active tab indicator")
        case .tabHaptics: return BilingualLabel("Тактильный отклик","Haptic feedback")
        case .hideDisc: return BilingualLabel("Вращающаяся пластинка","Spinning record")
        case .hideFollow: return BilingualLabel("Кнопка подписки","Follow button")
        case .hideAvatar: return BilingualLabel("Аватар автора","Creator avatar")
        case .hideRepost: return BilingualLabel("Кнопка репоста","Repost button")
        case .hideLocation: return BilingualLabel("Плашка места","Location banner")
        case .saveAudio: return BilingualLabel("Аудиодорожки","Audio tracks")
        case .saveImages: return BilingualLabel("Фото, обложки и аватары","Photos, covers and avatars")
        case .date: return BilingualLabel("Дата и время публикации","Publication date and time")
        case .region: return BilingualLabel("Регион публикации","Post region")
        case .links: return BilingualLabel("Чистые ссылки и Safari","Clean links and Safari")
        case .pip: return BilingualLabel("Картинка в картинке","Picture in Picture")
        case .copyText: return BilingualLabel("Копировать без имени","Copy without username")
        case .searchComments: return BilingualLabel("Поиск по комментариям","Search comments")
        case .blockMedia: return BilingualLabel("Блокировка стикеров и фото","Block stickers and photos")
        case .noShift: return BilingualLabel("Оставлять видео на месте","Keep video in place")
        case .profiles: return BilingualLabel("История просмотров профиля","Profile view history")
        case .posts: return BilingualLabel("История просмотров публикаций","Post view history")
        case .active: return BilingualLabel("Статус активности","Activity status")
        case .read: return BilingualLabel("Статус «Прочитано»","Read status")
        case .ads: return BilingualLabel("Реклама","Ads")
        case .live: return BilingualLabel("Прямые эфиры","LIVE videos")
        case .shop: return BilingualLabel("TikTok Shop","TikTok Shop")
        case .ai: return BilingualLabel("Контент, созданный ИИ","AI-generated content")
        case .accounts: return BilingualLabel("Рекомендации аккаунтов","Suggested accounts")
        case .reposts: return BilingualLabel("Репосты","Reposts")
        case .noRefresh: return BilingualLabel("Отключить обновление свайпом","Disable pull to refresh")
        case .noDouble: return BilingualLabel("Отключить лайк двойным нажатием","Disable double-tap likes")
        case .likeVideo: return BilingualLabel("Лайк видео","Like a video")
        case .likeComment: return BilingualLabel("Лайк комментария","Like a comment")
        case .follow: return BilingualLabel("Подписка","Follow")
        case .unfollow: return BilingualLabel("Отписка","Unfollow")
        case .repost: return BilingualLabel("Репост","Repost")
        case .comment: return BilingualLabel("Отправка комментария","Post a comment")
        case .send: return BilingualLabel("Отправка видео","Send a video")
        case .favorite: return BilingualLabel("Добавление в избранное","Add to Favorites")
        case .background: return BilingualLabel("Фоновое воспроизведение","Background audio")
        case .progress: return BilingualLabel("Всегда показывать шкалу времени","Always show seek bar")
        case .stopStories: return BilingualLabel("Останавливать истории","Pause between stories")
        case .profileStats: return BilingualLabel("Статистика на обложках","Profile cover stats")
        case .remember: return BilingualLabel("Запоминать скорость","Remember speed")
        case .expand: return BilingualLabel("Раскрывать ответы","Expand replies")
        case .dock: return BilingualLabel("Настроить нижнюю панель","Customize tab bar")
        case .glass: return BilingualLabel("Liquid Glass","Liquid Glass")
        case .centered: return BilingualLabel("Центрировать вкладки","Center tabs")
        case .noTitles: return BilingualLabel("Скрыть подписи","Hide labels")
        case .oled: return BilingualLabel("Чёрный фон OLED","OLED black")
        case .hideTako: return BilingualLabel("Скрыть Tako","Hide Tako")
        case .hideSearch: return BilingualLabel("Скрыть поиск","Hide search")
        case .hideLive: return BilingualLabel("Скрыть LIVE","Hide LIVE")
        case .likes: return BilingualLabel("Кнопка лайка","Like button")
        case .comments: return BilingualLabel("Кнопка комментариев","Comment button")
        case .saves: return BilingualLabel("Кнопка избранного","Favorites button")
        case .shares: return BilingualLabel("Кнопка отправки","Share button")
        case .author: return BilingualLabel("Имя автора","Creator name")
        case .description: return BilingualLabel("Описание публикации","Caption")
        case .music: return BilingualLabel("Звук","Sound")
        case .likeCount: return BilingualLabel("Количество лайков","Like count")
        case .commentCount: return BilingualLabel("Количество комментариев","Comment count")
        case .saveCount: return BilingualLabel("Количество сохранений","Save count")
        case .shareCount: return BilingualLabel("Количество отправок","Share count")
        }
    }
}

extension Group {
    var title: String { label.text }
    var label: BilingualLabel {
        switch self {
        case .myHandle: return BilingualLabel("Мой @ник","My @username")
        case .words: return BilingualLabel("Слова и фразы","Words and phrases")
        case .tags: return BilingualLabel("Хештеги","Hashtags")
        case .authors: return BilingualLabel("Скрытые авторы","Hidden creators")
        case .exceptions: return BilingualLabel("Исключения для репостов","Allow reposts by")
        case .alwaysShow: return BilingualLabel("Всегда показывать","Always show these creators")
        case .mutedCommenters: return BilingualLabel("Скрытые комментаторы","Muted commenters")
        case .commentWords: return BilingualLabel("Слова в комментариях","Comment keywords")
        case .blockedImages: return BilingualLabel("Заблокированные изображения","Blocked images")
        case .topTabs: return BilingualLabel("Верхние вкладки","Hidden top tabs")
        case .hiddenTabs: return BilingualLabel("Скрытые нижние вкладки","Hidden bottom tabs")
        case .tabOrder: return BilingualLabel("Порядок вкладок","Tab order")
        }
    }
}

extension AvatarStyle {
    var title: String { label.text }
    var label: BilingualLabel {
        switch self {
        case .system: return BilingualLabel("Оригинал","Original")
        case .circle: return BilingualLabel("Круг","Circle")
        case .square: return BilingualLabel("Квадрат","Square")
        case .soft: return BilingualLabel("Скругление","Rounded square")
        case .cookie: return BilingualLabel("Печенье","Cookie")
        case .custom: return BilingualLabel("Своё скругление","Custom radius")
        }
    }
}

extension Tint {
    var title: String { label.text }
    var label: BilingualLabel {
        switch self {
        case .rose: return BilingualLabel("Розовый","Rose")
        case .blue: return BilingualLabel("Синий","Blue")
        case .mint: return BilingualLabel("Мята","Mint")
        case .violet: return BilingualLabel("Фиолетовый","Violet")
        case .amber: return BilingualLabel("Янтарный","Amber")
        }
    }
}

enum Panel: String, CaseIterable {
    case privacy, inbox, feed, confirm, media, player, discussion, look, overlays, links, prefs
    var icon: String {
        switch self {
        case .privacy: return "eye.slash"
        case .inbox: return "paperplane"
        case .feed: return "rectangle.stack"
        case .confirm: return "checkmark.shield"
        case .media: return "arrow.down.circle"
        case .player: return "play.rectangle"
        case .discussion: return "text.bubble"
        case .look: return "paintbrush"
        case .overlays: return "square.on.square"
        case .links: return "link"
        case .prefs: return "gearshape"
        }
    }
}

extension Panel {
    var title: String { label.text }
    var label: BilingualLabel {
        switch self {
        case .privacy: return BilingualLabel("Ghost Mode","Ghost Mode")
        case .inbox: return BilingualLabel("Сообщения","Direct messages")
        case .feed: return BilingualLabel("Фильтры ленты","Feed filters")
        case .confirm: return BilingualLabel("Подтверждения","Confirmations")
        case .media: return BilingualLabel("Загрузки","Downloads")
        case .player: return BilingualLabel("Воспроизведение","Playback")
        case .discussion: return BilingualLabel("Комментарии","Comments")
        case .look: return BilingualLabel("Оформление","Appearance")
        case .overlays: return BilingualLabel("Элементы на видео","Video overlays")
        case .links: return BilingualLabel("Публикации и ссылки","Posts and links")
        case .prefs: return BilingualLabel("Язык и данные","Language and data")
        }
    }
}

extension Panel {
    var flags: [Flag] {
        switch self {
        case .privacy: return [.ghost,.profiles,.posts,.active,.read]
        case .inbox: return [.keepText,.exactTime,.voiceNotes,.lockChats,.markRead]
        case .feed: return [.ads,.live,.shop,.ai,.accounts,.reposts,.noRefresh,.noDouble,.holdFiltered,.filterShortcuts,.exactWords]
        case .confirm: return [.likeVideo,.likeComment,.follow,.unfollow,.repost,.comment,.send,.favorite]
        case .player: return [.progress,.remember,.background,.pip,.stopStories,.speedMenu]
        case .media: return [.saveMedia,.saveAudio,.saveImages,.quickSave,.toolsOnLeft]
        case .discussion: return [.copyText,.searchComments,.blockMedia,.expand,.noShift,.commentAuthors,.commentTime]
        case .look: return [.dock,.glass,.centered,.noTitles,.tabIndicator,.tabHaptics,.oled,.hideTako,.hideSearch,.hideLive,.profileStats]
        case .overlays: return [.focusMode,.likes,.comments,.saves,.shares,.author,.description,.music,.likeCount,.commentCount,.saveCount,.shareCount,.hideDisc,.hideFollow,.hideAvatar,.hideRepost,.hideLocation]
        case .links: return [.links,.date,.region,.copyCaption]
        case .prefs: return []
        }
    }
    var groups: [Group] {
        switch self {
        case .feed: return [.words,.tags,.authors,.alwaysShow,.exceptions]
        case .discussion: return [.commentWords,.blockedImages,.mutedCommenters]
        case .look: return [.topTabs,.hiddenTabs,.tabOrder,.myHandle]
        default: return []
        }
    }
    @ViewBuilder func page() -> some View {
        switch self {
        case .look: AppearanceView()
        case .prefs: DataSettings()
        case .privacy: PrivacyView()
        case .media: DownloadSettings()
        case .inbox: InboxSettings()
        case .feed: FeedSettings()
        case .confirm: ConfirmSettings()
        case .player: PlayerSettings()
        case .discussion: CommentSettings()
        case .overlays: OverlaySettings()
        case .links: PostSettings()
        }
    }
}

extension Flag {
    var section: Panel {
        Panel.allCases.first(where:{ $0.flags.contains(self) }) ?? .prefs
    }
    var canPin: Bool {
        ![Flag.profiles,.posts,.read,.active,.glass,.centered,.noTitles,.tabIndicator,.tabHaptics,.quickSave,.toolsOnLeft].contains(self)
    }
    var quickLabel: String {
        if section == .confirm { return tr("Подтверждать","Confirm") + " · " + title }
        if section == .overlays, self != .focusMode { return tr("Скрыть","Hide") + " · " + title }
        if [.ads,.ai,.shop,.live,.accounts,.reposts].contains(self) { return tr("Пропускать","Skip") + " · " + title }
        return title
    }
    var terms: String {
        switch self {
        case .ghost: return "ghost invisible mode призрак невидимка приватность приватный режим"
        case .read: return "чтение прочтение галочки read status receipts"
        case .active: return "онлайн в сети online activity presence"
        case .posts,.profiles: return "история зрители гости посещения viewer history"
        case .saveMedia: return "скачать видео сохранить без водяного знака без вотермарки загрузки качество исходник no watermark watermark-free mp4 download video"
        case .saveImages: return "карусель стикеры фотография сохранить скачать аватарки изображения carousel photos sticker profile picture"
        case .saveAudio: return "извлечь звук m4a аудио музыка audio track sound"
        case .keepText: return "anti-delete antidelete удалённые сообщения история история чата отозванные recalled unsend message history"
        case .lockChats: return "пароль заблокировать диалог faceid lock"
        case .markRead: return "прочитать всё непрочитанные mark all as read unread"
        case .voiceNotes: return "аудиосообщение voice notes"
        case .reposts: return "репосты друзей reposts friends"
        case .links: return "поделиться ссылка браузер трекинг параметры tracking copy safari browser clean url"
        case .date: return "точное время публикации дата видео seconds upload timestamp"
        case .region: return "страна публикации страна видео откуда country origin"
        case .pip: return "pip плавающее окно поверх приложений picture in picture background"
        case .holdFiltered: return "заслонка закрывать показывать скрытые skip cover filtered"
        case .ai: return "ai искусственный интеллект сгенерировано нейросеть"
        case .noDouble: return "двойной тап отключить two taps like"
        case .noRefresh: return "свайп обновление ленты pull down refresh"
        case .ads: return "блокировка рекламы скрыть рекламу в ленте adblock no ads sponsored"
        case .noShift: return "сдвиг видео вверх resize video shift"
        case .expand: return "показывать все ответы автоматически replies auto expand"
        case .copyText: return "копирование без упоминания автора plain text"
        case .focusMode: return "режим погружения чистый просмотр чистая лента clear screen focus mode"
        case .oled: return "amoled черная тёмная тема dark black"
        case .glass: return "стекло прозрачная панель liquid glass"
        case .dock: return "панель табы иконки вкладки bottom navigation tabs"
        case .hideTako: return "ассистент бот помощник ai assistant"
        default: return rawValue
        }
    }
}
