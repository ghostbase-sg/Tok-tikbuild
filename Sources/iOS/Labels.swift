import SwiftUI

extension Flag {
    var title: String {
        switch self {
        case .ghost: return tr("Призрачный режим","Ghost Mode")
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
        case .noDouble: return tr("Отключить двойное нажатие","Disable double tap")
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
        case .words: return tr("Слова и фразы","Words and phrases")
        case .tags: return tr("Хештеги","Hashtags")
        case .authors: return tr("Авторы","Creators")
        case .exceptions: return tr("Показывать репосты от","Allow reposts by")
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
    var icon: (String,Color) {
        switch self {
        case .privacy: return ("hand.raised.fill",.indigo)
        case .inbox: return ("bubble.left.and.bubble.right.fill",.blue)
        case .feed: return ("rectangle.stack.fill",.orange)
        case .confirm: return ("checkmark.shield.fill",.green)
        case .media: return ("arrow.down.circle.fill",.blue)
        case .player: return ("play.circle.fill",.pink)
        case .discussion: return ("text.bubble.fill",.teal)
        case .look: return ("paintpalette.fill",.purple)
        case .overlays: return ("square.on.square",.cyan)
        case .links: return ("safari.fill",.blue)
        case .prefs: return ("gearshape.fill",.gray)
        }
    }
}

extension Panel {
    var title: String {
        switch self {
        case .privacy: return tr("Приватность","Privacy")
        case .inbox: return tr("История сообщений","Message history")
        case .feed: return tr("Лента","Feed")
        case .confirm: return tr("Подтверждения","Confirmations")
        case .media: return tr("Медиатека и сохранение","Media and downloads")
        case .player: return tr("Воспроизведение","Playback")
        case .discussion: return tr("Комментарии","Comments")
        case .look: return tr("Оформление","Appearance")
        case .overlays: return tr("Элементы на видео","Video overlays")
        case .links: return tr("Чистые ссылки и Safari","Clean links and Safari")
        case .prefs: return tr("Язык и данные","Language and data")
        }
    }
}
