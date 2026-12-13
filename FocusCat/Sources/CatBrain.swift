import AppKit
import Foundation

enum CatState: Equatable {
    case idle
    case walk
    case run
    case groom
    case sleep
    case jump(JumpPhase)
    case play(PlayStyle)
    case stretch
    case dragged

    enum JumpPhase: Equatable {
        case crouch
        case airborne
        case land
    }

    enum PlayStyle: Equatable {
        case swat
        case bellyRoll
    }
}

enum ChaseMode: String, CaseIterable {
    case smart = "Playful (Smart Chase)"
    case always = "Always Chase Cursor"
    case off = "Cozy (Ignore Cursor)"
}

enum ParticleKind {
    case sleepZ
    case heart
    case sparkle
}

protocol CatBrainDelegate: AnyObject {
    func catDidUpdateVisual(
        frame: SpriteFrame,
        position: NSPoint,
        facingRight: Bool,
        squashX: CGFloat,
        squashY: CGFloat,
        airborneHeight: CGFloat,
        stateChanged: Bool
    )
    func catDidEmitParticle(_ kind: ParticleKind, at offset: NSPoint)
}

final class CatBrain {
    weak var delegate: CatBrainDelegate?

    var petSize: CGFloat = 128
    var chaseMode: ChaseMode = .smart
    var perchOnWindows: Bool = true
    var isPaused: Bool = false

    private(set) var state: CatState = .idle
    private(set) var position: NSPoint = .zero
    private(set) var facingRight: Bool = false

    private var velocity: CGPoint = .zero
    private var groundY: CGFloat = 0
    private var targetPoint: NSPoint?
    private var stateTimer: TimeInterval = 0
    private var stateDuration: TimeInterval = 3.0
    private var animTime: TimeInterval = 0
    private var lastFrameKey: String = ""
    private var pendingPostJumpState: CatState?
    private var pendingSleepWalk: Bool = false

    // Squash & stretch spring
    private var squashX: CGFloat = 1.0
    private var squashY: CGFloat = 1.0

    // Cursor tracking for smart chase & petting
    private var lastCursorPos: NSPoint = NSEvent.mouseLocation
    private var cursorSpeed: CGFloat = 0
    private var cursorWiggleScore: CGFloat = 0
    private var cursorIdleTime: TimeInterval = 0
    private var chaseCooldown: TimeInterval = 0

    // Petting detection
    private var petStrokeAccum: CGFloat = 0
    private var lastPetCursorX: CGFloat?
    private var petCooldown: TimeInterval = 0

    // Particle timers
    private var sleepParticleTimer: TimeInterval = 0

    // Reaction cycling
    private var clickReactionIndex: Int = 0

    private var isChasingCursor: Bool = false
    private var stayAsleepUntilTask: Bool = false

    private let gravity: CGFloat = -1250.0

    init() {
        let screen = NSScreen.main ?? NSScreen.screens.first!
        let floorY = ScreenEnvironment.shared.dockFloorY(for: screen)
        let vis = screen.visibleFrame
        position = NSPoint(x: vis.midX, y: floorY)
        groundY = floorY
        enterState(.idle, duration: 2.0)
    }

    // MARK: - Public Commands

    func summonToCursor() {
        stayAsleepUntilTask = false
        let cursor = NSEvent.mouseLocation
        let screen = ScreenEnvironment.shared.screen(containing: cursor)
        let bounds = ScreenEnvironment.shared.walkableBounds(for: screen, petSize: petSize)
        let offsetX: CGFloat = (cursor.x > position.x) ? -52 : 52
        let tx = max(bounds.minX, min(bounds.maxX, cursor.x + offsetX))
        let ty = max(bounds.minY, min(bounds.maxY, cursor.y - 10))
        targetPoint = NSPoint(x: tx, y: ty)
        pendingSleepWalk = false
        enterState(.run, duration: 6.0)
    }

    func goSleepOnDock(stayUntilTask: Bool = true) {
        stayAsleepUntilTask = stayUntilTask
        let screen = ScreenEnvironment.shared.screen(containing: position)
        let spot = ScreenEnvironment.shared.preferredDockSleepSpot(for: screen, petSize: petSize)
        pendingSleepWalk = true
        targetPoint = spot
        if hypot(spot.x - position.x, spot.y - position.y) < 18 {
            position = spot
            groundY = spot.y
            enterState(.sleep, duration: stayUntilTask ? .infinity : Double.random(in: 14...24))
        } else {
            enterState(.walk, duration: 10.0)
        }
    }

