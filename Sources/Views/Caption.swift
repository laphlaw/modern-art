import Cocoa

// The lyric layer stays available in the clean, controls-hidden view.
final class Caption: NSView {
    private var previous = [String]()
    private var animation: CADisplayLink?
    private var start: CFTimeInterval = 0
    private var progress: CGFloat = 1
    var rows = [String]() {
        didSet {
            guard rows != oldValue else { return }
            animation?.invalidate()
            animation = nil
            previous = []
            progress = 1
            needsDisplay = true
            guard oldValue.count > 1, rows.first == oldValue[1],
                !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                (superview as? Canvas)?.playbackPaused != true
            else { return }
            previous = oldValue
            progress = 0
            start = CACurrentMediaTime()
            let link = displayLink(target: self, selector: #selector(advance(_:)))
            animation = link
            link.add(to: .main, forMode: .common)
        }
    }
    @objc private func advance(_ link: CADisplayLink) {
        let t = max(0, min(1, (link.targetTimestamp - start) / 0.36))
        progress = t * t * (3 - 2 * t)
        if t >= 1 {
            link.invalidate()
            animation = nil
            previous = []
        }
        needsDisplay = true
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let current = rows.first else { return }
        let side = (superview as? Canvas)?.mode == .slowBurn
        let width = bounds.width * (side ? 0.325 : 0.9)
        let base =
            side
            ? min(39, max(17, bounds.width * 0.025), bounds.height * 0.046)
            : min(46, max(21, bounds.width * 0.03), bounds.height * 0.052)
        let scales: [CGFloat] = [1, 0.81, 0.71, 0.63]
        let opacity: [CGFloat] = side ? [1, 0.79, 0.64, 0.49] : [1, 0.72, 0.51, 0.34]
        // Slot centers are independent of text length, wrapping and animation.
        let offsets: [CGFloat] = side ? [0, 2.14, 3.94, 5.54] : [0, 1.45, 2.66, 3.74]
        let mountains = (superview as? Canvas)?.mode == .kidA
        let anchor = mountains ? bounds.height * 0.79 : bounds.midY + (side ? 2.44 * base : 0)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if side {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.75)
            shadow.shadowOffset = NSSize(width: base * 0.23, height: -base * 0.87)
            shadow.shadowBlurRadius = base * 0.34
            shadow.set()
        } else if mountains || (superview as? Canvas)?.mode == .livingWorlds {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black
            shadow.shadowOffset = NSSize(width: 0, height: -base * 0.06)
            shadow.shadowBlurRadius = base * 0.12
            shadow.set()
        }
        func drawLine(_ words: String, slot: Int, fade: CGFloat, rise: CGFloat = 0) {
            guard fade > 0 else { return }
            let alpha = fade * (opacity[slot] + rise * (1 - opacity[slot]))
            let scale = scales[slot] + rise * (1 - scales[slot])
            let y = anchor - base * offsets[slot] * (1 - rise)
            func text(_ pt: CGFloat) -> NSAttributedString {
                NSAttributedString(
                    string: words,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: pt, weight: .semibold),
                        .foregroundColor: NSColor.white.withAlphaComponent(alpha),
                    ])
            }
            let fit = min(1, width / max(1, text(base).size().width))
            let line = text(base * (side ? max(0.81, fit) : fit))
            let box = NSSize(width: width + 1, height: 1000)
            let h = ceil(line.boundingRect(with: box, options: options).height) + 2
            let transform = NSAffineTransform()
            transform.translateX(by: side ? bounds.width * 0.045 : bounds.midX, yBy: y)
            transform.scale(by: scale * min(1, 2.06 * base / h))
            NSGraphicsContext.saveGraphicsState()
            transform.concat()
            if side {
                line.draw(
                    with: NSRect(x: 0, y: -h / 2, width: box.width, height: h), options: options, context: nil
                )
            } else {
                line.draw(at: NSPoint(x: -line.size().width / 2, y: -line.size().height / 2))
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        // Fade the previous words in place. Only the promoted line travels.
        if let old = previous.first {
            drawLine(old, slot: 0, fade: max(0, 1 - progress * 2.4))
            for i in 2..<max(2, min(previous.count, 4)) {
                drawLine(previous[i], slot: i, fade: max(0, 1 - progress * 2))
            }
        }
        for i in 1..<min(rows.count, 4) {
            drawLine(rows[i], slot: i, fade: max(0, progress * 2 - 1))
        }
        drawLine(current, slot: 1, fade: 1, rise: progress)
    }
}
