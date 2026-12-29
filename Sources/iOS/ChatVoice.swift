import UIKit

@MainActor
private final class VoiceAccessory: UIView, JTDecoration {
    weak var bubble: UIView?
    weak var stamp: UIView?
    let outgoing: Bool
    let button = Control(type:.custom)

    init(cell: UIView,bubble: UIView,stamp: UIView?,outgoing: Bool) {
        self.bubble = bubble
        self.stamp = stamp
        self.outgoing = outgoing
        super.init(frame:cell.bounds)
        autoresizingMask = [.flexibleWidth,.flexibleHeight]
        isAccessibilityElement = false
        button.tintColor = .label
        button.backgroundColor = .secondarySystemGroupedBackground
        button.setImage(UIImage(systemName:"arrow.down.circle",withConfiguration:
                UIImage.SymbolConfiguration(pointSize:19,weight:.medium)),for:.normal)
        button.accessibilityLabel = tr("Сохранить голосовое сообщение","Save voice message")
        button.accessibilityIdentifier = "JerkTok.voice.save"
        addSubview(button)
    }
    required init?(coder:NSCoder) { nil }

    override func point(inside point: CGPoint,with event: UIEvent?) -> Bool {
        guard !button.isHidden, button.frame.contains(point), let bubble, bubble.displayed else { return false }
        return !bubble.convert(bubble.bounds,to:self).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let cell = superview, let bubble, bubble.isDescendant(of:cell), !bubble.isHidden,
              !bubble.bounds.isEmpty else { button.isHidden = true; return }
        let audio = bubble.convert(bubble.bounds,to:self)
        let area = bounds.insetBy(dx:4,dy:1)
        let left = outgoing ? area.minX:audio.maxX+6
        let right = outgoing ? audio.minX-6:area.maxX
        guard right-left >= 30, area.height >= 30 else { button.isHidden = true; return }
        let strip = CGRect(x:left,y:area.minY,width:right-left,height:area.height)
        // The native transcription, reply and message state controls can
        // occupy the same space. Never move or cover a TikTok control.
        let obstacles = Visible.nodes(cell,budget:72).compactMap { view -> CGRect? in
            guard view !== cell, view !== bubble, !view.isDescendant(of:bubble),
                  view is UIControl || view is UIImageView || view is UILabel ||
                  matches(view,"AWEIMMessageBubbleAccessoryView") || matches(view,"AWEIMMessageStateIconView") else { return nil }
            let frame = view.convert(view.bounds,to:self).insetBy(dx:-2,dy:-2)
            return strip.intersects(frame) ? frame:nil
        }
        let badge = stamp?.superview === cell && stamp?.isHidden == false ? stamp:nil
        func clear(_ frame: CGRect) -> Bool {
            strip.contains(frame) && !obstacles.contains { $0.intersects(frame) }
        }
        let largest = floor(min(44,strip.width,strip.height))
        for size in [largest,36,30] where size <= largest {
            let near = outgoing ? floor(right-size):ceil(left)
            let far = outgoing ? ceil(left):floor(right-size)
            let center = floor(max(area.minY,min(area.maxY-size,audio.midY-size/2)))
            for x in [near,far] {
                for y in [center,ceil(area.minY),floor(area.maxY-size)] {
                    let frame = CGRect(x:x,y:y,width:size,height:size)
                    guard clear(frame) else { continue }
                    if let badge, badge.frame.intersects(frame) {
                        let w = badge.bounds.width, h = badge.bounds.height
                        let side = CGRect(x:outgoing ? frame.minX-w-4:frame.maxX+4,y:floor(frame.midY-h/2),width:w,height:h)
                        let below = CGRect(x:outgoing ? right-w:left,y:frame.maxY+2,width:w,height:h)
                        let above = below.offsetBy(dx:0,dy:-(frame.height+h+4))
                        guard let next = [side,below,above].first(where:clear) else { continue }
                        badge.frame = next
                    }
                    button.frame = frame
                    button.layer.cornerRadius = size/2
                    button.isHidden = false
                    return
                }
            }
        }
        button.isHidden = true
    }
}