    func triggerStretch() {
        stayAsleepUntilTask = false
        velocity = .zero
        targetPoint = nil
        pendingSleepWalk = false
        enterState(.stretch, duration: 2.2)
    }

    func triggerPlay() {
        stayAsleepUntilTask = false
        velocity = .zero
        targetPoint = nil
        pendingSleepWalk = false
        let style: CatState.PlayStyle = Bool.random() ? .bellyRoll : .swat
        enterState(.play(style), duration: 2.4)
        delegate?.catDidEmitParticle(.sparkle, at: NSPoint(x: 0, y: petSize * 0.65))
    }

    func triggerJump(vx: CGFloat = 0, vy: CGFloat = 460) {
        if case .jump = state { return }
        stayAsleepUntilTask = false
        targetPoint = nil
        pendingSleepWalk = false
        velocity = CGPoint(x: vx, y: vy)
        let screen = ScreenEnvironment.shared.screen(containing: position)
        groundY = ScreenEnvironment.shared.dockFloorY(for: screen)
        enterState(.jump(.crouch), duration: 0.09)
    }

    func handleClick(isDoubleClick: Bool) {
        stayAsleepUntilTask = false
        pendingSleepWalk = false
        targetPoint = nil

        if state == .sleep {
            // Wake up gently!
            delegate?.catDidEmitParticle(.heart, at: NSPoint(x: 0, y: petSize * 0.55))
            if isDoubleClick {
                triggerJump(vx: facingRight ? 90 : -90, vy: 420)
            } else {
                enterState(.stretch, duration: 2.1)
            }
            return
        }

        if isDoubleClick {
            delegate?.catDidEmitParticle(.sparkle, at: NSPoint(x: 0, y: petSize * 0.7))
            let dir: CGFloat = facingRight ? 140 : -140
            triggerJump(vx: dir, vy: 500)
            return
        }

        delegate?.catDidEmitParticle(.heart, at: NSPoint(x: CGFloat.random(in: -14...14), y: petSize * 0.72))
        squashX = 1.08
        squashY = 0.92

        clickReactionIndex = (clickReactionIndex + 1) % 4
        switch clickReactionIndex {
        case 0:
            enterState(.play(.bellyRoll), duration: 2.2)
        case 1:
            enterState(.groom, duration: 2.4)
        case 2:
            enterState(.play(.swat), duration: 1.8)
        default:
            triggerJump(vx: 0, vy: 360)
        }
    }

    func beginDrag() {
        stayAsleepUntilTask = false
        targetPoint = nil
        pendingSleepWalk = false
        velocity = .zero
        enterState(.dragged, duration: 999)
    }

    func dragTo(_ newPosition: NSPoint) {
        let dx = newPosition.x - position.x
        if abs(dx) > 0.5 {
            facingRight = dx > 0
        }
        position = newPosition
    }

    func endDrag() {
        let screen = ScreenEnvironment.shared.screen(containing: position)
        let floorY = ScreenEnvironment.shared.dockFloorY(for: screen)
        groundY = floorY
        if position.y > floorY + 8 {
            velocity = CGPoint(x: 0, y: -40)
            enterState(.jump(.airborne), duration: 5.0)
        } else {
            position.y = floorY
            enterState(.idle, duration: 1.5)
        }
    }

    func handleMouseMovedOverCat(localPoint: NSPoint) {
        guard petCooldown <= 0, state != .dragged, !stayAsleepUntilTask else { return }
        if let prevX = lastPetCursorX {
            let delta = abs(localPoint.x - prevX)
            if delta > 2 && delta < 35 {
                petStrokeAccum += delta
            }
        }
        lastPetCursorX = localPoint.x

        if petStrokeAccum > 75 {
            petStrokeAccum = 0
            petCooldown = 2.2
            delegate?.catDidEmitParticle(.heart, at: NSPoint(x: 0, y: petSize * 0.7))
            if state == .idle || state == .walk || state == .sleep {
                enterState(.play(.bellyRoll), duration: 2.2)
            }
        }
    }

    // MARK: - 60Hz Tick

    func tick(dt: TimeInterval) {
        guard !isPaused else { return }
        let clampedDT = min(dt, 0.05)

        stateTimer += clampedDT
        animTime += clampedDT
        if chaseCooldown > 0 { chaseCooldown -= clampedDT }
        if petCooldown > 0 { petCooldown -= clampedDT }

        // Smoothly relax squash & stretch back to (1, 1)
        let relax = min(1.0, CGFloat(clampedDT) * 14.0)
        squashX += (1.0 - squashX) * relax
        squashY += (1.0 - squashY) * relax

        updateCursorMetrics(dt: clampedDT)
        updateBehavior(dt: clampedDT)
        emitVisualUpdate()
    }

