import ShiftEngine
import SpriteKit
import UIKit

struct ShiftHUDState: Equatable {
    let moves: Int
    let clearedBlocks: Int
    let totalBlocks: Int
    let canUndo: Bool
    let isWon: Bool
}

@MainActor
final class ShiftScene: SKScene {
    var onHUDChange: ((ShiftHUDState) -> Void)?

    private var game: ShiftGame
    private var isDark: Bool
    private var palette: ShiftPalette { ShiftPalette(isDark: isDark) }

    // Geometry
    private var cellSize: CGFloat = 52
    private var boardOrigin: CGPoint = .zero
    private let framePadding: CGFloat = 14
    private let gateThickness: CGFloat = 10

    // Scene layers
    private let boardLayer = SKNode()
    private let blocksLayer = SKNode()
    private let exitCropNode = SKCropNode()
    private let gatesLayer = SKNode()
    private let cratesLayer = SKNode()
    private let fxLayer = SKNode()

    private struct GateEntry {
        let gate: Gate
        let node: SKShapeNode
        var isHidden: Bool = false
        var counter: SKNode?
        var isFrozen: Bool = false
    }

    private var blockNodes: [Int: SKNode] = [:]
    private var gateNodes: [GateEntry] = []
    private var crateNodes: [Int: SKNode] = [:]

    // Continuous 120 Hz drag physics state
    private struct DragState {
        let blockID: Int
        let block: Block
        let startOrigin: GridPoint
        let touchOffset: CGPoint
        let obstacles: Set<GridPoint>
        let reachable: Set<GridPoint>
        var pos: CGPoint
        var target: CGPoint
        var lastHapticCell: GridPoint
    }

    private var drag: DragState?
    private var lastUpdateTime: TimeInterval?

    init(level: ShiftLevel, isDark: Bool) {
        self.game = ShiftGame(level: level)
        self.isDark = isDark
        super.init(size: CGSize(width: 390, height: 520))
        self.scaleMode = .resizeFill
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.isMultipleTouchEnabled = false
        view.preferredFramesPerSecond = 120

        if boardLayer.parent == nil {
            boardLayer.zPosition = 0
            blocksLayer.zPosition = 5
            exitCropNode.zPosition = 8
            gatesLayer.zPosition = 15
            cratesLayer.zPosition = 6
            fxLayer.zPosition = 30
            addChild(boardLayer)
            addChild(cratesLayer)
            addChild(blocksLayer)
            addChild(exitCropNode)
            addChild(gatesLayer)
            addChild(fxLayer)
        }

        rebuildAll(animated: false)
        emitHUD()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        rebuildAll(animated: false)
    }

    func setLevel(_ level: ShiftLevel) {
        cancelActiveDrag()
        exitCropNode.removeAllChildren()
        fxLayer.removeAllChildren()
        game = ShiftGame(level: level)
        rebuildAll(animated: true)
        emitHUD()
    }

    func setAppearance(isDark: Bool) {
        guard self.isDark != isDark else { return }
        self.isDark = isDark
        rebuildAll(animated: false)
    }

    func undo() {
        cancelActiveDrag()
        guard game.undo() else { return }
        Haptics.shared.buttonTap()
        syncBlockNodes(animated: true)
        updateLockBadges(animated: true)
        updateGateVisibility(animated: true)
        updateCrates(animated: true)
        emitHUD()
    }

    func reset() {
        cancelActiveDrag()
        exitCropNode.removeAllChildren()
        fxLayer.removeAllChildren()
        game.reset()
        Haptics.shared.buttonTap()
        syncBlockNodes(animated: true)
        updateLockBadges(animated: true)
        updateGateVisibility(animated: true)
        updateCrates(animated: true)
        emitHUD()
    }

    // MARK: - 120 Hz Continuous Physics Loop

    override func update(_ currentTime: TimeInterval) {
        let dt: CGFloat
        if let last = lastUpdateTime {
            dt = CGFloat(min(max(currentTime - last, 1.0 / 240.0), 1.0 / 20.0))
        } else {
            dt = 1.0 / 120.0
        }
        lastUpdateTime = currentTime

        guard var state = drag, let node = blockNodes[state.blockID] else { return }

        let frameStartPos = state.pos
        let follow = 1.0 - exp(-46.0 * dt)

        // Respect axis lock directly in continuous tracking.
        let targetX = state.block.axisLock == .vertical ? state.pos.x : state.target.x
        let targetY = state.block.axisLock == .horizontal ? state.pos.y : state.target.y

        let desired = CGPoint(
            x: state.pos.x + (targetX - state.pos.x) * follow,
            y: state.pos.y + (targetY - state.pos.y) * follow
        )

        let totalDX = desired.x - state.pos.x
        let totalDY = desired.y - state.pos.y
        let distance = hypot(totalDX, totalDY)
        let subSteps = max(1, Int(ceil(distance / 0.14)))
        let subDT = dt / CGFloat(subSteps)

        for stepIndex in 0 ..< subSteps {
            let remaining = CGFloat(subSteps - stepIndex)
            let stepTargetX = state.pos.x + (desired.x - state.pos.x) / remaining
            let stepTargetY = state.pos.y + (desired.y - state.pos.y) / remaining

            let prevPos = state.pos
            let dxIntent = targetX - state.pos.x
            let dyIntent = targetY - state.pos.y

            switch state.block.axisLock {
            case .horizontal:
                advanceX(state: &state, to: stepTargetX, dt: subDT, allowCornerAssist: false)
            case .vertical:
                advanceY(state: &state, to: stepTargetY, dt: subDT, allowCornerAssist: false)
            case .none:
                if abs(dxIntent) >= abs(dyIntent) {
                    advanceX(state: &state, to: stepTargetX, dt: subDT, allowCornerAssist: true)
                    advanceY(state: &state, to: stepTargetY, dt: subDT, allowCornerAssist: true)
                } else {
                    advanceY(state: &state, to: stepTargetY, dt: subDT, allowCornerAssist: true)
                    advanceX(state: &state, to: stepTargetX, dt: subDT, allowCornerAssist: true)
                }
            }

            if hypot(state.pos.x - prevPos.x, state.pos.y - prevPos.y) < 0.0001 {
                break
            }
        }

        let movedThisFrame = hypot(state.pos.x - frameStartPos.x, state.pos.y - frameStartPos.y)
        Haptics.shared.continuousDrag(speedCellsPerSec: movedThisFrame / dt, now: currentTime)

        let nearest = GridPoint(x: Int(round(state.pos.x)), y: Int(round(state.pos.y)))
        if nearest != state.lastHapticCell,
           abs(state.pos.x - CGFloat(nearest.x)) < 0.35,
           abs(state.pos.y - CGFloat(nearest.y)) < 0.35
        {
            state.lastHapticCell = nearest
            Haptics.shared.step()
        }

        if let exit = matchingGateExit(for: state) {
            drag = state
            node.position = CGPoint(
                x: boardOrigin.x + state.pos.x * cellSize,
                y: boardOrigin.y + state.pos.y * cellSize
            )
            triggerGateDisintegration(block: state.block, at: exit.origin, via: exit.edge)
            return
        }

        node.position = CGPoint(
            x: boardOrigin.x + state.pos.x * cellSize,
            y: boardOrigin.y + state.pos.y * cellSize
        )
        drag = state
    }

