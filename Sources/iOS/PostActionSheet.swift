import UIKit
import SwiftUI

/// The shortcut and sheet share the host-bound UIActions. A sheet never
/// resolves files, repeats a permission check on its own, or stores a post.
@MainActor
enum PostActionSheet {
    private static weak var active: UIViewController?
    private static var preparing = false

    static func present(_ items: [UIMenuElement],from view: UIView,stillCurrent: @escaping Media.Validity) {
        guard !preparing, active?.presentingViewController == nil, view.displayed,
              let window = view.window, stillCurrent() else { return }
        preparing = true
        Task { @MainActor [weak view,weak window] in
            defer { preparing = false }
            guard let window else { return }
            let parent = await Transfer.presenter(in:window)
            guard let view, view.window === window, view.displayed, stillCurrent(),
                  UIApplication.shared.applicationState == .active else { return }
            guard let parent else {
                Notice.show(tr("Не удалось открыть меню","Couldn’t open actions"),in:view)
                return
            }
            guard let sheet = controller(items,stillCurrent:stillCurrent) else { return }
            active = sheet
            parent.present(sheet,animated:!UIAccessibility.isReduceMotionEnabled)
            if sheet.presentingViewController == nil {
                Notice.show(tr("Не удалось открыть меню","Couldn’t open actions"),in:view)
            }
        }
    }

    static func controller(_ items: [UIMenuElement],stillCurrent: @escaping Media.Validity) -> UIViewController? {
        guard let root = PostActionList(tr("Действия","Actions"),items:items) else { return nil }
        return PostActionPanel(root:root,stillCurrent:stillCurrent)
    }

    fileprivate static var surface: UIColor {
        let oled = Model.shared.config[.oled]
        return UIColor { traits in
            if traits.userInterfaceStyle != .dark { return .white }
            return UIColor(white:oled ? 0:0.118,alpha:1)
        }
    }
}

@MainActor
private final class PostActionPanel: UINavigationController {
    private let stillCurrent: Media.Validity
    private var closing = false
    private var fittedHeight: CGFloat = 0

