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
        case .markRead: return BilingualLabel("Кнопка «Прочитать все»","Mark all as read button")
        case .keepText: return BilingualLabel("Антиудаление","Anti-Delete")
        case .lockChats: return BilingualLabel("Face ID для чатов","Lock chats with Face ID")
        case .exactTime: return BilingualLabel("Время сообщений с секундами","Show seconds in chats")
        case .toolsOnLeft: return BilingualLabel("Стрелка слева","Arrow on the left")
        case .copyCaption: return BilingualLabel("Копировать описание","Copy caption")
        case .filterShortcuts: return BilingualLabel("Фильтры в меню видео","Filters in the video menu")
        case .focusMode: return BilingualLabel("Чистый экран","Clear display")
        case .speedMenu: return BilingualLabel("Скорость в меню видео","Speed in the video menu")
        case .holdFiltered: return BilingualLabel("Пауза на скрытых публикациях","Pause on filtered posts")
        case .exactWords: return BilingualLabel("Только целые слова","Match whole words")
        case .voiceNotes: return BilingualLabel("Сохранять голосовые","Save voice messages")
        case .commentAuthors: return BilingualLabel("Скрыть комментатора","Mute commenter")
        case .commentTime: return BilingualLabel("Точное время комментария","Exact comment time")
        case .tabIndicator: return BilingualLabel("Индикатор вкладки","Active tab indicator")
        case .tabHaptics: return BilingualLabel("Тактильный отклик","Haptic feedback")
        case .hideDisc: return BilingualLabel("Вращающаяся пластинка","Spinning record")
        case .hideFollow: return BilingualLabel("Кнопка подписки","Follow button")
        case .hideAvatar: return BilingualLabel("Аватар автора","Creator avatar")
        case .hideRepost: return BilingualLabel("Кнопка репоста","Repost button")
        case .hideLocation: return BilingualLabel("Место","Location")
        case .saveAudio: return BilingualLabel("Сохранять звук","Save audio")
        case .saveImages: return BilingualLabel("Фото, обложки и аватары","Photos, covers and avatars")
        case .date: return BilingualLabel("Дата и время публикации","Publication date and time")
        case .region: return BilingualLabel("Страна публикации","Post country")
        case .links: return BilingualLabel("Чистые ссылки и Safari","Clean links and Safari")
        case .pip: return BilingualLabel("Картинка в картинке","Picture in Picture")
        case .copyText: return BilingualLabel("Копировать без имени","Copy without username")
        case .searchComments: return BilingualLabel("Поиск по комментариям","Search comments")
        case .blockMedia: return BilingualLabel("Блокировать стикеры и фото","Block stickers and photos")
        case .noShift: return BilingualLabel("Оставлять видео на месте","Keep video in place")
        case .profiles: return BilingualLabel("Просмотры профиля","Profile view history")
        case .posts: return BilingualLabel("Просмотры публикаций","Post view history")
        case .active: return BilingualLabel("Статус активности","Activity status")
        case .read: return BilingualLabel("Статус «Прочитано»","Read status")
        case .ads: return BilingualLabel("Реклама","Ads")
        case .live: return BilingualLabel("Прямые эфиры","LIVE videos")
        case .shop: return BilingualLabel("TikTok Shop","TikTok Shop")
        case .ai: return BilingualLabel("Контент, созданный ИИ","AI-generated content")
        case .accounts: return BilingualLabel("Рекомендации аккаунтов","Suggested accounts")
        case .reposts: return BilingualLabel("Репосты","Reposts")
        case .noRefresh: return BilingualLabel("Отключить обновление свайпом","Disable pull to refresh")
        case .noDouble: return BilingualLabel("Без лайка двойным нажатием","Disable double-tap likes")
        case .likeVideo: return BilingualLabel("Лайк видео","Like a video")
        case .likeComment: return BilingualLabel("Лайк комментария","Like a comment")
        case .follow: return BilingualLabel("Подписка","Follow")
        case .unfollow: return BilingualLabel("Отписка","Unfollow")
        case .repost: return BilingualLabel("Репост","Repost")
        case .comment: return BilingualLabel("Отправка комментария","Post a comment")
        case .send: return BilingualLabel("Отправка видео","Send a video")
        case .favorite: return BilingualLabel("Добавление в избранное","Add to Favorites")
        case .background: return BilingualLabel("Фоновое воспроизведение","Background audio")
        case .progress: return BilingualLabel("Постоянная шкала времени","Always show seek bar")
        case .stopStories: return BilingualLabel("Листать истории вручную","Advance stories manually")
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
        case .music: return BilingualLabel("Название звука","Sound title")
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
        case .exceptions: return BilingualLabel("Исключения для репостов","Repost exceptions")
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
    case media, player, discussion, feed, links, overlays, header, dock, avatars, look, privacy, inbox, confirm, prefs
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
        case .header: return "rectangle.topthird.inset.filled"
        case .dock: return "rectangle.bottomthird.inset.filled"
        case .avatars: return "person.crop.circle"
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
        case .look: return BilingualLabel("Темы и цвет","Themes and colors")
        case .header: return BilingualLabel("Верхняя панель","Feed header")
        case .dock: return BilingualLabel("Нижняя панель","Tab bar")
        case .avatars: return BilingualLabel("Аватары и профиль","Avatars and profile")
        case .overlays: return BilingualLabel("Кнопки и счётчики","Buttons and counts")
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
        case .media: return [.toolsOnLeft,.saveImages,.saveAudio]
        case .discussion: return [.copyText,.searchComments,.blockMedia,.expand,.noShift,.commentAuthors,.commentTime]
        case .header: return [.hideTako,.hideSearch,.hideLive]
        case .dock: return [.dock,.glass,.centered,.noTitles,.tabIndicator,.tabHaptics]
        case .avatars: return [.profileStats]
        case .look: return [.oled]
        case .overlays: return [.focusMode,.likes,.comments,.saves,.shares,.author,.description,.music,.likeCount,.commentCount,.saveCount,.shareCount,.hideDisc,.hideFollow,.hideAvatar,.hideRepost,.hideLocation]
        case .links: return [.links,.date,.region,.copyCaption]
        case .prefs: return []
        }
    }
    var groups: [Group] {
        switch self {
        case .feed: return [.words,.tags,.authors,.alwaysShow,.exceptions]
        case .discussion: return [.commentWords,.blockedImages,.mutedCommenters]
        case .header: return [.topTabs]
        case .dock: return [.hiddenTabs,.tabOrder]
        case .avatars: return [.myHandle]
        default: return []
        }
    }
    @MainActor @ViewBuilder func page() -> some View {
        switch self {
        case .look: SettingsPage { ThemeControls() }
        case .avatars: AvatarSettings()
        case .header: SettingsPage { HeaderControls() }
        case .dock: SettingsPage { DockControls() }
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
    var quickLabel:String { quickName.text }
    var quickName:BilingualLabel {
        switch self {
        case .markRead: return BilingualLabel("Кнопка «Прочитать все» в чатах","Mark all chats as read button")
        case .keepText: return BilingualLabel("Антиудаление сообщений","Message Anti-Delete")
        case .saveImages: return BilingualLabel("Загрузка фото и аватаров","Photo and avatar downloads")
        case .saveAudio: return BilingualLabel("Загрузка аудиодорожек","Audio downloads")
        case .toolsOnLeft: return BilingualLabel("Стрелка загрузки слева","Download arrow on the left")
        case .copyText: return BilingualLabel("Копирование комментариев без имени","Copy comments without usernames")
        case .blockMedia: return BilingualLabel("Блокировка фото и стикеров в комментариях","Block comment photos and stickers")
        case .noShift: return BilingualLabel("Не сдвигать видео при открытии комментариев","Keep video in place in comments")
        case .noRefresh: return BilingualLabel("Отключить обновление ленты свайпом","Disable pull to refresh in feed")
        case .expand: return BilingualLabel("Раскрывать ответы на комментарии","Expand comment replies")
        case .profileStats: return BilingualLabel("Статистика на обложках в профиле","Stats on profile covers")
        case .hideSearch: return BilingualLabel("Скрыть поиск в шапке ленты","Hide feed search button")
        case .hideLive: return BilingualLabel("Скрыть кнопку LIVE","Hide LIVE button")
        case .focusMode: return BilingualLabel("«Чистый экран» в меню видео","Clear display in the video menu")
        case .holdFiltered: return BilingualLabel("Затемнять публикации вместо пропуска","Cover filtered posts instead of skipping")
        case .exactWords: return BilingualLabel("Фильтровать только целые слова","Match whole words in filters")
        case .commentAuthors: return BilingualLabel("Скрывать автора через меню комментария","Mute authors from comments")
        case .likeVideo: return BilingualLabel("Подтверждать лайк видео","Confirm video likes")
        case .likeComment: return BilingualLabel("Подтверждать лайк комментария","Confirm comment likes")
        case .follow: return BilingualLabel("Подтверждать подписку","Confirm follows")
        case .unfollow: return BilingualLabel("Подтверждать отписку","Confirm unfollows")
        case .repost: return BilingualLabel("Подтверждать репост","Confirm reposts")
        case .comment: return BilingualLabel("Подтверждать отправку комментария","Confirm posting comments")
        case .send: return BilingualLabel("Подтверждать отправку видео","Confirm sending videos")
        case .favorite: return BilingualLabel("Подтверждать добавление в избранное","Confirm adding to Favorites")
        case .likes: return BilingualLabel("Скрыть кнопку лайка","Hide Like button")
        case .comments: return BilingualLabel("Скрыть кнопку комментариев","Hide Comment button")
        case .saves: return BilingualLabel("Скрыть кнопку избранного","Hide Favorites button")
        case .shares: return BilingualLabel("Скрыть кнопку отправки","Hide Share button")
        case .likeCount: return BilingualLabel("Скрыть количество лайков","Hide like count")
        case .commentCount: return BilingualLabel("Скрыть количество комментариев","Hide comment count")
        case .saveCount: return BilingualLabel("Скрыть количество сохранений","Hide save count")
        case .shareCount: return BilingualLabel("Скрыть количество отправок","Hide share count")
        case .author: return BilingualLabel("Скрыть имя автора","Hide creator name")
        case .description: return BilingualLabel("Скрыть описание","Hide caption")
        case .music: return BilingualLabel("Скрыть название звука","Hide sound title")
        case .hideDisc: return BilingualLabel("Скрыть пластинку","Hide spinning record")
        case .hideFollow: return BilingualLabel("Скрыть кнопку подписки","Hide Follow button")
        case .hideAvatar: return BilingualLabel("Скрыть аватар автора","Hide creator avatar")
        case .hideRepost: return BilingualLabel("Скрыть кнопку репоста","Hide repost button")
        case .hideLocation: return BilingualLabel("Скрыть плашку места","Hide location banner")
        case .ads: return BilingualLabel("Пропускать рекламу","Skip ads")
        case .live: return BilingualLabel("Пропускать прямые эфиры","Skip LIVE videos")
        case .ai: return BilingualLabel("Пропускать контент ИИ","Skip AI-generated content")
        case .accounts: return BilingualLabel("Пропускать рекомендации аккаунтов","Skip suggested accounts")
        case .reposts: return BilingualLabel("Пропускать репосты","Skip reposts")
        case .shop: return BilingualLabel("Пропускать TikTok Shop","Skip TikTok Shop")
        default: return label
        }
    }
    var terms: String {
        switch self {
        case .ghost: return "конфиденциальность приватность призрак невидимка приватный режим privacy ghost invisible mode"
        case .read: return "скрыть чтение прочтение личных сообщений чаты галочки отчёты о прочтении hide read receipts direct messages dm"
        case .active: return "скрыть онлайн в сети сетевой статус последнее посещение hide online activity presence last seen"
        case .profiles: return "скрыть история просмотров профиля зрители гости посещения hide profile views visitors viewer history"
        case .posts: return "скрыть история просмотров публикаций видео зрители hide post video views viewers history"
        case .toolsOnLeft: return "стрелка скачать расположение слева справа на видео video download button position left right"
        case .saveImages: return "карусель стикеры фотография сохранить скачать аватарки изображения комментариев carousel photos sticker profile picture comments save download"
        case .saveAudio: return "извлечь звук m4a аудио музыка audio track sound"
        case .keepText: return "анти удаление удалённые сообщения история чата непрочитанные входящие локальные копии переписка отозванные anti-delete antidelete deleted unread inbox recalled unsent unsend message history local copies"
        case .exactTime: return "точное время каждого сообщения часы минуты секунды переписка exact time message timestamps seconds"
        case .lockChats: return "блокировка пароль заблокировать защитить диалог переписка фейс айди faceid lock protect private chat conversation"
        case .markRead: return "прочитать всё непрочитанные отметить все диалоги прочитанными входящие mark all conversations as read unread inbox"
        case .voiceNotes: return "сохранить сохранение скачать загрузка голосовых сообщений аудиосообщение download save voice notes audio messages"
        case .stopStories: return "отключить автоперелистывание листание историй пауза automatic autoplay story stories"
        case .background: return "фоновый звук в фоне при блокировке слушать background music audio"
        case .speedMenu,.remember: return "скорость видео проигрывания playback speed rate ускорение замедление"
        case .progress: return "прогресс бар таймлайн полоса перемотка всегда timeline progress bar seek"
        case .likeCount,.commentCount,.saveCount,.shareCount: return "скрыть счётчик счётчики вернуть убрать включить цифры показать число скрытие hide numbers counts counter show restore"
        case .likes,.comments,.saves,.shares: return "скрыть боковые кнопки значок с видео hide icon button"
        case .author,.description,.music,.hideDisc,.hideFollow,.hideAvatar,.hideRepost,.hideLocation: return "скрыть с видео оверлей убрать выключить показ hide video overlay"
        case .profileStats: return "профиль статистика просмотры лайки сохранения обложки публикаций stats profile covers"
        case .tabIndicator: return "полоска маркер активная вкладка selected tab marker"
        case .tabHaptics: return "вибрация отклик вибро нижние вкладки haptic vibration tap"
        case .noTitles: return "подписи нижние вкладки текст названия hide titles tab labels"
        case .commentAuthors: return "скрыть комментатор запретить заблокировать автора mute user username"
        case .commentTime: return "секунды время дата комментария comment timestamp seconds date"
        case .searchComments: return "поиск комментариев автор текст find search text comments"
        case .blockMedia: return "спрятать заблокировать стикер фото изображения blacklist stickers photos"
        case .reposts: return "репосты друзей перепубликации reposts friends"
        case .filterShortcuts: return "скрыть автора хештег из ленты быстрые фильтры hide creator author hashtag shortcuts"
        case .exactWords: return "точное совпадение слова целиком комментарии exact match whole words comments"
        case .links: return "поделиться ссылка браузер трекинг параметры tracking copy safari browser clean url"
        case .date: return "точное время публикации дата видео seconds upload timestamp"
        case .region: return "страна публикации регион страна видео откуда region country origin"
        case .pip: return "pip плавающее окно поверх приложений picture in picture background"
        case .holdFiltered: return "шторка заслонка закрывать показать один раз дальше скрытые skip show once cover filtered"
        case .ai: return "ии видео искусственный интеллект сгенерировано нейросеть ai generated videos artificial intelligence"
        case .live: return "стримы трансляции эфиры лайвы live streams livestreams"
        case .shop: return "магазин товары покупки тикток шоп shopping products store"
        case .accounts: return "рекомендованные пользователи предложения подписки suggested recommended accounts people to follow"
        case .noDouble: return "двойной тап отключить two taps like"
        case .noRefresh: return "свайп обновление ленты pull down refresh"
        case .ads: return "блокировка рекламы скрыть рекламу в ленте adblock no ads sponsored"
        case .likeVideo: return "поставить лайк ролику видео случайные лайки нравится like video posts"
        case .likeComment: return "поставить лайк комментарию нравится like comments"
        case .follow: return "подписаться на автора follow creator"
        case .unfollow: return "отписаться от автора отозвать запрос unfollow creator withdraw request"
        case .repost: return "сделать репост видео поделиться repost video"
        case .comment: return "отправить опубликовать публикация комментария ответы send post publish comment replies"
        case .send: return "отправить переслать пересылка видео друзьям поделиться личные сообщения share send forward video friends direct messages"
        case .favorite: return "добавить в избранное закладки save bookmark favourites favorites"
        case .noShift: return "сдвиг видео вверх resize video shift"
        case .expand: return "показывать все ответы автоматически replies auto expand"
        case .copyText: return "копирование без упоминания автора plain text"
        case .focusMode: return "режим погружения чистый просмотр чистая лента clear screen focus mode"
        case .oled: return "amoled черная тёмная тема dark black"
        case .glass: return "стекло прозрачная панель liquid glass"
        case .dock: return "панель табы иконки вкладки настройка видимость снизу bottom navigation tabs bar dock"
        case .hideTako: return "ассистент бот помощник ai assistant"
        default: return rawValue
        }
    }
}