    private func advanceX(state: inout DragState, to targetX: CGFloat, dt: CGFloat, allowCornerAssist: Bool) {
        let shape = state.block.shape
        let clamped = sweepX(
            from: state.pos.x,
            to: targetX,
            atY: state.pos.y,
            shape: shape,
            obstacles: state.obstacles
        )
        let moved = abs(clamped - state.pos.x)
        let wanted = abs(targetX - state.pos.x)
        state.pos.x = clamped

        if allowCornerAssist && wanted > 0.004 && moved < wanted * 0.45 {
            let nearestY = round(state.pos.y)
            let yDiff = nearestY - state.pos.y
            if abs(yDiff) > 0.001 && abs(yDiff) <= 0.40 {
                let dirSign: CGFloat = targetX > state.pos.x ? 1.0 : -1.0
                let probe = sweepX(
                    from: state.pos.x,
                    to: state.pos.x + dirSign * 0.12,
                    atY: nearestY,
                    shape: shape,
                    obstacles: state.obstacles
                )
                if abs(probe - state.pos.x) > 0.04 {
                    let nudge = min(abs(yDiff), dt * 18.0) * (yDiff > 0 ? 1.0 : -1.0)
                    state.pos.y = sweepY(
                        from: state.pos.y,
                        to: state.pos.y + nudge,
                        atX: state.pos.x,
                        shape: shape,
                        obstacles: state.obstacles
                    )
                    state.pos.x = sweepX(
                        from: state.pos.x,
                        to: targetX,
                        atY: state.pos.y,
                        shape: shape,
                        obstacles: state.obstacles
                    )
                }
            }
        }
    }

    private func advanceY(state: inout DragState, to targetY: CGFloat, dt: CGFloat, allowCornerAssist: Bool) {
        let shape = state.block.shape
        let clamped = sweepY(
            from: state.pos.y,
            to: targetY,
            atX: state.pos.x,
            shape: shape,
            obstacles: state.obstacles
        )
        let moved = abs(clamped - state.pos.y)
        let wanted = abs(targetY - state.pos.y)
        state.pos.y = clamped

        if allowCornerAssist && wanted > 0.004 && moved < wanted * 0.45 {
            let nearestX = round(state.pos.x)
            let xDiff = nearestX - state.pos.x
            if abs(xDiff) > 0.001 && abs(xDiff) <= 0.40 {
                let dirSign: CGFloat = targetY > state.pos.y ? 1.0 : -1.0
                let probe = sweepY(
                    from: state.pos.y,
                    to: state.pos.y + dirSign * 0.12,
                    atX: nearestX,
                    shape: shape,
                    obstacles: state.obstacles
                )
                if abs(probe - state.pos.y) > 0.04 {
                    let nudge = min(abs(xDiff), dt * 18.0) * (xDiff > 0 ? 1.0 : -1.0)
                    state.pos.x = sweepX(
                        from: state.pos.x,
                        to: state.pos.x + nudge,
                        atY: state.pos.y,
                        shape: shape,
                        obstacles: state.obstacles
                    )
                    state.pos.y = sweepY(
                        from: state.pos.y,
                        to: targetY,
                        atX: state.pos.x,
                        shape: shape,
                        obstacles: state.obstacles
                    )
                }
            }
        }
    }

    private func sweepX(
        from startX: CGFloat,
        to rawEndX: CGFloat,
        atY y: CGFloat,
        shape: BlockShape,
        obstacles: Set<GridPoint>
    ) -> CGFloat {
        let eps: CGFloat = 0.003
        let maxX = CGFloat(game.level.columns - shape.width)
        var endX = min(max(rawEndX, 0), maxX)
        guard abs(endX - startX) > 0.00001 else { return startX }

        let movingRight = endX > startX
        for offset in shape.offsets {
            let cellY = y + CGFloat(offset.y)
            let minRow = Int(floor(cellY + eps))
            let maxRow = Int(floor(cellY + 1.0 - eps))
            let ox = CGFloat(offset.x)

            for obs in obstacles where obs.y >= minRow && obs.y <= maxRow {
                let obsLeft = CGFloat(obs.x)
                let obsRight = CGFloat(obs.x + 1)
                if movingRight {
                    if startX + ox + 1.0 <= obsLeft + eps && endX + ox + 1.0 > obsLeft {
                        endX = min(endX, obsLeft - ox - 1.0)
                    }
                } else {
                    if startX + ox >= obsRight - eps && endX + ox < obsRight {
                        endX = max(endX, obsRight - ox)
                    }
                }
            }
        }
        return endX
    }

    private func sweepY(
        from startY: CGFloat,
        to rawEndY: CGFloat,
        atX x: CGFloat,
        shape: BlockShape,
        obstacles: Set<GridPoint>
    ) -> CGFloat {
        let eps: CGFloat = 0.003
        let maxY = CGFloat(game.level.rows - shape.height)
        var endY = min(max(rawEndY, 0), maxY)
        guard abs(endY - startY) > 0.00001 else { return startY }

        let movingUp = endY > startY
        for offset in shape.offsets {
            let cellX = x + CGFloat(offset.x)
            let minCol = Int(floor(cellX + eps))
            let maxCol = Int(floor(cellX + 1.0 - eps))
            let oy = CGFloat(offset.y)

            for obs in obstacles where obs.x >= minCol && obs.x <= maxCol {
                let obsBottom = CGFloat(obs.y)
                let obsTop = CGFloat(obs.y + 1)
                if movingUp {
                    if startY + oy + 1.0 <= obsBottom + eps && endY + oy + 1.0 > obsBottom {
                        endY = min(endY, obsBottom - oy - 1.0)
                    }
                } else {
                    if startY + oy >= obsTop - eps && endY + oy < obsTop {
                        endY = max(endY, obsTop - oy)
                    }
                }
            }
        }
        return endY
    }

    private func matchingGateExit(for state: DragState) -> (origin: GridPoint, edge: BoardEdge)? {
        let alignTol: CGFloat = 0.24
        let edgeTol: CGFloat = 0.14
        let nearest = GridPoint(x: Int(round(state.pos.x)), y: Int(round(state.pos.y)))
        guard state.reachable.contains(nearest) else { return nil }

        let dxAlign = abs(state.pos.x - CGFloat(nearest.x))
        let dyAlign = abs(state.pos.y - CGFloat(nearest.y))

        for edge in BoardEdge.allCases {
            guard game.canExit(blockID: state.blockID, at: nearest, via: edge) else { continue }
            switch edge {
            case .top:
                let flushY = CGFloat(game.level.rows - state.block.shape.height)
                if dxAlign <= alignTol && (flushY - state.pos.y) <= edgeTol {
                    return (nearest, .top)
                }
            case .bottom:
                if dxAlign <= alignTol && state.pos.y <= edgeTol {
                    return (nearest, .bottom)
                }
            case .left:
                if dyAlign <= alignTol && state.pos.x <= edgeTol {
                    return (nearest, .left)
                }
            case .right:
                let flushX = CGFloat(game.level.columns - state.block.shape.width)
                if dyAlign <= alignTol && (flushX - state.pos.x) <= edgeTol {
                    return (nearest, .right)
                }
            }
        }
        return nil
    }