extension Effect {
    /// Offer the host's Save command only when that exact action belongs to the
    /// menu for the visible, non-disappearing message. No audio cache is read.
    func voiceAction(_ cell: UIView,thread: String,message: NSObject,ids: [String],outgoing: Bool,stamp: UIView?) {
        bindVoice(cell,thread:thread,message:message,ids:ids,outgoing:outgoing,stamp:stamp,retry:true)
    }

    private func bindVoice(_ cell: UIView,thread: String,message: NSObject,ids: [String],outgoing: Bool,
                           stamp: UIView?,retry: Bool) {
        func visibleBubble(_ name: String) -> UIView? {
            guard let bubble = obj(cell,name) as? UIView, bubble !== cell, bubble.isDescendant(of:cell),
                  bubble.displayed else { return nil }
            return bubble
        }
        guard let surface = visibleBubble("displayBubbleView") ?? visibleBubble("mainBubbleView"),
              obj(obj(cell,"cellViewModel"),"message") === message else {
            // The list can announce the row before layout or before binding
            // the bubble. One cancellable retry, only for this message.
            if retry {
                later(0.24) { [weak message,weak stamp] effect,owner in
                    guard let cell = owner as? UIView, let message, !yes(message,"recalled"),
                          effect.boundKeys(cell,message:message,thread:thread,expected:ids,requiring:.voiceNotes) != nil else { return }
                    effect.bindVoice(cell,thread:thread,message:message,ids:ids,outgoing:outgoing,stamp:stamp,retry:false)
                }
            }
            return
        }
        guard JTVoiceSave(cell,false) else { return }
        let control = VoiceAccessory(cell:cell,bubble:surface,stamp:stamp,outgoing:outgoing)
        let generation = revision
        let save: () -> Bool = { [weak self,weak control,weak cell,weak message,weak surface] in
            guard let self, self.revision == generation, let cell, let message, let control,
                  control.button.isEnabled, control.superview === cell, cell.window?.isKeyWindow == true,
                  UIApplication.shared.applicationState == .active, let surface, surface.displayed,
                  surface.isDescendant(of:cell), yes(message,"sendFromMe") == outgoing,
                  self.boundKeys(cell,message:message,thread:thread,expected:ids,requiring:.voiceNotes) != nil else { return false }
            guard JTVoiceSave(cell,true) else {
                control.button.isEnabled = false
                control.isHidden = true
                Notice.show(tr("TikTok больше не предлагает сохранение","Saving is no longer available in TikTok"),in:cell)
                return false
            }
            control.button.isEnabled = false
            self.later(0.9) { [weak control] _,_ in control?.button.isEnabled = true }
            return true
        }
        control.button.addAction(UIAction { _ in _ = save() },for:.touchUpInside)
        install(control,in:cell)
        control.setNeedsLayout()

        // VoiceOver can expose a whole row as one element. Preserve its
        // native actions, including when a compact row has no spare margin.
        guard let label = control.button.accessibilityLabel,
              let target = [cell,surface,Visible.cell(cell)].compactMap({ $0 }).first(where:{ $0.isAccessibilityElement }) else { return }
        let previous = target.accessibilityCustomActions
        let hadActions = previous != nil
        let shortcut = UIAccessibilityCustomAction(name:label) { _ in save() }
        target.accessibilityCustomActions = (previous ?? []) + [shortcut]
        rollback.append { [weak target,weak shortcut] in
            guard let target, let shortcut, let actions = target.accessibilityCustomActions,
                  actions.contains(where:{ $0 === shortcut }) else { return }
            let remaining = actions.filter { $0 !== shortcut }
            target.accessibilityCustomActions = !hadActions && remaining.isEmpty ? nil:remaining
        }
    }
}
