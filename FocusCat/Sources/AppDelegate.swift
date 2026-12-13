import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, CatBrainDelegate {
    private var panel: PetPanel!
    private var petView: PetView!
    private let brain = CatBrain()
    private var statusItem: NSStatusItem!
    private var tickTimer: Timer?
    private var lastTickDate = Date()

    private var isGhostMode = false
    private var isCatVisible = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        guard SpriteStore.shared.isLoaded else {
            NSLog("FocusCat: Sprites failed to load!")
            NSApp.terminate(nil)
            return
        }

        let initialRect = panelRect(for: brain.position, petSize: brain.petSize)
        panel = PetPanel(contentRect: initialRect)
        petView = PetView(frame: NSRect(origin: .zero, size: initialRect.size))
        panel.contentView = petView
        panel.orderFrontRegardless()

        wireCallbacks()
        setupStatusItem()

        brain.delegate = self
        lastTickDate = Date()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.step()
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func panelRect(for groundPos: NSPoint, petSize: CGFloat) -> NSRect {
        let hPad: CGFloat = 20
        let baseline: CGFloat = 10
        let headroom: CGFloat = 46
        let w = petSize + hPad * 2
        let h = petSize + baseline + headroom
        return NSRect(
            x: groundPos.x - w * 0.5,
            y: groundPos.y - baseline,
            width: w,
            height: h
        )
    }

    private func wireCallbacks() {
        petView.onSingleClick = { [weak self] in
            self?.brain.handleClick(isDoubleClick: false)
        }
        petView.onDoubleClick = { [weak self] in
            self?.brain.handleClick(isDoubleClick: true)
        }
        petView.onBeginDrag = { [weak self] in
            self?.brain.beginDrag()
        }
        petView.onDragDelta = { [weak self] delta in
            guard let self else { return }
            let next = NSPoint(x: self.brain.position.x + delta.x, y: self.brain.position.y + delta.y)
            self.brain.dragTo(next)
        }
        petView.onEndDrag = { [weak self] in
            self?.brain.endDrag()
        }
        petView.onMouseMovedOverCat = { [weak self] localPt in
            self?.brain.handleMouseMovedOverCat(localPoint: localPt)
        }
        petView.contextMenuProvider = { [weak self] in
            self?.buildMenu() ?? NSMenu()
        }
    }

    private func step() {
        let now = Date()
        let dt = now.timeIntervalSince(lastTickDate)
        lastTickDate = now
        brain.tick(dt: dt)
    }

    // MARK: - CatBrainDelegate

    func catDidUpdateVisual(
        frame: SpriteFrame,
        position: NSPoint,
        facingRight: Bool,
        squashX: CGFloat,
        squashY: CGFloat,
        airborneHeight: CGFloat,
        stateChanged: Bool
    ) {
        let targetRect = panelRect(for: position, petSize: brain.petSize)
        if panel.frame.size != targetRect.size {
            panel.setFrame(targetRect, display: false)
            petView.frame = NSRect(origin: .zero, size: targetRect.size)
        } else if panel.frame.origin != targetRect.origin {
            panel.setFrameOrigin(targetRect.origin)
        }

        let isAirbornePose: Bool
        if case .jump(.airborne) = brain.state {
            isAirbornePose = true
        } else if case .dragged = brain.state {
            isAirbornePose = true
        } else {
            isAirbornePose = false
        }

        petView.updateVisual(
            frame: frame,
            petSize: brain.petSize,
            facingRight: facingRight,
            squashX: squashX,
            squashY: squashY,
            airborneHeight: airborneHeight,
            isAirbornePose: isAirbornePose
        )
    }

    func catDidEmitParticle(_ kind: ParticleKind, at offset: NSPoint) {
        petView.emitParticle(kind, at: offset)
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let icon = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "FocusCat")
                ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "FocusCat")
            icon?.isTemplate = true
            button.image = icon
            button.toolTip = "FocusCat Desktop Pet"
        }
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let titleItem = NSMenuItem(title: "FocusCat", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        let showCatItem = makeItem("Show Cat", action: #selector(actionToggleShowCat))
        showCatItem.state = isCatVisible ? .on : .off
        menu.addItem(showCatItem)
        menu.addItem(.separator())

        // Quick Actions
        menu.addItem(makeItem("Come to Cursor", action: #selector(actionComeToCursor)))
        menu.addItem(makeItem("Sleep on Taskbar", action: #selector(actionSleepOnDock)))
        menu.addItem(makeItem("Stretch", action: #selector(actionStretch)))
        menu.addItem(makeItem("Play / Roll", action: #selector(actionPlay)))
        menu.addItem(makeItem("Jump", action: #selector(actionJump)))
        menu.addItem(.separator())

        // Chase Mode Submenu
        let chaseSub = NSMenu()
        for mode in ChaseMode.allCases {
            let item = NSMenuItem(title: mode.rawValue, action: #selector(actionSelectChaseMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (brain.chaseMode == mode) ? .on : .off
            chaseSub.addItem(item)
        }
        let chaseMenu = NSMenuItem(title: "Cursor Behavior", action: nil, keyEquivalent: "")
        chaseMenu.submenu = chaseSub
        menu.addItem(chaseMenu)

        // Size Submenu
        let sizeSub = NSMenu()
        let sizes: [(String, CGFloat)] = [("Small (96px)", 96), ("Medium (128px)", 128), ("Large (160px)", 160)]
        for (label, val) in sizes {
            let item = NSMenuItem(title: label, action: #selector(actionSelectSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = val
            item.state = (abs(brain.petSize - val) < 1) ? .on : .off
            sizeSub.addItem(item)
        }
        let sizeMenu = NSMenuItem(title: "Cat Size", action: nil, keyEquivalent: "")
        sizeMenu.submenu = sizeSub
        menu.addItem(sizeMenu)

        menu.addItem(.separator())

        let perchItem = makeItem("Perch on App Windows", action: #selector(actionTogglePerch))
        perchItem.state = brain.perchOnWindows ? .on : .off
        menu.addItem(perchItem)

        let ghostItem = makeItem("Click-Through (Ghost Mode)", action: #selector(actionToggleGhost))
        ghostItem.state = isGhostMode ? .on : .off
        menu.addItem(ghostItem)

        let pauseItem = makeItem(brain.isPaused ? "Resume Cat" : "Pause Cat", action: #selector(actionTogglePause))
        menu.addItem(pauseItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("Quit FocusCat", action: #selector(actionQuit), key: "q"))

        return menu
    }

    private func makeItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func refreshMenu() {
        statusItem.menu = buildMenu()
    }

    @objc private func actionComeToCursor() {
        brain.isPaused = false
        brain.summonToCursor()
        refreshMenu()
    }

    @objc private func actionSleepOnDock() {
        brain.isPaused = false
        brain.goSleepOnDock()
        refreshMenu()
    }

    @objc private func actionStretch() {
        brain.isPaused = false
        brain.triggerStretch()
        refreshMenu()
    }

    @objc private func actionPlay() {
        brain.isPaused = false
        brain.triggerPlay()
        refreshMenu()
    }

    @objc private func actionJump() {
        brain.isPaused = false
        brain.triggerJump()
        refreshMenu()
    }

    @objc private func actionSelectChaseMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = ChaseMode(rawValue: raw) {
            brain.chaseMode = mode
        }
        refreshMenu()
    }

    @objc private func actionSelectSize(_ sender: NSMenuItem) {
        if let size = sender.representedObject as? CGFloat {
            brain.petSize = size
        }
        refreshMenu()
    }

    @objc private func actionToggleShowCat() {
        isCatVisible.toggle()
        if isCatVisible {
            brain.isPaused = false
            panel.orderFrontRegardless()
        } else {
            brain.isPaused = true
            panel.orderOut(nil)
        }
        refreshMenu()
    }

    @objc private func actionTogglePerch() {
        brain.perchOnWindows.toggle()
        refreshMenu()
    }

    @objc private func actionToggleGhost() {
        isGhostMode.toggle()
        panel.ignoresMouseEvents = isGhostMode
        refreshMenu()
    }

    @objc private func actionTogglePause() {
        brain.isPaused.toggle()
        refreshMenu()
    }

    @objc private func actionQuit() {
        NSApp.terminate(nil)
    }
}
