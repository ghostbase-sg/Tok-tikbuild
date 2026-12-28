import SwiftUI

extension Flag {
    var title: String {
        switch self {
        case .ghost: return tr("Режим невидимки","Ghost Mode")
        case .markRead: return tr("Кнопка «Прочитать все»","Mark all as read button")
        case .keepText: return tr("Антиудаление","Anti-Delete")
        case .lockChats: return tr("Блокировка чатов с Face ID","Chat lock with Face ID")
        case .exactTime: return tr("Время с секундами","Show seconds")
        case .saveMedia: return tr("Загрузка видео","Video downloads")
        case .quickSave: return tr("Сохранять одним нажатием","One-tap save")
        case .toolsOnLeft: return tr("Кнопка слева","Button on the left")
        case .copyCaption: return tr("Копировать описание","Copy caption")
        case .filterShortcuts: return tr("Фильтры прямо в ленте","Filter from a post")
        case .focusMode: return tr("Чистый экран","Clear display")
        case .speedMenu: return tr("Скорость в меню ролика","Speed in video menu")
        case .holdFiltered: return tr("Прикрывать вместо пропуска","Cover instead of skipping")
        case .exactWords: return tr("Только целые слова","Match whole words")
        case .voiceNotes: return tr("Сохранять голосовые","Save voice messages")
        case .commentAuthors: return tr("Скрывать автора из комментария","Mute from a comment")
        case .commentTime: return tr("Точное время комментария","Exact comment time")
        case .tabIndicator: return tr("Индикатор вкладки","Active tab indicator")
        case .tabHaptics: return tr("Тактильный отклик","Haptic feedback")
        case .hideDisc: return tr("Вращающаяся пластинка","Spinning record")
        case .hideFollow: return tr("Кнопка подписки","Follow button")
        case .hideAvatar: return tr("Аватар автора","Creator avatar")
        case .hideRepost: return tr("Кнопка репоста","Repost button")
        case .hideLocation: return tr("Плашка места","Location banner")
        case .saveAudio: return tr("Аудиодорожки","Audio tracks")
        case .saveImages: return tr("Фото, обложки и аватары","Photos, covers and avatars")
        case .date: return tr("Дата и время публикации","Publication date and time")
        case .region: return tr("Регион публикации","Post region")
        case .links: return tr("Чистые ссылки и Safari","Clean links and Safari")
        case .pip: return tr("Картинка в картинке","Picture in Picture")
        case .copyText: return tr("Копировать без имени","Copy without username")
        case .searchComments: return tr("Поиск по комментариям","Search comments")
        case .blockMedia: return tr("Блокировка стикеров и фото","Block stickers and photos")
        case .noShift: return tr("Оставлять видео на месте","Keep video in place")
        case .profiles: return tr("История просмотров профиля","Profile view history")
        case .posts: return tr("История просмотров публикаций","Post view history")
        case .active: return tr("Статус активности","Activity status")
        case .read: return tr("Статус прочтения","Read status")
        case .ads: return tr("Реклама","Ads")
        case .live: return tr("Прямые эфиры","LIVE videos")
        case .shop: return tr("TikTok Shop","TikTok Shop")
        case .ai: return tr("Контент, созданный ИИ","AI-generated content")
        case .accounts: return tr("Рекомендации аккаунтов","Suggested accounts")
        case .reposts: return tr("Репосты","Reposts")
        case .noRefresh: return tr("Отключить обновление свайпом","Disable pull to refresh")
        case .noDouble: return tr("Без лайка двойным тапом","Disable double-tap likes")
        case .likeVideo: return tr("Лайк видео","Like a video")
        case .likeComment: return tr("Лайк комментария","Like a comment")
        case .follow: return tr("Подписка","Follow")
        case .unfollow: return tr("Отписка","Unfollow")
        case .repost: return tr("Репост","Repost")
        case .comment: return tr("Отправка комментария","Post a comment")
        case .send: return tr("Отправка видео","Send a video")
        case .favorite: return tr("Добавление в избранное","Add to Favorites")
        case .background: return tr("Фоновое воспроизведение","Background audio")
        case .progress: return tr("Постоянная шкала времени","Always show seek bar")
        case .stopStories: return tr("Пауза между историями","Pause between stories")
        case .profileStats: return tr("Статистика на обложках","Profile cover stats")
        case .remember: return tr("Запоминать скорость","Remember speed")
        case .expand: return tr("Раскрывать ответы","Expand replies")
        case .dock: return tr("Настроить нижнюю панель","Customize tab bar")
        case .glass: return tr("Liquid Glass","Liquid Glass")
        case .centered: return tr("Центрировать вкладки","Center tabs")
        case .noTitles: return tr("Скрыть подписи","Hide labels")
        case .oled: return tr("Чёрный фон OLED","OLED black")
        case .hideTako: return tr("Скрыть Tako","Hide Tako")
        case .hideSearch: return tr("Скрыть поиск","Hide search")
        case .hideLive: return tr("Скрыть LIVE","Hide LIVE")
        case .likes: return tr("Кнопка лайка","Like button")
        case .comments: return tr("Кнопка комментариев","Comment button")
        case .saves: return tr("Кнопка избранного","Favorites button")
        case .shares: return tr("Кнопка отправки","Share button")
        case .author: return tr("Имя автора","Creator name")
        case .description: return tr("Описание публикации","Caption")
        case .music: return tr("Звук","Sound")
        case .likeCount: return tr("Количество лайков","Like count")
        case .commentCount: return tr("Количество комментариев","Comment count")
        case .saveCount: return tr("Количество сохранений","Save count")
        case .shareCount: return tr("Количество отправок","Share count")
        }
    }
}