    // MARK: - Layout & Rendering

    private func computeLayout() {
        let cols = CGFloat(game.level.columns)
        let rows = CGFloat(game.level.rows)
        let horizontalInset: CGFloat = 22
        let verticalInset: CGFloat = 24

        let availW = max(120, size.width - horizontalInset * 2 - framePadding * 2)
        let availH = max(120, size.height - verticalInset * 2 - framePadding * 2)
        cellSize = floor(min(availW / cols, availH / rows))

        let boardW = cellSize * cols
        let boardH = cellSize * rows
        boardOrigin = CGPoint(
            x: floor((size.width - boardW) / 2),
            y: floor((size.height - boardH) / 2)
        )

        updateExitCropMask(boardWidth: boardW, boardHeight: boardH)
    }

    private func updateExitCropMask(boardWidth: CGFloat, boardHeight: CGFloat) {
        let clipBleed: CGFloat = 3.0
        let maskRect = CGRect(
            x: boardOrigin.x - clipBleed,
            y: boardOrigin.y - clipBleed,
            width: boardWidth + clipBleed * 2,
            height: boardHeight + clipBleed * 2
        )
        let mask = SKShapeNode(rect: maskRect, cornerRadius: max(8, cellSize * 0.18))
        mask.fillColor = .white
        mask.strokeColor = .clear
        exitCropNode.maskNode = mask
    }

    private func gridToScene(_ point: GridPoint) -> CGPoint {
        CGPoint(
            x: boardOrigin.x + CGFloat(point.x) * cellSize,
            y: boardOrigin.y + CGFloat(point.y) * cellSize
        )
    }