    // MARK: - Cursor Awareness

    private func updateCursorMetrics(dt: TimeInterval) {
        let nowCursor = NSEvent.mouseLocation
        let dist = hypot(nowCursor.x - lastCursorPos.x, nowCursor.y - lastCursorPos.y)
        cursorSpeed = dist / CGFloat(max(dt, 0.001))

        if dist > 3 && dist < 140 {
            let distToCat = hypot(nowCursor.x - position.x, nowCursor.y - (position.y + petSize * 0.45))
            if distToCat < 520 {
                cursorWiggleScore = min(100, cursorWiggleScore + dist * 0.65)
            }
        }
        cursorWiggleScore = max(0, cursorWiggleScore - CGFloat(dt) * 24.0)

        if dist < 2.0 {
            cursorIdleTime += dt
        } else {
            cursorIdleTime = 0
        }
        lastCursorPos = nowCursor
    }

    // MARK: - Behavior & Physics

    private func updateBehavior(dt: TimeInterval) {
        let screen = ScreenEnvironment.shared.screen(containing: position)
        let floorY = ScreenEnvironment.shared.dockFloorY(for: screen)
        let bounds = ScreenEnvironment.shared.walkableBounds(for: screen, petSize: petSize)

        switch state {
        case .dragged:
            return

        case .jump(let phase):
            switch phase {
            case .crouch:
                if stateTimer >= 0.09 {
                    squashX = 0.90
                    squashY = 1.12
                    enterState(.jump(.airborne), duration: 4.0)
                }
            case .airborne:
                velocity.y += gravity * CGFloat(dt)
                position.x += velocity.x * CGFloat(dt)
                position.y += velocity.y * CGFloat(dt)

                if position.x < bounds.minX {
                    position.x = bounds.minX
                    velocity.x = abs(velocity.x) * 0.5
                } else if position.x > bounds.maxX {
                    position.x = bounds.maxX
                    velocity.x = -abs(velocity.x) * 0.5
                }

                // Check landing on window ledge if falling
                var landedY: CGFloat? = nil
                if velocity.y < 0 && perchOnWindows {
                    let ledges = ScreenEnvironment.shared.windowTopLedges(on: screen, petSize: petSize)
                    for ledge in ledges {
                        if position.x >= ledge.minX && position.x <= ledge.maxX &&
                           position.y <= ledge.y && position.y >= ledge.y - 26 {
                            landedY = ledge.y
                            break
                        }
                    }
                }

                if let ledgeY = landedY {
                    position.y = ledgeY
                    groundY = ledgeY
                    velocity = .zero
                    squashX = 1.14
                    squashY = 0.86
                    enterState(.jump(.land), duration: 0.20)
                } else if position.y <= floorY {
                    position.y = floorY
                    groundY = floorY
                    velocity = .zero
                    squashX = 1.14
                    squashY = 0.86
                    enterState(.jump(.land), duration: 0.20)
                }

            case .land:
                if stateTimer >= 0.20 {
                    if let next = pendingPostJumpState {
                        pendingPostJumpState = nil
                        enterState(next, duration: 2.0)
                    } else {
                        enterState(.idle, duration: Double.random(in: 1.5...3.2))
                    }
                }
            }
            return

        case .sleep:
            sleepParticleTimer += dt
            if sleepParticleTimer >= 1.65 {
                sleepParticleTimer = 0
                delegate?.catDidEmitParticle(.sleepZ, at: NSPoint(x: facingRight ? 16 : -16, y: petSize * 0.48))
            }
            // Gently wake up after nap unless user requested indefinite sleep
            if !stayAsleepUntilTask && stateTimer >= stateDuration {
                enterState(.stretch, duration: 2.2)
            }
            return

        case .stretch, .groom, .play:
            if chaseMode == .always && shouldChaseCursor() {
                startChasingCursor(on: screen, bounds: bounds)
                return
            }
            if stateTimer >= stateDuration {
                chooseNextState(on: screen, floorY: floorY, bounds: bounds)
            }
            return

        case .idle:
            // Occasionally look toward cursor if nearby
            let cursor = lastCursorPos
            if hypot(cursor.x - position.x, cursor.y - position.y) < 320 && chaseMode != .off {
                facingRight = cursor.x > position.x
            }
            if shouldChaseCursor() {
                startChasingCursor(on: screen, bounds: bounds)
                return
            }
            if stateTimer >= stateDuration {
                chooseNextState(on: screen, floorY: floorY, bounds: bounds)
            }
            return

        case .walk, .run:
            if shouldChaseCursor() && !pendingSleepWalk && state == .walk {
                startChasingCursor(on: screen, bounds: bounds)
                return
            }

            if state == .run && isChasingCursor && !pendingSleepWalk {
                // Live-track the cursor every frame so there is zero lag
                let cursor = lastCursorPos
                let cScreen = ScreenEnvironment.shared.screen(containing: cursor)
                let cBounds = ScreenEnvironment.shared.walkableBounds(for: cScreen, petSize: petSize)
                let offsetX: CGFloat = (cursor.x > position.x) ? -42 : 42
                targetPoint = NSPoint(
                    x: max(cBounds.minX, min(cBounds.maxX, cursor.x + offsetX)),
                    y: max(cBounds.minY, min(cBounds.maxY, cursor.y - 10))
                )
            }

            guard let target = targetPoint else {
                isChasingCursor = false
                enterState(.idle, duration: 2.0)
                return
            }

            let dx = target.x - position.x
            let dy = target.y - position.y
            let dist = hypot(dx, dy)

            if dist < 10.0 {
                position = target
                targetPoint = nil
                let wasChasing = isChasingCursor
                isChasingCursor = false
                if pendingSleepWalk {
                    pendingSleepWalk = false
                    groundY = floorY
                    enterState(.sleep, duration: stayAsleepUntilTask ? .infinity : Double.random(in: 14...24))
                } else if state == .run && wasChasing {
                    chaseCooldown = (chaseMode == .always) ? 0.15 : 1.4
                    let cursorDist = hypot(lastCursorPos.x - position.x, lastCursorPos.y - position.y)
                    if cursorDist < 110 {
                        facingRight = lastCursorPos.x > position.x
                        let style: CatState.PlayStyle = Bool.random() ? .swat : .bellyRoll
                        enterState(.play(style), duration: 1.4)
                    } else {
                        enterState(.idle, duration: 1.4)
                    }
                } else {
                    enterState(.idle, duration: Double.random(in: 1.6...3.8))
                }
                return
            }

            let speed: CGFloat
            if state == .run {
                // Balanced sprint speed: responsive without feeling frantic
                speed = min(520.0, max(320.0, dist * 2.0))
            } else {
                speed = 95.0
            }
            let step = min(dist, speed * CGFloat(dt))
            let nx = dx / dist
            let ny = dy / dist
            position.x += nx * step
            position.y += ny * step

            if abs(dx) > 1.5 {
                facingRight = dx > 0
            }

            if stateTimer >= stateDuration {
                targetPoint = nil
                pendingSleepWalk = false
                enterState(.idle, duration: 1.8)
            }
        }
    }

