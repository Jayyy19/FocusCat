import AppKit
import QuartzCore

final class PetView: NSView {
    var onSingleClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onBeginDrag: (() -> Void)?
    var onDragDelta: ((NSPoint) -> Void)?
    var onEndDrag: (() -> Void)?
    var onMouseMovedOverCat: ((NSPoint) -> Void)?
    var contextMenuProvider: (() -> NSMenu)?

    private let shadowLayer = CALayer()
    private let spriteLayer = CALayer()
    private let particleContainer = CALayer()

    private var currentRow: Int = -1
    private var isDragging = false
    private var dragStartScreen: NSPoint = .zero
    private var didMoveDuringDrag = false

    let horizontalPadding: CGFloat = 20
    let groundBaselineInView: CGFloat = 10
    let topParticleHeadroom: CGFloat = 46

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        guard let root = layer else { return }

        // Soft contact shadow under the cat's paws
        shadowLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.35
        shadowLayer.shadowRadius = 4
        shadowLayer.shadowOffset = .zero
        root.addSublayer(shadowLayer)

        spriteLayer.contentsGravity = .resizeAspect
        spriteLayer.magnificationFilter = .trilinear
        spriteLayer.minificationFilter = .trilinear
        spriteLayer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        root.addSublayer(spriteLayer)

        root.addSublayer(particleContainer)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    func updateVisual(
        frame: SpriteFrame,
        petSize: CGFloat,
        facingRight: Bool,
        squashX: CGFloat,
        squashY: CGFloat,
        airborneHeight: CGFloat,
        isAirbornePose: Bool
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let scale = petSize / 128.0
        let effectiveFootY = isAirbornePose ? 114.0 : Double(frame.metrics.footY)
        let transparentBottom = (127.0 - effectiveFootY) * scale
        let spriteY = groundBaselineInView - transparentBottom

        // Position spriteLayer with anchorPoint (0.5, 0.0) at bottom center
        spriteLayer.bounds = CGRect(x: 0, y: 0, width: petSize, height: petSize)
        spriteLayer.position = CGPoint(x: bounds.midX, y: spriteY)

        // Subtle cross-fade when switching between animation rows or slow breathing/idle poses
        let rowChanged = (frame.metrics.row != currentRow)
        let isSlowRow = (frame.metrics.row == CatAnimRow.idle.rawValue ||
                         frame.metrics.row == CatAnimRow.sleep.rawValue ||
                         frame.metrics.row == CatAnimRow.groom.rawValue ||
                         frame.metrics.row == CatAnimRow.stretch.rawValue)
        if rowChanged || isSlowRow {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = rowChanged ? 0.09 : 0.06
            spriteLayer.add(fade, forKey: "frameFade")
        }
        currentRow = frame.metrics.row
        spriteLayer.contents = frame.cgImage

        let flipX: CGFloat = facingRight ? -1.0 : 1.0
        var t = CATransform3DIdentity
        t = CATransform3DScale(t, flipX * squashX, squashY, 1.0)
        spriteLayer.transform = t

        // Shadow shrinks and fades as the cat jumps higher
        let shadowFactor = max(0.0, 1.0 - airborneHeight / 180.0)
        let shadowW = petSize * 0.56 * shadowFactor
        let shadowH = max(4.0, petSize * 0.08 * shadowFactor)
        shadowLayer.bounds = CGRect(x: 0, y: 0, width: shadowW, height: shadowH)
        shadowLayer.cornerRadius = shadowH * 0.5
        shadowLayer.position = CGPoint(x: bounds.midX, y: groundBaselineInView + 1)
        shadowLayer.opacity = Float(0.55 * shadowFactor)

        CATransaction.commit()
    }

    func emitParticle(_ kind: ParticleKind, at offset: NSPoint) {
        let textLayer = CATextLayer()
        textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        textLayer.alignmentMode = .center

        switch kind {
        case .sleepZ:
            textLayer.string = Bool.random() ? "z" : "Z"
            textLayer.fontSize = CGFloat.random(in: 12...16)
            textLayer.foregroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
            textLayer.shadowColor = NSColor.black.cgColor
            textLayer.shadowOpacity = 0.45
            textLayer.shadowRadius = 2
            textLayer.shadowOffset = .zero
        case .heart:
            textLayer.string = "♥"
            textLayer.fontSize = CGFloat.random(in: 14...18)
            textLayer.foregroundColor = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.56, alpha: 0.95).cgColor
        case .sparkle:
            textLayer.string = "✨"
            textLayer.fontSize = 15
        }

        let startX = bounds.midX + offset.x
        let startY = groundBaselineInView + offset.y
        textLayer.bounds = CGRect(x: 0, y: 0, width: 28, height: 24)
        textLayer.position = CGPoint(x: startX, y: startY)
        particleContainer.addSublayer(textLayer)

        let driftX = CGFloat.random(in: -14...14)
        let riseY: CGFloat = (kind == .sleepZ) ? 34 : 38
        let duration: CFTimeInterval = (kind == .sleepZ) ? 1.7 : 1.1

        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: NSPoint(x: startX, y: startY))
        move.toValue = NSValue(point: NSPoint(x: startX + driftX, y: startY + riseY))
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.0, 1.0, 0.9, 0.0]
        fade.keyTimes = [0.0, 0.18, 0.65, 1.0]
        fade.duration = duration

        let group = CAAnimationGroup()
        group.animations = [move, fade]
        group.duration = duration
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            textLayer.removeFromSuperlayer()
        }
        textLayer.add(group, forKey: "floatParticle")
        CATransaction.commit()
    }

    // MARK: - Mouse Interaction (Never activates app)

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        onMouseMovedOverCat?(local)
    }

    override func mouseDown(with event: NSEvent) {
        isDragging = false
        didMoveDuringDrag = false
        dragStartScreen = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartScreen.x
        let dy = now.y - dragStartScreen.y
        if !isDragging && hypot(dx, dy) > 5.0 {
            isDragging = true
            didMoveDuringDrag = true
            onBeginDrag?()
        }
        if isDragging {
            onDragDelta?(NSPoint(x: dx, y: dy))
            dragStartScreen = now
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            isDragging = false
            onEndDrag?()
            return
        }
        if !didMoveDuringDrag {
            if event.clickCount >= 2 {
                onDoubleClick?()
            } else {
                onSingleClick?()
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = contextMenuProvider?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}
