import UIKit

extension Effect {
    /// Offer the host's Save command only when that exact action belongs to the
    /// menu for the visible, non-disappearing message. No audio cache is read.
    func voiceAction(_ cell: UIView,thread: String,message: NSObject,ids: [String],outgoing: Bool,stamp: UIView?) {
        guard let surface = (obj(cell,"displayBubbleView") ?? obj(cell,"mainBubbleView")) as? UIView, surface.displayed,
              surface.isDescendant(of:cell), JTVoiceSave(cell,false) else { return }
        let bounds = cell.bounds.insetBy(dx:4,dy:1)
        let bubble = surface.convert(surface.bounds,to:cell)
        let space = outgoing ? bubble.minX-bounds.minX:bounds.maxX-bubble.maxX
        let diameter = floor(min(42,bounds.height,space-7))
        let x = outgoing ? floor(bubble.minX-diameter-6):ceil(bubble.maxX+6)
        let y = max(bounds.minY,min(bounds.maxY-diameter,bubble.midY-diameter/2))
        var frame = CGRect(x:x,y:floor(y),width:diameter,height:diameter)
        guard diameter >= 30, bounds.contains(frame) else { return }
        if let stamp, stamp.frame.intersects(frame) {
            let alternative = CGRect(x:outgoing ? frame.minX-stamp.bounds.width-4:frame.maxX+4,
                                     y:frame.midY-stamp.bounds.height/2,
                                     width:stamp.bounds.width,height:stamp.bounds.height).integral
            if bounds.contains(alternative) {
                stamp.frame = alternative
            } else {
                let side = min(diameter,floor(bounds.height-stamp.bounds.height-2))
                guard side >= 30, space >= stamp.bounds.width+6 else { return }
                let left = outgoing ? bubble.minX-side-6:bubble.maxX+6
                frame = CGRect(x:left,y:bounds.minY,width:side,height:side)
                stamp.frame.origin = CGPoint(x:outgoing ? bubble.minX-stamp.bounds.width-6:bubble.maxX+6,
                                             y:frame.maxY+2)
            }
        }
        let button = Control(type:.custom)
        button.tintColor = .label
        button.backgroundColor = .secondarySystemGroupedBackground
        button.frame = frame
        button.autoresizingMask = [outgoing ? .flexibleLeftMargin:.flexibleRightMargin,.flexibleTopMargin]
        button.layer.cornerRadius = frame.height / 2
        button.setImage(UIImage(systemName:"arrow.down.circle",withConfiguration:
                UIImage.SymbolConfiguration(pointSize:19,weight:.medium)),for:.normal)
        button.accessibilityLabel = tr("Сохранить голосовое сообщение","Save voice message")
        button.accessibilityIdentifier = "JerkTok.voice.save"
        let generation = revision
        button.addAction(UIAction { [weak self,weak button,weak cell,weak message] _ in
            guard let self, self.revision == generation, let cell, let message, let button, button.displayed,
                  button.isEnabled, button.superview === cell,
                  self.boundKeys(cell,message:message,thread:thread,expected:ids,requiring:.voiceNotes) != nil else { return }
            guard JTVoiceSave(cell,true) else {
                Notice.show(tr("TikTok больше не предлагает сохранение","Saving is no longer available in TikTok"),in:cell)
                return
            }
            button.isEnabled = false
            self.later(0.9) { [weak button] _,_ in button?.isEnabled = true }
        },for:.touchUpInside)
        install(button,in:cell)
    }
}