    private func shouldChaseCursor() -> Bool {
        if chaseMode == .off || chaseCooldown > 0 { return false }
        let cursor = lastCursorPos
        let dist = hypot(cursor.x - position.x, cursor.y - (position.y + petSize * 0.4))
        if chaseMode == .always {
            return dist > 56
        }
        // Smart mode: chase quickly when user moves cursor near the cat
        if cursorWiggleScore > 14 && dist > 56 && dist < 560 {
            return true
        }
        return false
    }

    private func startChasingCursor(on screen: NSScreen, bounds: (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat)) {
        let cursor = lastCursorPos
        let cScreen = ScreenEnvironment.shared.screen(containing: cursor)
        let cBounds = ScreenEnvironment.shared.walkableBounds(for: cScreen, petSize: petSize)
        let offsetX: CGFloat = (cursor.x > position.x) ? -42 : 42
        targetPoint = NSPoint(
            x: max(cBounds.minX, min(cBounds.maxX, cursor.x + offsetX)),
            y: max(cBounds.minY, min(cBounds.maxY, cursor.y - 10))
        )
        pendingSleepWalk = false
        isChasingCursor = true
        enterState(.run, duration: 5.0)
    }

    private func chooseNextState(on screen: NSScreen, floorY: CGFloat, bounds: (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat)) {
        let roll = Int.random(in: 0..<100)

        if roll < 32 {
            // Walk somewhere on the Dock or screen
            let walkOnDock = position.y <= floorY + 25 || Bool.random()
            let tx = CGFloat.random(in: bounds.minX...bounds.maxX)
            let ty = walkOnDock ? floorY : CGFloat.random(in: floorY...min(bounds.maxY, floorY + 260))
            targetPoint = NSPoint(x: tx, y: ty)
            enterState(.walk, duration: 8.0)
        } else if roll < 48 {
            // Head to the Dock/taskbar and curl up to sleep!
            goSleepOnDock(stayUntilTask: false)
        } else if roll < 62 {
            // Groom paws
            enterState(.groom, duration: 2.6)
        } else if roll < 74 {
            // Big yoga stretch
            enterState(.stretch, duration: 2.2)
        } else if roll < 86 {
            // Play / swat / roll on back
            let style: CatState.PlayStyle = Bool.random() ? .bellyRoll : .swat
            enterState(.play(style), duration: 2.2)
        } else if roll < 95 {
            // Playful hop/jump! Maybe up onto a window ledge if one is above!
            if perchOnWindows && Bool.random() {
                let ledges = ScreenEnvironment.shared.windowTopLedges(on: screen, petSize: petSize)
                if let nearby = ledges.first(where: { position.x >= $0.minX && position.x <= $0.maxX && $0.y > position.y && $0.y - position.y < 240 }) {
                    let neededV = sqrt(2.0 * abs(gravity) * (nearby.y - position.y + 40))
                    triggerJump(vx: CGFloat.random(in: -50...50), vy: min(680, neededV))
                    return
                }
            }
            triggerJump(vx: CGFloat.random(in: -110...110), vy: CGFloat.random(in: 360...480))
        } else {
            // Spontaneous zoomies run across the screen!
            let tx = CGFloat.random(in: bounds.minX...bounds.maxX)
            targetPoint = NSPoint(x: tx, y: floorY)
            enterState(.run, duration: 4.5)
        }
    }