    init(root: PostActionList,stillCurrent: @escaping Media.Validity) {
        self.stillCurrent = stillCurrent
        super.init(rootViewController:root)
        modalPresentationStyle = .pageSheet
        navigationBar.tintColor = .label
        styleBar()
        guard let sheet = sheetPresentationController else { return }
        sheet.prefersGrabberVisible = true
        sheet.preferredCornerRadius = 21
        sheet.prefersEdgeAttachedInCompactHeight = true
        sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        if #available(iOS 16.0,*) {
            fit(root.estimatedHeight,animated:false)
        } else {
            sheet.detents = [.medium(),.large()]
            if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                sheet.selectedDetentIdentifier = .large
            }
        }
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityViewIsModal = true
        NotificationCenter.default.addObserver(self,selector:#selector(sizeChanged),
                                               name:UIContentSizeCategory.didChangeNotification,object:nil)
    }
    private func styleBar() {
        let style = UINavigationBarAppearance()
        style.configureWithOpaqueBackground()
        style.backgroundColor = PostActionSheet.surface
        style.shadowColor = UIColor.separator.withAlphaComponent(0.18)
        let titleFont = TypeScale.text(16,weight:650)
        style.titleTextAttributes = [.font:titleFont.withSize(min(titleFont.pointSize,24)),.foregroundColor:UIColor.label]
        navigationBar.standardAppearance = style
        navigationBar.scrollEdgeAppearance = style
        navigationBar.compactAppearance = style
        navigationBar.compactScrollEdgeAppearance = style
    }
    @objc private func sizeChanged() {
        styleBar()
        for case let page as PostActionList in viewControllers where page.isViewLoaded {
            page.tableView.reloadData()
        }
        if let page = topViewController as? PostActionList { page.fitToContent() }
    }

    func fit(_ content: CGFloat,animated: Bool) {
        guard #available(iOS 16.0,*), let sheet = sheetPresentationController, !closing else { return }
        let height = max(164,ceil(content)+max(navigationBar.bounds.height,44)+14)
        guard abs(height-fittedHeight) > 5 else { return }
        fittedHeight = height
        let id = UISheetPresentationController.Detent.Identifier("sg.ghostbase.jerktok.actions")
        let small = UISheetPresentationController.Detent.custom(identifier:id) { context in
            min(height,context.maximumDetentValue*0.79)
        }
        let update = {
            let expanded = sheet.selectedDetentIdentifier == .large
            sheet.detents = [small,.large()]
            sheet.selectedDetentIdentifier = expanded ? .large:id
        }
        if animated && !UIAccessibility.isReduceMotionEnabled { sheet.animateChanges(update) }
        else { update() }
    }

    func finish(_ action: UIAction? = nil) {
        guard !closing, presentingViewController != nil, !isBeingDismissed, transitionCoordinator == nil else { return }
        if let action, !action.attributes.isDisjoint(with:[.disabled,.hidden]) { return }
        closing = true
        let validate = stillCurrent
        // UIKit must finish removing the sheet before the action can present
        // its picker, permission dialog, Safari page or settings controller.
        dismiss(animated:!UIAccessibility.isReduceMotionEnabled) {
            guard let action, action.attributes.isDisjoint(with:[.disabled,.hidden]) else { return }
            guard UIApplication.shared.applicationState == .active, validate() else {
                Transfer.report(tr("Публикация изменилась. Откройте меню заново.","Post changed. Reopen actions."),in:nil)
                return
            }
            UIControl().sendAction(action)
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        guard !closing, transitionCoordinator == nil else { return false }
        if viewControllers.count > 1 { popViewController(animated:!UIAccessibility.isReduceMotionEnabled) }
        else { finish() }
        return true
    }

    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + [UIKeyCommand(input:UIKeyCommand.inputEscape,modifierFlags:[],action:#selector(escape))]
    }
    @objc private func escape() { _ = accessibilityPerformEscape() }
}

@MainActor
private final class PostActionList: UITableViewController {
    private struct Section {
        let title: String
        let rows: [UIMenuElement]
    }

    private let groups: [Section]
    private var initialPosition = true
    private let accent = UIColor(Model.shared.config.readableTint)
    private let surface = PostActionSheet.surface
    private static let cellID = "sg.ghostbase.jerktok.postAction"
    private var panel: PostActionPanel? { navigationController as? PostActionPanel }

    // Preserve the supplied order. Inline menus become sections and ordinary
    // menus retain their hierarchy, including their original selected actions.
    private static func sections(_ items: [UIMenuElement],title: String = "") -> [Section] {
        var result: [Section] = []
        var rows: [UIMenuElement] = []
        var heading = title
        func flush() {
            guard !rows.isEmpty else { return }
            result.append(Section(title:heading,rows:rows))
            rows = []
            heading = ""
        }
        for element in items {
            if let action = element as? UIAction {
                if !action.attributes.contains(.hidden) { rows.append(action) }
            } else if let menu = element as? UIMenu {
                let children = sections(menu.children,title:menu.title)
                guard !children.isEmpty else { continue }
                if menu.options.contains(.displayInline) {
                    flush()
                    result += children
                } else { rows.append(menu) }
            }
        }
        flush()
        return result
    }

    init?(_ title: String,items: [UIMenuElement]) {
        groups = Self.sections(items)
        guard !groups.isEmpty else { return nil }
        super.init(style:.grouped)
        self.title = title
        navigationItem.backButtonDisplayMode = .minimal
        let close = UIBarButtonItem(image:UIImage(systemName:"xmark",withConfiguration:
            UIImage.SymbolConfiguration(pointSize:16,weight:.semibold)),primaryAction:UIAction { [weak self] _ in
                self?.panel?.finish()
            })
        close.accessibilityLabel = tr("Закрыть","Close")
        close.accessibilityIdentifier = "sg.ghostbase.jerktok.postActions.close"
        navigationItem.rightBarButtonItem = close
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.accessibilityIdentifier = "sg.ghostbase.jerktok.postActions"
        tableView.backgroundColor = surface
        tableView.separatorColor = UIColor.separator.withAlphaComponent(0.17)
        tableView.separatorInset = UIEdgeInsets(top:0,left:56,bottom:0,right:16)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        tableView.sectionHeaderTopPadding = 0
        tableView.sectionFooterHeight = .leastNormalMagnitude
        tableView.estimatedSectionFooterHeight = 0
        tableView.register(UITableViewCell.self,forCellReuseIdentifier:Self.cellID)
    }

    var estimatedHeight: CGFloat {
        groups.enumerated().reduce(CGFloat(0)) { sum,group in
            sum + headerHeight(group.offset) + CGFloat(group.element.rows.count)*52
        }
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        fitToContent()
        guard initialPosition else { return }
        initialPosition = false
        // A saved playback speed at the end of a long list should be
        // immediately visible. Preserve the user's offset when going back.
        if groups.count == 1, let selected = groups[0].rows.firstIndex(where:{ ($0 as? UIAction)?.state == .on }) {
            let path = IndexPath(row:selected,section:0)
            if tableView.indexPathsForVisibleRows?.contains(path) != true {
                tableView.scrollToRow(at:path,at:.middle,animated:false)
            }
        }
    }
    func fitToContent() {
        guard isViewLoaded else { return }
        tableView.layoutIfNeeded()
        panel?.fit(tableView.contentSize.height,animated:true)
    }

    private func headerHeight(_ section: Int,width: CGFloat? = nil) -> CGFloat {
        let gap: CGFloat = section > 0 ? 8:0
        let name = groups[section].title
        guard !name.isEmpty else { return section == 0 ? 4:gap }
        let font = TypeScale.text(13,weight:550)
        guard let width, width > 36 else { return gap+ceil(font.lineHeight)+16 }
        let text = (name as NSString).boundingRect(with:CGSize(width:width-36,height:CGFloat.greatestFiniteMagnitude),
                                                    options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font],context:nil)
        return gap+ceil(text.height)+16
    }
    override func numberOfSections(in tableView: UITableView) -> Int { groups.count }
    override func tableView(_ tableView: UITableView,numberOfRowsInSection section: Int) -> Int {
        groups[section].rows.count
    }
    override func tableView(_ tableView: UITableView,heightForHeaderInSection section: Int) -> CGFloat {
        headerHeight(section,width:tableView.bounds.width)
    }
    override func tableView(_ tableView: UITableView,viewForHeaderInSection section: Int) -> UIView? {
        let heading = UIView()
        heading.backgroundColor = surface
        if section > 0 {
            let line = UIView()
            line.backgroundColor = UIColor.label.withAlphaComponent(0.045)
            line.translatesAutoresizingMaskIntoConstraints = false
            heading.addSubview(line)
            NSLayoutConstraint.activate([
                line.leadingAnchor.constraint(equalTo:heading.leadingAnchor),
                line.trailingAnchor.constraint(equalTo:heading.trailingAnchor),
                line.topAnchor.constraint(equalTo:heading.topAnchor),
                line.heightAnchor.constraint(equalToConstant:8)
            ])
        }
        let name = groups[section].title
        if !name.isEmpty {
            let label = UILabel()
            label.font = TypeScale.text(13,weight:550)
            label.numberOfLines = 0
            label.text = name
            label.textColor = .secondaryLabel
            label.accessibilityTraits.insert(.header)
            label.translatesAutoresizingMaskIntoConstraints = false
            heading.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo:heading.leadingAnchor,constant:18),
                label.trailingAnchor.constraint(equalTo:heading.trailingAnchor,constant:-18),
                label.bottomAnchor.constraint(equalTo:heading.bottomAnchor,constant:-5)
            ])
        }
        return heading
    }

    override func tableView(_ tableView: UITableView,cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier:Self.cellID,for:path)
        let item = groups[path.section].rows[path.row]
        let action = item as? UIAction
        let menu = item as? UIMenu
        let disabled = action?.attributes.contains(.disabled) == true
        let destructive = action?.attributes.contains(.destructive) == true || menu?.options.contains(.destructive) == true
        let state = action?.state ?? .off
        let main = path.row == 0 && !groups[path.section].title.isEmpty && action != nil
        let ink: UIColor = disabled ? .secondaryLabel:(destructive ? .systemRed:.label)
        let selected = state != .off
        let tinted = !disabled && !destructive && (selected || main)
        var subtitle = item.subtitle
        if subtitle == nil, let menu,
           let choice = menu.children.compactMap({ $0 as? UIAction }).first(where:{ $0.state == .on && !$0.attributes.contains(.hidden) }),
           !menu.title.contains(choice.title) { subtitle = choice.title }
        var config = UIListContentConfiguration.subtitleCell()
        config.image = item.image
        config.imageProperties.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize:main ? 22:19,weight:.regular)
        config.imageProperties.reservedLayoutSize = CGSize(width:24,height:24)
        config.imageProperties.tintColor = tinted ? accent:ink
        config.imageToTextPadding = 14
        config.text = item.title
        config.textProperties.font = TypeScale.text(16,weight:main || selected ? 600:450)
        config.textProperties.color = selected && !disabled ? accent:ink
        config.textProperties.numberOfLines = 0
        config.secondaryText = subtitle
        config.secondaryTextProperties.font = TypeScale.text(13)
        config.secondaryTextProperties.color = .secondaryLabel
        config.secondaryTextProperties.numberOfLines = 0
        config.textToSecondaryTextVerticalPadding = 2
        let margin: CGFloat = subtitle == nil ? 14:10
        config.directionalLayoutMargins = NSDirectionalEdgeInsets(top:margin,leading:18,bottom:margin,trailing:18)
        cell.contentConfiguration = config
        cell.backgroundColor = surface
        cell.selectionStyle = disabled ? .none:.default
        cell.accessoryView = nil
        cell.accessoryType = menu == nil ? .none:.disclosureIndicator
        if selected {
            let icon = UIImageView(image:UIImage(systemName:state == .on ? "checkmark":"minus",
                                                 withConfiguration:UIImage.SymbolConfiguration(pointSize:16,weight:.semibold)))
            icon.tintColor = disabled ? .secondaryLabel:accent
            cell.accessoryView = icon
        }
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = item.title
        cell.accessibilityValue = subtitle
        cell.accessibilityHint = menu == nil ? nil:tr("Открывает вложенное меню","Opens a submenu")
        cell.accessibilityTraits = .button
        if disabled { cell.accessibilityTraits.insert(.notEnabled) }
        if state == .on { cell.accessibilityTraits.insert(.selected) }
        if state == .mixed {
            cell.accessibilityValue = [subtitle,tr("Частично выбрано","Partially selected")].compactMap { $0 }.joined(separator:", ")
        }
        return cell
    }
    override func tableView(_ tableView: UITableView,willSelectRowAt path: IndexPath) -> IndexPath? {
        let action = groups[path.section].rows[path.row] as? UIAction
        return action?.attributes.contains(.disabled) == true ? nil:path
    }
    override func tableView(_ tableView: UITableView,didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at:path,animated:!UIAccessibility.isReduceMotionEnabled)
        guard let panel, panel.transitionCoordinator == nil, !panel.isBeingDismissed else { return }
        let item = groups[path.section].rows[path.row]
        if let menu = item as? UIMenu, let page = PostActionList(menu.title,items:menu.children) {
            panel.pushViewController(page,animated:!UIAccessibility.isReduceMotionEnabled)
        } else if let action = item as? UIAction {
            panel.finish(action)
        }
    }
}