    private func sceneToGridFloat(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: (point.x - boardOrigin.x) / cellSize,
            y: (point.y - boardOrigin.y) / cellSize
        )
    }

    private func rebuildAll(animated: Bool) {
        computeLayout()
        drawBoardAndWalls()
        drawGates()
        drawCrates()
        syncBlockNodes(animated: animated, rebuildTextures: true)
        updateLockBadges(animated: false)
    }

    private func drawBoardAndWalls() {
        boardLayer.removeAllChildren()
        let cols = game.level.columns
        let rows = game.level.rows
        let boardW = CGFloat(cols) * cellSize
        let boardH = CGFloat(rows) * cellSize

        // The tray follows the board's outline: the union of every on-board cell grown by the frame padding.
        let trayCorner = min(28, cellSize * 0.42)
        var trayPath = CGPath(rect: .zero, transform: nil)
        var first = true
        for x in 0 ..< cols {
            for y in 0 ..< rows where !game.level.voids.contains(GridPoint(x: x, y: y)) {
                let cell = CGRect(
                    x: boardOrigin.x + CGFloat(x) * cellSize - framePadding,
                    y: boardOrigin.y + CGFloat(y) * cellSize - framePadding,
                    width: cellSize + framePadding * 2,
                    height: cellSize + framePadding * 2
                )
                let piece = CGPath(roundedRect: cell, cornerWidth: trayCorner, cornerHeight: trayCorner, transform: nil)
                trayPath = first ? piece : trayPath.union(piece)
                first = false
            }
        }
        _ = boardW
        _ = boardH

        if !isDark {
            let shadowTray = SKShapeNode(path: trayPath)
            shadowTray.fillColor = UIColor(white: 0.0, alpha: 0.045)
            shadowTray.strokeColor = .clear
            shadowTray.position = CGPoint(x: 0, y: -3)
            shadowTray.zPosition = -1
            boardLayer.addChild(shadowTray)
        }

        let tray = SKShapeNode(path: trayPath)
        tray.fillColor = palette.trayFill
        tray.strokeColor = palette.trayBorder
        tray.lineWidth = 1.0
        boardLayer.addChild(tray)

        let tileInset = max(2.5, cellSize * 0.07)
        let tileCorner = max(6, cellSize * 0.18)
        for x in 0 ..< cols {
            for y in 0 ..< rows {
                let p = GridPoint(x: x, y: y)
                let rect = CGRect(
                    x: boardOrigin.x + CGFloat(x) * cellSize + tileInset,
                    y: boardOrigin.y + CGFloat(y) * cellSize + tileInset,
                    width: cellSize - tileInset * 2,
                    height: cellSize - tileInset * 2
                )
                if game.level.voids.contains(p) {
                    continue
                }
                if let cellColor = game.level.colorCells[p] {
                    let slot = SKShapeNode(rect: rect, cornerRadius: tileCorner)
                    slot.fillColor = palette.fill(for: cellColor).withAlphaComponent(isDark ? 0.22 : 0.16)
                    slot.strokeColor = palette.fill(for: cellColor).withAlphaComponent(0.85)
                    slot.lineWidth = max(2, cellSize * 0.05)
                    slot.zPosition = 1
                    boardLayer.addChild(slot)
                } else if game.level.walls.contains(p) {
                    let wallNode = SKShapeNode(rect: rect, cornerRadius: tileCorner)
                    wallNode.fillColor = palette.wallFill
                    wallNode.strokeColor = .clear
                    wallNode.zPosition = 1
                    boardLayer.addChild(wallNode)

                    let dotSize = max(4, cellSize * 0.13)
                    let dot = SKShapeNode(circleOfRadius: dotSize / 2)
                    dot.fillColor = palette.wallDot
                    dot.strokeColor = .clear
                    dot.position = CGPoint(x: rect.midX, y: rect.midY)
                    dot.zPosition = 2
                    boardLayer.addChild(dot)
                } else {
                    let slot = SKShapeNode(rect: rect, cornerRadius: tileCorner)
                    slot.fillColor = palette.cellTile
                    slot.strokeColor = .clear
                    boardLayer.addChild(slot)
                }
            }
        }
    }

    private func drawGates() {
        gatesLayer.removeAllChildren()
        gateNodes.removeAll()

        let boardW = CGFloat(game.level.columns) * cellSize
        let boardH = CGFloat(game.level.rows) * cellSize
        let inset: CGFloat = max(3, cellSize * 0.08)
        let flushGap: CGFloat = 2.0

        for gate in game.level.gates {
            let rect: CGRect
            switch gate.edge {
            case .top:
                rect = CGRect(
                    x: boardOrigin.x + CGFloat(gate.start) * cellSize + inset,
                    y: boardOrigin.y + boardH + flushGap,
                    width: CGFloat(gate.length) * cellSize - inset * 2,
                    height: gateThickness
                )
            case .bottom:
                rect = CGRect(
                    x: boardOrigin.x + CGFloat(gate.start) * cellSize + inset,
                    y: boardOrigin.y - flushGap - gateThickness,
                    width: CGFloat(gate.length) * cellSize - inset * 2,
                    height: gateThickness
                )
            case .left:
                rect = CGRect(
                    x: boardOrigin.x - flushGap - gateThickness,
                    y: boardOrigin.y + CGFloat(gate.start) * cellSize + inset,
                    width: gateThickness,
                    height: CGFloat(gate.length) * cellSize - inset * 2
                )
            case .right:
                rect = CGRect(
                    x: boardOrigin.x + boardW + flushGap,
                    y: boardOrigin.y + CGFloat(gate.start) * cellSize + inset,
                    width: gateThickness,
                    height: CGFloat(gate.length) * cellSize - inset * 2
                )
            }

            let center = CGPoint(x: rect.midX, y: rect.midY)
            let localRect = CGRect(
                x: -rect.width / 2,
                y: -rect.height / 2,
                width: rect.width,
                height: rect.height
            )
            let node = SKShapeNode(rect: localRect, cornerRadius: gateThickness / 2)
            node.position = center
            let isFrozen = game.remainingLocks(for: gate) > 0
            node.fillColor = isFrozen ? palette.frozenFill(for: gate.color) : palette.fill(for: gate.color)
            node.strokeColor = .clear
            let isCleared = !game.remainingColors.contains(gate.color)
            node.alpha = isCleared ? 0.0 : 0.96
            if isCleared {
                node.setScale(0.15)
            }
            gatesLayer.addChild(node)

            var counter: SKNode?
            if gate.unlockAfter > 0 {
                let badge = makeCounterBadge(value: game.remainingLocks(for: gate), diameter: max(20, cellSize * 0.46))
                let outward = gate.edge.outwardDirection
                let offset = gateThickness / 2 + max(12, cellSize * 0.3)
                badge.position = CGPoint(
                    x: center.x + CGFloat(outward.dx) * offset,
                    y: center.y + CGFloat(outward.dy) * offset
                )
                badge.alpha = isFrozen ? 1 : 0
                gatesLayer.addChild(badge)
                counter = badge
            }
            gateNodes.append(GateEntry(gate: gate, node: node, isHidden: isCleared, counter: counter, isFrozen: isFrozen))
        }
    }

    /// A small round counter (frozen gates and crates).
    private func makeCounterBadge(value: Int, diameter: CGFloat) -> SKNode {
        let badge = SKNode()
        let bg = SKShapeNode(circleOfRadius: diameter / 2)
        bg.fillColor = isDark ? UIColor(white: 0.16, alpha: 0.96) : UIColor(white: 1.0, alpha: 0.96)
        bg.strokeColor = palette.crateBorder
        bg.lineWidth = 1
        badge.addChild(bg)
        let label = SKLabelNode(text: "\(value)")
        label.name = "counterText"
        label.fontName = "SFProRounded-Bold"
        label.fontSize = diameter * 0.52
        label.fontColor = palette.counterText
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        badge.addChild(label)
        return badge
    }

    private func setCounter(_ badge: SKNode, to value: Int, animated: Bool) {
        guard let label = badge.childNode(withName: "counterText") as? SKLabelNode else { return }
        let text = "\(value)"
        guard label.text != text else { return }
        label.text = text
        if animated {
            badge.run(SKAction.sequence([
                SKAction.scale(to: 1.18, duration: 0.08),
                SKAction.scale(to: 1.0, duration: 0.10),
            ]))
        }
    }

    // MARK: - Crates

    private func drawCrates() {
        cratesLayer.removeAllChildren()
        crateNodes.removeAll()
        let inset = max(2.5, cellSize * 0.07)
        let corner = max(8, cellSize * 0.22)
        for crate in game.level.crates {
            let rect = CGRect(
                x: boardOrigin.x + CGFloat(crate.origin.x) * cellSize + inset,
                y: boardOrigin.y + CGFloat(crate.origin.y) * cellSize + inset,
                width: CGFloat(crate.width) * cellSize - inset * 2,
                height: CGFloat(crate.height) * cellSize - inset * 2
            )
            let container = SKNode()
            container.position = CGPoint(x: rect.midX, y: rect.midY)
            let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)

            let body = SKShapeNode(rect: local, cornerRadius: corner)
            body.fillColor = palette.crateFill
            body.strokeColor = palette.crateBorder
            body.lineWidth = 1
            container.addChild(body)

            // Diagonal slats, clipped to the crate.
            let crop = SKCropNode()
            let mask = SKShapeNode(rect: local.insetBy(dx: 3, dy: 3), cornerRadius: corner - 2)
            mask.fillColor = .white
            mask.strokeColor = .clear
            crop.maskNode = mask
            let slats = CGMutablePath()
            let step = max(10, cellSize * 0.32)
            var x = local.minX - local.height
            while x < local.maxX {
                slats.move(to: CGPoint(x: x, y: local.minY))
                slats.addLine(to: CGPoint(x: x + local.height, y: local.maxY))
                x += step
            }
            let slatNode = SKShapeNode(path: slats)
            slatNode.strokeColor = palette.crateStripe
            slatNode.lineWidth = max(2, cellSize * 0.07)
            crop.addChild(slatNode)
            container.addChild(crop)

            let badge = makeCounterBadge(value: game.remainingLocks(for: crate), diameter: max(26, cellSize * 0.62))
            badge.name = "crateCounter"
            badge.zPosition = 2
            container.addChild(badge)

            let open = crate.isOpen(clearedCount: game.clearedCount)
            container.alpha = open ? 0 : 1
            cratesLayer.addChild(container)
            crateNodes[crate.id] = container
        }
    }

    private func updateCrates(animated: Bool) {
        for crate in game.level.crates {
            guard let node = crateNodes[crate.id] else { continue }
            let open = crate.isOpen(clearedCount: game.clearedCount)
            if let badge = node.childNode(withName: "crateCounter") {
                setCounter(badge, to: game.remainingLocks(for: crate), animated: animated && !open)
            }
            let isShown = node.alpha > 0.5
            if open && isShown {
                node.removeAllActions()
                if animated {
                    let pop = SKAction.group([
                        SKAction.scale(to: 1.06, duration: 0.18),
                        SKAction.fadeOut(withDuration: 0.22),
                    ])
                    pop.timingMode = .easeOut
                    node.run(pop)
                } else {
                    node.alpha = 0
                }
            } else if !open && !isShown {
                node.removeAllActions()
                node.setScale(1)
                if animated {
                    node.run(SKAction.fadeIn(withDuration: 0.18))
                } else {
                    node.alpha = 1
                }
            }
        }
    }

    private func updateGateVisibility(
        animated: Bool,
        delayedColor: BlockColor? = nil,
        delay: Double = 0
    ) {
        let activeColors = game.remainingColors
        for i in gateNodes.indices {
            let frozen = game.remainingLocks(for: gateNodes[i].gate) > 0
            if let counter = gateNodes[i].counter {
                setCounter(counter, to: game.remainingLocks(for: gateNodes[i].gate), animated: animated)
                counter.removeAction(forKey: "fade")
                counter.run(SKAction.fadeAlpha(to: frozen ? 1 : 0, duration: animated ? 0.2 : 0), withKey: "fade")
            }
            if frozen != gateNodes[i].isFrozen {
                gateNodes[i].isFrozen = frozen
                let target = frozen ? palette.frozenFill(for: gateNodes[i].gate.color) : palette.fill(for: gateNodes[i].gate.color)
                gateNodes[i].node.fillColor = target
                if animated && !frozen {
                    gateNodes[i].node.run(SKAction.sequence([
                        SKAction.scale(to: 1.25, duration: 0.10),
                        SKAction.scale(to: 1.0, duration: 0.16),
                    ]))
                }
            }
            let color = gateNodes[i].gate.color
            let shouldHide = !activeColors.contains(color)
            guard shouldHide != gateNodes[i].isHidden else { continue }
            gateNodes[i].isHidden = shouldHide

            let node = gateNodes[i].node
            if shouldHide {
                let waitTime = (color == delayedColor) ? delay : 0
                if animated {
                    let shrink = SKAction.group([
                        SKAction.scale(to: 0.12, duration: 0.22),
                        SKAction.fadeOut(withDuration: 0.20),
                    ])
                    shrink.timingMode = .easeIn
                    if waitTime > 0 {
                        node.run(SKAction.sequence([SKAction.wait(forDuration: waitTime), shrink]))
                    } else {
                        node.removeAllActions()
                        node.run(shrink)
                    }
                } else {
                    node.removeAllActions()
                    node.setScale(0.12)
                    node.alpha = 0
                }
            } else {
                node.removeAllActions()
                if animated {
                    let popIn = SKAction.group([
                        SKAction.scale(to: 1.0, duration: 0.20),
                        SKAction.fadeAlpha(to: 0.96, duration: 0.18),
                    ])
                    popIn.timingMode = .easeOut
                    node.run(popIn)
                } else {
                    node.setScale(1.0)
                    node.alpha = 0.96
                }
            }
        }
    }

    private func syncBlockNodes(animated: Bool, rebuildTextures: Bool = false) {
        if rebuildTextures {
            blocksLayer.removeAllChildren()
            blockNodes.removeAll()
        }

        let activeIDs = Set(game.blocks.map(\.id))
        for (id, node) in blockNodes where !activeIDs.contains(id) {
            node.removeFromParent()
            blockNodes.removeValue(forKey: id)
        }

        for block in game.blocks {
            let targetPos = gridToScene(block.origin)
            if let existing = blockNodes[block.id] {
                existing.removeAllActions()
                existing.zPosition = 5
                existing.setScale(1.0)
                if animated {
                    let move = SKAction.move(to: targetPos, duration: 0.16)
                    move.timingMode = .easeOut
                    existing.run(move)
                } else {
                    existing.position = targetPos
                }
            } else {
                let node = makeBlockNode(for: block)
                node.position = targetPos
                blocksLayer.addChild(node)
                blockNodes[block.id] = node

                if animated {
                    node.alpha = 0
                    node.setScale(0.92)
                    let appear = SKAction.group([
                        SKAction.fadeIn(withDuration: 0.18),
                        SKAction.scale(to: 1.0, duration: 0.18),
                    ])
                    appear.timingMode = .easeOut
                    node.run(appear)
                }
            }
        }
    }

    private func makeBlockNode(for block: Block) -> SKNode {
        let container = SKNode()
        container.name = "block_\(block.id)"
        container.zPosition = 5

        let w = CGFloat(block.shape.width) * cellSize
        let h = CGFloat(block.shape.height) * cellSize
        let center = CGPoint(x: w * 0.5, y: h * 0.5)

        let shadowTexture = renderBlockTexture(block: block, isShadow: true)
        let shadowSprite = SKSpriteNode(texture: shadowTexture)
        shadowSprite.name = "shadow"
        shadowSprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        shadowSprite.position = CGPoint(x: center.x, y: center.y - 3)
        shadowSprite.size = CGSize(width: w, height: h)
        shadowSprite.zPosition = 0
        container.addChild(shadowSprite)

        let bodyTexture = renderBlockTexture(block: block, isShadow: false)
        let bodySprite = SKSpriteNode(texture: bodyTexture)
        bodySprite.name = "body"
        bodySprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        bodySprite.position = center
        bodySprite.size = CGSize(width: w, height: h)
        bodySprite.zPosition = 1
        container.addChild(bodySprite)

        if block.lockCount > 0 {
            let badge = makeLockBadge(for: block)
            container.addChild(badge)
        }

        return container
    }

    private func makeLockBadge(for block: Block) -> SKNode {
        // Place the countdown pill over the block's visual anchor cell (the cell closest to the bounding center).
        let cx = CGFloat(block.shape.width - 1) * 0.5
        let cy = CGFloat(block.shape.height - 1) * 0.5
        let anchorCell = block.shape.offsets.min { a, b in
            hypot(CGFloat(a.x) - cx, CGFloat(a.y) - cy) < hypot(CGFloat(b.x) - cx, CGFloat(b.y) - cy)
        } ?? block.shape.offsets[0]

        let badgePos = CGPoint(
            x: (CGFloat(anchorCell.x) + 0.5) * cellSize,
            y: (CGFloat(anchorCell.y) + 0.5) * cellSize + 1.5
        )
        let pillSize = max(24.0, cellSize * 0.54)

        let badge = SKNode()
        badge.name = "lockBadge"
        badge.position = badgePos
        badge.zPosition = 3

        let bg = SKShapeNode(
            rectOf: CGSize(width: pillSize, height: pillSize),
            cornerRadius: pillSize * 0.34
        )
        bg.fillColor = UIColor(white: isDark ? 0.08 : 0.05, alpha: 0.42)
        bg.strokeColor = UIColor(white: 1.0, alpha: 0.55)
        bg.lineWidth = 1.5
        badge.addChild(bg)

        let label = SKLabelNode(text: "\(game.remainingLocks(for: block))")
        label.name = "lockText"
        label.fontName = "SFProRounded-Bold"
        label.fontSize = max(14, cellSize * 0.32)
        label.fontColor = .white
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        badge.addChild(label)

        return badge
    }

    private func updateLockBadges(animated: Bool) {
        for block in game.blocks {
            guard let node = blockNodes[block.id] else { continue }
            let remaining = game.remainingLocks(for: block)
            let existingBadge = node.childNode(withName: "lockBadge")

            if remaining > 0 {
                let badge = existingBadge ?? {
                    let created = makeLockBadge(for: block)
                    node.addChild(created)
                    return created
                }()
                badge.removeAllActions()
                badge.alpha = 1.0
                if let label = badge.childNode(withName: "lockText") as? SKLabelNode {
                    let nextText = "\(remaining)"
                    if label.text != nextText {
                        label.text = nextText
                        if animated {
                            badge.run(SKAction.sequence([
                                SKAction.scale(to: 1.18, duration: 0.08),
                                SKAction.scale(to: 1.0, duration: 0.10),
                            ]))
                        }
                    }
                }
            } else if let badge = existingBadge {
                if animated {
                    let popOff = SKAction.group([
                        SKAction.scale(to: 1.35, duration: 0.16),
                        SKAction.fadeOut(withDuration: 0.16),
                    ])
                    popOff.timingMode = .easeOut
                    badge.run(popOff) { badge.removeFromParent() }
                } else {
                    badge.removeFromParent()
                }
            }
        }
    }

    private func renderBlockTexture(block: Block, isShadow: Bool) -> SKTexture {
        let tile = cellSize
        let currentPalette = palette
        let dark = isDark
        let width = CGFloat(block.shape.width) * tile
        let height = CGFloat(block.shape.height) * tile
        let pad = max(2.5, tile * 0.065)
        let corner = max(7, tile * 0.21)
        let cellSet = Set(block.shape.offsets)

        let format = UIGraphicsImageRendererFormat()
        format.scale = view?.window?.windowScene?.screen.scale ?? 3.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext

            func cellRect(for offset: GridPoint) -> CGRect {
                let x = CGFloat(offset.x) * tile + pad
                let flippedY = CGFloat(block.shape.height - 1 - offset.y) * tile + pad
                return CGRect(
                    x: x,
                    y: flippedY,
                    width: tile - pad * 2,
                    height: tile - pad * 2
                )
            }

            func unifiedPath(inset extraInset: CGFloat = 0, yOffset: CGFloat = 0) -> CGMutablePath {
                let path = CGMutablePath()
                for offset in block.shape.offsets {
                    let rect = cellRect(for: offset)
                        .insetBy(dx: extraInset, dy: extraInset)
                        .offsetBy(dx: 0, dy: yOffset)
                    let r = max(3, corner - extraInset)
                    path.addRoundedRect(in: rect, cornerWidth: r, cornerHeight: r)

                    let right = GridPoint(x: offset.x + 1, y: offset.y)
                    if cellSet.contains(right) {
                        let rRect = cellRect(for: right)
                            .insetBy(dx: extraInset, dy: extraInset)
                            .offsetBy(dx: 0, dy: yOffset)
                        let bridge = CGRect(
                            x: rect.midX,
                            y: rect.minY,
                            width: rRect.midX - rect.midX,
                            height: rect.height
                        )
                        path.addRect(bridge)
                    }

                    let up = GridPoint(x: offset.x, y: offset.y + 1)
                    if cellSet.contains(up) {
                        let uRect = cellRect(for: up)
                            .insetBy(dx: extraInset, dy: extraInset)
                            .offsetBy(dx: 0, dy: yOffset)
                        let bridge = CGRect(
                            x: rect.minX,
                            y: uRect.midY,
                            width: rect.width,
                            height: rect.midY - uRect.midY
                        )
                        path.addRect(bridge)
                    }

                    let upRight = GridPoint(x: offset.x + 1, y: offset.y + 1)
                    if cellSet.contains(right) && cellSet.contains(up) && cellSet.contains(upRight) {
                        let uRect = cellRect(for: up).insetBy(dx: extraInset, dy: extraInset).offsetBy(dx: 0, dy: yOffset)
                        let rRect = cellRect(for: right).insetBy(dx: extraInset, dy: extraInset).offsetBy(dx: 0, dy: yOffset)
                        let center = CGRect(
                            x: rect.midX,
                            y: uRect.midY,
                            width: rRect.midX - rect.midX,
                            height: rect.midY - uRect.midY
                        )
                        path.addRect(center)
                    }
                }
                return path
            }

            if isShadow {
                currentPalette.shadowColor.setFill()
                cg.addPath(unifiedPath(inset: 1.5, yOffset: 1.0))
                cg.fillPath()
                return
            }

            let lipHeight = max(3.0, tile * 0.068)
            currentPalette.rimShade(for: block.color).setFill()
            cg.addPath(unifiedPath(inset: 0, yOffset: 0))
            cg.fillPath()

            cg.saveGState()
            let bodyPath = unifiedPath(inset: 0.6, yOffset: -lipHeight)
            cg.addPath(bodyPath)
            cg.clip()

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let topCol = currentPalette.topLight(for: block.color).cgColor
            let botCol = currentPalette.fill(for: block.color).cgColor
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [topCol, botCol] as CFArray,
                locations: [0.0, 1.0]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: width * 0.5, y: 0),
                    end: CGPoint(x: width * 0.5, y: height),
                    options: []
                )
            }

            let plateauInset = max(4.0, tile * 0.095)
            UIColor(white: 1.0, alpha: dark ? 0.08 : 0.11).setFill()
            cg.addPath(unifiedPath(inset: plateauInset, yOffset: -lipHeight))
            cg.fillPath()

            // Tactile per-cell dimples OR crisp axis-rail arrows for axis-locked blocks
            if block.axisLock == .none {
                let dimpleSize = max(10.0, tile * 0.28)
                let dimpleRadius = dimpleSize * 0.30
                for offset in block.shape.offsets {
                    let r = cellRect(for: offset).offsetBy(dx: 0, dy: -lipHeight)
                    let dRect = CGRect(
                        x: r.midX - dimpleSize * 0.5,
                        y: r.midY - dimpleSize * 0.5,
                        width: dimpleSize,
                        height: dimpleSize
                    )
                    UIColor(white: 0.0, alpha: dark ? 0.12 : 0.075).setFill()
                    UIBezierPath(roundedRect: dRect, cornerRadius: dimpleRadius).fill()

                    UIColor(white: 1.0, alpha: dark ? 0.11 : 0.16).setFill()
                    UIBezierPath(roundedRect: dRect.offsetBy(dx: 0, dy: 1.0).insetBy(dx: 0.5, dy: 0.5), cornerRadius: dimpleRadius).fill()
                }
            } else {
                // Draw crisp minimalist opposing arrows showing the allowed slide axis.
                let cx = CGFloat(block.shape.width - 1) * 0.5
                let cy = CGFloat(block.shape.height - 1) * 0.5
                let anchor = block.shape.offsets.min { a, b in
                    hypot(CGFloat(a.x) - cx, CGFloat(a.y) - cy) < hypot(CGFloat(b.x) - cx, CGFloat(b.y) - cy)
                } ?? block.shape.offsets[0]
                let r = cellRect(for: anchor).offsetBy(dx: 0, dy: -lipHeight)
                let arm = tile * 0.15
                let spread = tile * 0.16

                cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.86).cgColor)
                cg.setLineWidth(max(2.2, tile * 0.052))
                cg.setLineCap(.round)
                cg.setLineJoin(.round)

                if block.axisLock == .horizontal {
                    // Left chevron
                    cg.move(to: CGPoint(x: r.midX - spread + arm * 0.5, y: r.midY - arm * 0.65))
                    cg.addLine(to: CGPoint(x: r.midX - spread - arm * 0.25, y: r.midY))
                    cg.addLine(to: CGPoint(x: r.midX - spread + arm * 0.5, y: r.midY + arm * 0.65))
                    // Right chevron
                    cg.move(to: CGPoint(x: r.midX + spread - arm * 0.5, y: r.midY - arm * 0.65))
                    cg.addLine(to: CGPoint(x: r.midX + spread + arm * 0.25, y: r.midY))
                    cg.addLine(to: CGPoint(x: r.midX + spread - arm * 0.5, y: r.midY + arm * 0.65))
                    cg.strokePath()
                } else {
                    // Up chevron (smaller y in CoreGraphics)
                    cg.move(to: CGPoint(x: r.midX - arm * 0.65, y: r.midY - spread + arm * 0.5))
                    cg.addLine(to: CGPoint(x: r.midX, y: r.midY - spread - arm * 0.25))
                    cg.addLine(to: CGPoint(x: r.midX + arm * 0.65, y: r.midY - spread + arm * 0.5))
                    // Down chevron
                    cg.move(to: CGPoint(x: r.midX - arm * 0.65, y: r.midY + spread - arm * 0.5))
                    cg.addLine(to: CGPoint(x: r.midX, y: r.midY + spread + arm * 0.25))
                    cg.addLine(to: CGPoint(x: r.midX + arm * 0.65, y: r.midY + spread - arm * 0.5))
                    cg.strokePath()
                }
            }

            UIColor(white: 1.0, alpha: dark ? 0.24 : 0.36).setFill()
            for offset in block.shape.offsets {
                let up = GridPoint(x: offset.x, y: offset.y + 1)
                if !cellSet.contains(up) {
                    let r = cellRect(for: offset).offsetBy(dx: 0, dy: -lipHeight)
                    let sheen = CGRect(
                        x: r.minX + corner * 0.42,
                        y: r.minY + 1.5,
                        width: max(4, r.width - corner * 0.84),
                        height: 2.2
                    )
                    UIBezierPath(roundedRect: sheen, cornerRadius: 1.1).fill()
                }
            }
            cg.restoreGState()
        }

        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }

    // MARK: - Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !game.isWon, let touch = touches.first else { return }
        let location = touch.location(in: self)

        let gridFloat = sceneToGridFloat(location)
        let cell = GridPoint(x: Int(floor(gridFloat.x)), y: Int(floor(gridFloat.y)))

        guard let block = game.block(at: cell), let node = blockNodes[block.id] else {
            return
        }

        // If locked by countdown, give a tactile shiver so the player immediately feels it's frozen.
        if game.isLocked(blockID: block.id) {
            Haptics.shared.drop()
            let base = gridToScene(block.origin)
            node.removeAllActions()
            node.position = base
            node.run(SKAction.sequence([
                SKAction.moveTo(x: base.x - 3.5, duration: 0.04),
                SKAction.moveTo(x: base.x + 3.5, duration: 0.05),
                SKAction.moveTo(x: base.x - 2.0, duration: 0.04),
                SKAction.moveTo(x: base.x, duration: 0.04),
            ]))
            return
        }

        let startPos = CGPoint(x: CGFloat(block.origin.x), y: CGFloat(block.origin.y))
        let offset = CGPoint(x: location.x - node.position.x, y: location.y - node.position.y)

        drag = DragState(
            blockID: block.id,
            block: block,
            startOrigin: block.origin,
            touchOffset: offset,
            obstacles: game.obstacleCells(excludingBlockID: block.id),
            reachable: game.reachableOrigins(for: block.id),
            pos: startPos,
            target: startPos,
            lastHapticCell: block.origin
        )

        Haptics.shared.prepare()
        Haptics.shared.pickup()

        node.removeAllActions()
        node.zPosition = 20
        let centerY = CGFloat(block.shape.height) * cellSize * 0.5
        if let body = node.childNode(withName: "body") {
            let lift = SKAction.group([
                SKAction.scale(to: 1.03, duration: 0.08),
                SKAction.moveTo(y: centerY + 2, duration: 0.08),
            ])
            lift.timingMode = .easeOut
            body.run(lift)
        }
        if let shadow = node.childNode(withName: "shadow") {
            let drop = SKAction.group([
                SKAction.scale(to: 1.04, duration: 0.08),
                SKAction.moveTo(y: centerY - 6, duration: 0.08),
            ])
            drop.timingMode = .easeOut
            shadow.run(drop)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var state = drag, let touch = touches.first else { return }
        let location = touch.location(in: self)
        let desiredNodePos = CGPoint(
            x: location.x - state.touchOffset.x,
            y: location.y - state.touchOffset.y
        )
        state.target = sceneToGridFloat(desiredNodePos)
        drag = state
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishDrag()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishDrag()
    }

    private func finishDrag() {
        guard let state = drag else { return }
        drag = nil

        let endOrigin = nearestReachableOrigin(to: state.pos, reachable: state.reachable)
            ?? state.startOrigin

        if let exitEdge = game.exitEdge(for: state.blockID, at: endOrigin) {
            triggerGateDisintegration(block: state.block, at: endOrigin, via: exitEdge)
            return
        }

        if endOrigin != state.startOrigin {
            game.commitMove(blockID: state.blockID, to: endOrigin)
            emitHUD()
        }
        Haptics.shared.drop()

        if let node = blockNodes[state.blockID] {
            let target = gridToScene(endOrigin)
            let snap = SKAction.move(to: target, duration: 0.11)
            snap.timingMode = .easeOut
            node.run(snap) {
                node.zPosition = 5
            }
            let centerY = CGFloat(state.block.shape.height) * cellSize * 0.5
            if let body = node.childNode(withName: "body") {
                let settle = SKAction.group([
                    SKAction.scale(to: 1.0, duration: 0.11),
                    SKAction.moveTo(y: centerY, duration: 0.11),
                ])
                settle.timingMode = .easeOut
                body.run(settle)
            }
            if let shadow = node.childNode(withName: "shadow") {
                let settle = SKAction.group([
                    SKAction.scale(to: 1.0, duration: 0.11),
                    SKAction.moveTo(y: centerY - 3, duration: 0.11),
                ])
                settle.timingMode = .easeOut
                shadow.run(settle)
            }
        }
    }

    private func nearestReachableOrigin(to pos: CGPoint, reachable: Set<GridPoint>) -> GridPoint? {
        reachable.min { a, b in
            let da = hypot(CGFloat(a.x) - pos.x, CGFloat(a.y) - pos.y)
            let db = hypot(CGFloat(b.x) - pos.x, CGFloat(b.y) - pos.y)
            return da < db
        }
    }

    private func cancelActiveDrag() {
        if let state = drag, let node = blockNodes[state.blockID] {
            node.removeAllActions()
            node.position = gridToScene(state.startOrigin)
            node.zPosition = 5
            let centerY = CGFloat(state.block.shape.height) * cellSize * 0.5
            if let body = node.childNode(withName: "body") {
                body.removeAllActions()
                body.setScale(1.0)
                body.position.y = centerY
            }
            if let shadow = node.childNode(withName: "shadow") {
                shadow.removeAllActions()
                shadow.setScale(1.0)
                shadow.position.y = centerY - 3
            }
        }
        drag = nil
    }

    // MARK: - Gate Disintegration

    private func triggerGateDisintegration(block: Block, at origin: GridPoint, via edge: BoardEdge) {
        drag = nil

        guard game.commitMove(blockID: block.id, to: origin, exitVia: edge) else { return }

        let depthCells = edge.isHorizontal ? block.shape.height : block.shape.width
        let duration = 0.17 + 0.065 * Double(depthCells)

        Haptics.shared.disintegrate(duration: duration)
        SoundEngine.shared.playDisintegrate(comboIndex: game.clearedCount, duration: duration)
        pulseGate(matching: block.color, on: edge, duration: duration)
        updateGateVisibility(animated: true, delayedColor: block.color, delay: duration * 0.78)
        updateLockBadges(animated: true)

        if let node = blockNodes.removeValue(forKey: block.id) {
            let currentPos = node.position
            node.removeFromParent()
            node.removeAllActions()
            node.position = currentPos
            node.zPosition = 1
            exitCropNode.addChild(node)

            let centerY = CGFloat(block.shape.height) * cellSize * 0.5
            if let body = node.childNode(withName: "body") {
                body.removeAllActions()
                body.run(SKAction.group([
                    SKAction.scale(to: 1.0, duration: 0.06),
                    SKAction.moveTo(y: centerY, duration: 0.06),
                ]))
            }
            if let shadow = node.childNode(withName: "shadow") {
                shadow.removeAllActions()
                shadow.run(SKAction.fadeOut(withDuration: 0.08))
            }

            let alignedPos = gridToScene(origin)
            let travelDist = CGFloat(depthCells) * cellSize + 8.0
            let dir = edge.outwardDirection
            let finalPos = CGPoint(
                x: alignedPos.x + CGFloat(dir.dx) * travelDist,
                y: alignedPos.y + CGFloat(dir.dy) * travelDist
            )

            let alignAndFeed = SKAction.move(to: finalPos, duration: duration)
            alignAndFeed.timingMode = .easeIn
            node.run(alignAndFeed) {
                node.removeFromParent()
            }

            spawnDisintegrationStream(for: block, at: origin, edge: edge, duration: duration)
        }

        // A crate may have opened: show its blocks.
        updateCrates(animated: true)
        if game.blocks.contains(where: { blockNodes[$0.id] == nil }) {
            syncBlockNodes(animated: true)
            updateLockBadges(animated: false)
        }

        if game.isWon {
            emitHUD(suppressWin: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + duration * 0.92) { [weak self] in
                guard let self, self.game.isWon else { return }
                Haptics.shared.win()
                SoundEngine.shared.playWin()
                self.emitHUD()
            }
        } else {
            emitHUD()
        }
    }

    private func pulseGate(matching color: BlockColor, on edge: BoardEdge, duration: Double) {
        for entry in gateNodes where !entry.isHidden && entry.gate.edge == edge && entry.gate.color == color {
            let scaleX: CGFloat = edge.isHorizontal ? 1.04 : 1.38
            let scaleY: CGFloat = edge.isHorizontal ? 1.38 : 1.04
            let expand = SKAction.scaleX(to: scaleX, y: scaleY, duration: 0.07)
            expand.timingMode = .easeOut
            let hold = SKAction.wait(forDuration: max(0.05, duration - 0.15))
            let restore = SKAction.scaleX(to: 1.0, y: 1.0, duration: 0.14)
            restore.timingMode = .easeOut
            entry.node.run(SKAction.sequence([expand, hold, restore]))
        }
    }

    private func spawnDisintegrationStream(
        for block: Block,
        at origin: GridPoint,
        edge: BoardEdge,
        duration: Double
    ) {
        let baseColor = palette.fill(for: block.color)
        let shadeColor = palette.rimShade(for: block.color)
        let lightColor = UIColor(white: 1.0, alpha: isDark ? 0.65 : 0.75)

        let base = gridToScene(origin)
        let spanStart: CGFloat
        let spanLength: CGFloat
        let gateLineCoord: CGFloat

        switch edge {
        case .top:
            spanStart = base.x + 6
            spanLength = max(12, CGFloat(block.shape.width) * cellSize - 12)
            gateLineCoord = boardOrigin.y + CGFloat(game.level.rows) * cellSize + 4
        case .bottom:
            spanStart = base.x + 6
            spanLength = max(12, CGFloat(block.shape.width) * cellSize - 12)
            gateLineCoord = boardOrigin.y - 4
        case .left:
            spanStart = base.y + 6
            spanLength = max(12, CGFloat(block.shape.height) * cellSize - 12)
            gateLineCoord = boardOrigin.x - 4
        case .right:
            spanStart = base.y + 6
            spanLength = max(12, CGFloat(block.shape.height) * cellSize - 12)
            gateLineCoord = boardOrigin.x + CGFloat(game.level.columns) * cellSize + 4
        }

        let dir = edge.outwardDirection
        let waves = max(5, Int(duration / 0.032))
        let shardsPerWave = max(4, Int(ceil(spanLength / 22.0)))

        for w in 0 ..< waves {
            let delay = (Double(w) / Double(waves)) * (duration * 0.88)
            let emitWave = SKAction.sequence([
                SKAction.wait(forDuration: delay),
                SKAction.run { [weak self] in
                    guard let self else { return }
                    for _ in 0 ..< shardsPerWave {
                        let along = spanStart + CGFloat.random(in: 0 ... spanLength)
                        let jitter = CGFloat.random(in: -3.5 ... 3.5)
                        let spawnPos: CGPoint
                        if edge.isHorizontal {
                            spawnPos = CGPoint(x: along, y: gateLineCoord + jitter)
                        } else {
                            spawnPos = CGPoint(x: gateLineCoord + jitter, y: along)
                        }

                        let shardSize = CGFloat.random(in: 4.5 ... 9.5)
                        let shard = SKShapeNode(
                            rectOf: CGSize(width: shardSize, height: shardSize),
                            cornerRadius: shardSize * 0.28
                        )
                        let roll = Int.random(in: 0 ..< 10)
                        shard.fillColor = roll == 0 ? lightColor : (roll < 4 ? shadeColor : baseColor)
                        shard.strokeColor = .clear
                        shard.position = spawnPos
                        shard.zRotation = CGFloat.random(in: 0 ... .pi)
                        shard.alpha = 0.96
                        self.fxLayer.addChild(shard)

                        let outward = CGFloat.random(in: 14 ... 52)
                        let lateral = CGFloat.random(in: -18 ... 18)
                        let dx = dir.dx != 0 ? CGFloat(dir.dx) * outward : lateral
                        let dy = dir.dy != 0 ? CGFloat(dir.dy) * outward : lateral
                        let life = Double.random(in: 0.22 ... 0.38)
                        let spin = CGFloat.random(in: -2.4 ... 2.4)

                        let fly = SKAction.group([
                            SKAction.moveBy(x: dx, y: dy, duration: life),
                            SKAction.rotate(byAngle: spin, duration: life),
                            SKAction.scale(to: 0.12, duration: life),
                            SKAction.sequence([
                                SKAction.wait(forDuration: life * 0.35),
                                SKAction.fadeOut(withDuration: life * 0.65),
                            ]),
                        ])
                        fly.timingMode = .easeOut
                        shard.run(fly) { shard.removeFromParent() }
                    }
                },
            ])
            fxLayer.run(emitWave)
        }
    }

    private func emitHUD(suppressWin: Bool = false) {
        onHUDChange?(
            ShiftHUDState(
                moves: game.moves,
                clearedBlocks: game.clearedCount,
                totalBlocks: game.totalBlocks,
                canUndo: game.canUndo,
                isWon: suppressWin ? false : game.isWon
            )
        )
    }
}