extension Group {
    var title: String {
        switch self {
        case .myHandle: return tr("Мой @ник","My @username")
        case .words: return tr("Слова и фразы","Words and phrases")
        case .tags: return tr("Хештеги","Hashtags")
        case .authors: return tr("Авторы","Creators")
        case .exceptions: return tr("Показывать репосты от","Allow reposts by")
        case .alwaysShow: return tr("Всегда показывать авторов","Always show these creators")
        case .mutedCommenters: return tr("Скрытые комментаторы","Muted commenters")
        case .commentWords: return tr("Слова в комментариях","Comment keywords")
        case .blockedImages: return tr("Заблокированные изображения","Blocked images")
        case .topTabs: return tr("Скрытые верхние вкладки","Hidden top tabs")
        case .hiddenTabs: return tr("Скрытые нижние вкладки","Hidden bottom tabs")
        case .tabOrder: return tr("Порядок вкладок","Tab order")
        }
    }
}

extension AvatarStyle {
    var title: String {
        switch self {
        case .system: return tr("Оригинал","Original")
        case .circle: return tr("Круг","Circle")
        case .square: return tr("Квадрат","Square")
        case .soft: return tr("Скруглённый квадрат","Rounded square")
        case .cookie: return tr("Печенье","Cookie")
        case .custom: return tr("Своё скругление","Custom radius")
        }
    }
}

extension Tint {
    var title: String {
        switch self {
        case .rose: return tr("Розовый","Rose")
        case .blue: return tr("Синий","Blue")
        case .mint: return tr("Мята","Mint")
        case .violet: return tr("Фиолетовый","Violet")
        case .amber: return tr("Янтарный","Amber")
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
    var title: String {
        switch self {
        case .privacy: return "Ghost Mode"
        case .inbox: return tr("Сообщения","Direct messages")
        case .feed: return tr("Фильтры ленты","Feed filters")
        case .confirm: return tr("Подтверждения","Confirmations")
        case .media: return tr("Загрузки","Downloads")
        case .player: return tr("Воспроизведение","Playback")
        case .discussion: return tr("Комментарии","Comments")
        case .look: return tr("Оформление","Appearance")
        case .overlays: return tr("Элементы на видео","Video overlays")
        case .links: return tr("Публикации и ссылки","Posts and links")
        case .prefs: return tr("Язык и данные","Language and data")
        }
    }
}