    private func enterState(_ newState: CatState, duration: TimeInterval) {
        let changed = (state != newState)
        state = newState
        stateTimer = 0
        stateDuration = duration
        if changed {
            animTime = 0
            sleepParticleTimer = 0.6
        }
    }

    // MARK: - Frame Selection

    private func currentRowAndCol() -> (CatAnimRow, Int) {
        switch state {
        case .idle:
            let seq = [0, 1, 2, 3, 4, 5, 4, 3, 2, 1]
            let idx = Int(animTime * 6.5) % seq.count
            return (.idle, seq[idx])

        case .walk:
            let idx = Int(animTime * 11.0) % 6
            return (.walk, idx)

        case .run:
            let idx = Int(animTime * 16.0) % 6
            return (.run, idx)

        case .groom:
            let seq = [0, 1, 2, 3, 4, 5, 4, 5, 4, 3, 2, 1]
            let idx = min(seq.count - 1, Int(animTime * 5.2))
            return (.groom, seq[idx])

        case .sleep:
            let seq = [0, 1, 2, 3, 4, 5, 4, 3, 2, 1]
            let idx = Int(animTime * 3.5) % seq.count
            return (.sleep, seq[idx])

        case .jump(let phase):
            switch phase {
            case .crouch:
                return (.jump, 0)
            case .airborne:
                if velocity.y > 130 {
                    return (.jump, 1)
                } else if velocity.y > -130 {
                    return (.jump, 2)
                } else {
                    return (.jump, 3)
                }
            case .land:
                return (.jump, stateTimer < 0.10 ? 4 : 5)
            }

        case .play(let style):
            switch style {
            case .swat:
                let seq = [0, 1, 2, 1, 2, 1, 0]
                let idx = Int(animTime * 8.5) % seq.count
                return (.play, seq[idx])
            case .bellyRoll:
                let seq = [0, 1, 3, 4, 3, 4, 3, 5]
                let idx = min(seq.count - 1, Int(animTime * 5.0))
                return (.play, seq[idx])
            }

        case .stretch:
            let seq = [0, 1, 2, 3, 4, 5, 4, 5, 3, 2, 1]
            let idx = min(seq.count - 1, Int(animTime * 5.5))
            return (.stretch, seq[idx])

        case .dragged:
            let seq = [2, 3]
            let idx = Int(animTime * 7.0) % seq.count
            return (.jump, seq[idx])
        }
    }

    private func emitVisualUpdate() {
        let (row, col) = currentRowAndCol()
        guard let frame = SpriteStore.shared.frame(row: row, col: col) else { return }

        let key = "\(row.rawValue)_\(col)"
        let changed = (key != lastFrameKey)
        lastFrameKey = key

        let screen = ScreenEnvironment.shared.screen(containing: position)
        let floorY = ScreenEnvironment.shared.dockFloorY(for: screen)
        let airHeight = max(0, position.y - floorY)

        delegate?.catDidUpdateVisual(
            frame: frame,
            position: position,
            facingRight: facingRight,
            squashX: squashX,
            squashY: squashY,
            airborneHeight: airHeight,
            stateChanged: changed
        )
    }
}
