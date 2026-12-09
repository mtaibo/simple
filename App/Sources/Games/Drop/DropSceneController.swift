import DropEngine
import os
import SceneKit
import UIKit

struct DropFloatingPopup: Sendable {
    let text: String
    let isPenalty: Bool
    let offsetX: CGFloat
    let offsetY: CGFloat
}

struct DropHUDState: Equatable, Sendable {
    let remainingByTarget: [Int: Int]
    let sizeLevel: Int
    let remainingSeconds: Int
    let totalSeconds: Int
    let isWon: Bool
    let isTimeUp: Bool
}

/// Lock-protected shared input written by main-thread touches and read by SceneKit's 120 Hz render loop.
private struct InputSnapshot: Sendable {
    var dirX: Float = 0
    var dirZ: Float = 0
    var isDragging: Bool = false
}

/// Thread-safe SceneKit simulation core for Drop.
/// Runs synchronously inside `SCNSceneRendererDelegate` at 120 Hz with zero main-thread lock contention.
final class DropSceneController: NSObject, @unchecked Sendable {
    @MainActor var onHUDChange: ((DropHUDState) -> Void)?
    @MainActor var onPopup: ((DropFloatingPopup) -> Void)?

    let scene = SCNScene()
    let cameraNode = SCNNode()

    private(set) var level: DropLevel
    private var isDark: Bool
    private var palette: DropPalette { DropPalette(isDark: isDark) }

    private enum PhysicsCategory {
        static let floor: Int          = 1 << 0
        static let holeCollar: Int     = 1 << 1
        static let arenaBorder: Int    = 1 << 2
        static let propGround: Int     = 1 << 3
        static let propFalling: Int    = 1 << 4
        static let propSwallowing: Int = 1 << 5
    }

    private let inputLock = OSAllocatedUnfairLock(initialState: InputSnapshot())
    private let simLock = NSLock()

    // Scene nodes
    private let arenaRoot = SCNNode()
    private let holeRig = SCNNode()
    private let floorMeshNode = SCNNode()
    private let pitNode = SCNNode()
    private let pitBottomNode = SCNNode()
    private let rimNode = SCNNode()
    private let xpTrackNode = SCNNode()
    private let xpFillNode = SCNNode()
    private let holeCollarNode = SCNNode()
    private let floorPhysicsNode = SCNNode()
    private let keyLightNode = SCNNode()
    private let ambientLightNode = SCNNode()

    // Shared materials (reused across all props to maximize Metal batching)
    private var sharedPropMaterials: [DropPropColor: SCNMaterial] = [:]
    private var sharedHazardBandMaterial = SCNMaterial()
    private var xpFillMaterial = SCNMaterial()
    private var xpTrackMaterial = SCNMaterial()

    // Simulation state (guarded by `simLock` when mutated from main thread on reset/load)
    private var holeX: Float = 0
    private var holeZ: Float = 0
    private var velX: Float = 0
    private var velZ: Float = 0
    private var sizeIndex: Int = 0
    private var currentXP: Int = 0
    private var holeRadius: Float = 0.78
    private var targetHoleRadius: Float = 0.78
    private var currentCamHeight: Float = 13.3
    private var rimPulse: Float = 0
    private var lastXPRingFraction: Float = -1

    private var remainingTime: Double = 90
    private var lastReportedSecond: Int = 90
    private var lastUpdateTime: TimeInterval?
    private var lastStepDT: Float = 1.0 / 120.0
    private var lastContinuousHapticEmit: TimeInterval = 0
    private var isFinished = false
    private var isTimeUp = false
    private var swallowedTotal = 0
    private var remainingByTarget: [Int: Int] = [:]

    private enum PropFallState {
        case ground
        case falling
        case swallowing
    }

    private final class PropEntity {
        let data: DropProp
        let node: SCNNode
        let body: SCNPhysicsBody
        let fitRadius: Float
        /// Smallest cross-section: long pieces may try to go in end-first once this fits.
        let narrowFitRadius: Float
        let mouthMaxY: Float
        var approxX: Float
        var approxZ: Float
        var fallState: PropFallState = .ground
        var overHoleTime: Float = 0
        /// After a failed tilted attempt, wait before trying again.
        var retryCooldown: Float = 0
        /// Static while far from the hole and still (see the active zone in `stepAfterPhysics`).
        var isFrozen = false
        var isSwallowed = false

        init(data: DropProp, node: SCNNode, body: SCNPhysicsBody) {
            self.data = data
            self.node = node
            self.body = body
            self.fitRadius = Float(data.physicalFitRadius)
            self.narrowFitRadius = Float(data.narrowFitRadius)
            self.mouthMaxY = max(Float(data.height), Float(data.radius) * 1.30) + 0.35
            self.approxX = Float(data.x)
            self.approxZ = Float(data.z)
        }
    }

    private var propEntities: [PropEntity] = []
    /// Active zone around the hole (beyond the hole's radius), with hysteresis.
    private static let wakeDistance: Float = 3.6
    private static let freezeDistance: Float = 4.6

    /// Launch arguments for measuring on the device (any build): `-dropAutopilot YES` steers by
    /// itself, `-dropPerfLog YES` prints frame rate, hitches, awake bodies and thermal state every 5 s.
    private static let autopilot = UserDefaults.standard.bool(forKey: "dropAutopilot")
    private static let perfLog = UserDefaults.standard.bool(forKey: "dropPerfLog")
    private var autopilotTime: Float = 0
    private var perfFrames = 0
    private var perfElapsed: Double = 0
    private var perfWorstDT: Double = 0
    private var perfHitches = 0

    @MainActor
    init(level: DropLevel, isDark: Bool) {
        self.level = level
        self.isDark = isDark
        super.init()
        scene.physicsWorld.gravity = SCNVector3(0, -24.0, 0)
        scene.physicsWorld.timeStep = 1.0 / 120.0
        scene.physicsWorld.speed = 1.0
        setupCameraAndLights()
        setupStaticFloorPhysics()
        setupHoleRig()
        scene.rootNode.addChildNode(arenaRoot)
        scene.rootNode.addChildNode(holeCollarNode)
        loadLevel(level)
    }

    @MainActor
    func setAppearance(isDark: Bool) {
        simLock.lock()
        guard self.isDark != isDark else {
            simLock.unlock()
            return
        }
        self.isDark = isDark
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        applyPaletteToScene()
        updateArenaColorsOnly()
        SCNTransaction.commit()
        simLock.unlock()
    }

    @MainActor
    func loadLevel(_ newLevel: DropLevel) {
        simLock.lock()
        SCNTransaction.begin()
        SCNTransaction.disableActions = true

        self.level = newLevel
        self.holeX = Float(newLevel.holeStartX)
        self.holeZ = Float(newLevel.holeStartZ)
        self.velX = 0
        self.velZ = 0
        self.sizeIndex = 0
        self.currentXP = 0
        let initialR = Float(newLevel.sizeRadii.first ?? 0.46)
        self.holeRadius = initialR
        self.targetHoleRadius = initialR
        self.currentCamHeight = 6.8 + initialR * 4.5
        self.rimPulse = 0
        self.lastXPRingFraction = -1
        self.swallowedTotal = 0
        self.remainingTime = Double(newLevel.timeLimitSeconds)
        self.lastReportedSecond = newLevel.timeLimitSeconds
        self.isFinished = false
        self.isTimeUp = false
        self.lastUpdateTime = nil
        self.remainingByTarget = Dictionary(uniqueKeysWithValues: newLevel.targets.map { ($0.id, $0.count) })

        inputLock.withLock { $0 = InputSnapshot() }

        applyPaletteToScene()
        rebuildHoleCollarPhysics(radius: initialR)
        rebuildArenaAndProps()
        syncHoleTransform()
        updateXPRingGeometry(fraction: 0)
        updateCamera(dt: 1.0, instant: true)

        SCNTransaction.commit()
        let snapshot = makeHUDSnapshot()
        simLock.unlock()

        onHUDChange?(snapshot)
    }

    @MainActor
    func reset() {
        Haptics.shared.buttonTap()
        loadLevel(level)
    }

    // MARK: - Lock-Free Input From Main Thread Touches

    func setJoystickInput(dirX: Float, dirZ: Float, isDragging: Bool) {
        inputLock.withLock { state in
            state.dirX = dirX
            state.dirZ = dirZ
            state.isDragging = isDragging
        }
    }

    // MARK: - SceneKit Render-Thread Frame Steps (120 Hz)

    private func stepBeforePhysics(time: TimeInterval) {
        guard simLock.try() else { return }
        defer { simLock.unlock() }

        let dt: Float
        if let last = lastUpdateTime {
            dt = Float(min(max(time - last, 1.0 / 240.0), 1.0 / 30.0))
        } else {
            dt = 1.0 / 120.0
        }
        lastUpdateTime = time
        lastStepDT = dt

        guard !isFinished else { return }

        // Countdown timer
        remainingTime = max(0, remainingTime - Double(dt))
        let sec = Int(ceil(remainingTime))
        var hudSnapshotToEmit: DropHUDState?
        if sec != lastReportedSecond {
            lastReportedSecond = sec
            hudSnapshotToEmit = makeHUDSnapshot()
        }

        if remainingTime <= 0 {
            isFinished = true
            isTimeUp = true
            inputLock.withLock { $0 = InputSnapshot() }
            let finalSnapshot = makeHUDSnapshot()
            DispatchQueue.main.async { [weak self] in
                Haptics.shared.error()
                SoundEngine.shared.playError()
                self?.onHUDChange?(finalSnapshot)
            }
            return
        }

        if Self.perfLog { recordPerf(dt: Double(dt)) }

        var input = inputLock.withLock { $0 }
        if Self.autopilot {
            // `-dropAutopilot`: steer along a widening spiral, to watch the physics without touching.
            autopilotTime += dt
            let t = autopilotTime
            let reach = Float(min(level.arenaWidth, level.arenaDepth) * 0.45)
            let r = min(reach, 1.0 + t * 0.35)
            let tx = cos(t * 0.55) * r, tz = sin(t * 0.55) * r
            let ddx = tx - holeX, ddz = tz - holeZ
            let len = max(0.001, hypot(ddx, ddz))
            input = InputSnapshot(dirX: ddx / len * min(1, len), dirZ: ddz / len * min(1, len), isDragging: true)
        }
        // Calm, deliberate speed so steering feels weighty and controlled.
        let maxSpeed: Float = 2.0 + Float(sizeIndex) * 0.17
        let targetVX = input.dirX * maxSpeed
        let targetVZ = input.dirZ * maxSpeed
        let accel = 1.0 - exp(-15.0 * dt)
        velX += (targetVX - velX) * accel
        velZ += (targetVZ - velZ) * accel

        // Stay inside the arena's outline; against a wall, slide along it. The hole's edge may pass
        // under the walls, so pieces pushed against a wall stay reachable.
        let margin = Double(holeRadius * 0.55)
        let layout = level.layout
        let nx = holeX + velX * dt
        let nz = holeZ + velZ * dt
        if layout.contains(x: Double(nx), z: Double(nz), margin: margin) {
            holeX = nx
            holeZ = nz
        } else if layout.contains(x: Double(nx), z: Double(holeZ), margin: margin) {
            holeX = nx
            velZ = 0
        } else if layout.contains(x: Double(holeX), z: Double(nz), margin: margin) {
            holeZ = nz
            velX = 0
        } else {
            velX = 0
            velZ = 0
        }

        // Smooth spring scale on size level-ups
        let rFollow = 1.0 - exp(-10.0 * dt)
        holeRadius += (targetHoleRadius - holeRadius) * rFollow
        rimPulse = max(0, rimPulse - dt * 3.5)

        syncHoleTransform()
        updateCamera(dt: dt, instant: false)

        // Throttled continuous drag haptic signal (only when moving)
        let speed = hypot(velX, velZ)
        if input.isDragging && speed > 0.5 && (time - lastContinuousHapticEmit) >= 0.045 {
            lastContinuousHapticEmit = time
            DispatchQueue.main.async {
                Haptics.shared.continuousDrag(speedCellsPerSec: CGFloat(speed * 0.9), now: time)
            }
        }

        if let hudSnapshotToEmit {
            DispatchQueue.main.async { [weak self] in
                self?.onHUDChange?(hudSnapshotToEmit)
            }
        }
    }

    private func recordPerf(dt: Double) {
        perfFrames += 1
        perfElapsed += dt
        perfWorstDT = max(perfWorstDT, dt)
        if dt > 1.0 / 80.0 { perfHitches += 1 }
        guard perfElapsed >= 5 else { return }
        let awake = propEntities.filter { !$0.isFrozen && !$0.body.isResting }.count
        let frozen = propEntities.filter(\.isFrozen).count
        let thermal = ["nominal", "fair", "serious", "critical"][ProcessInfo.processInfo.thermalState.rawValue]
        print(String(format: "DROPPERF fps=%.0f worst=%.1fms hitches=%d props=%d awake=%d frozen=%d thermal=%@",
                     Double(perfFrames) / perfElapsed, perfWorstDT * 1000, perfHitches,
                     propEntities.count, awake, frozen, thermal))
        perfFrames = 0
        perfElapsed = 0
        perfWorstDT = 0
        perfHitches = 0
    }

    private func stepAfterPhysics() {
        guard simLock.try() else { return }
        defer { simLock.unlock() }
        guard !isFinished else { return }

        let dt = lastStepDT
        let maxFitRadius = holeRadius * Float(DropLevel.holeFitRatio)
        let rimNudgeRadius = holeRadius * 1.08
        let rimNudgeSq = rimNudgeRadius * rimNudgeRadius
        let exitRadius = holeRadius * 1.02
        let exitSq = exitRadius * exitRadius
        let awakeCheckMargin = holeRadius + 2.2

        var pendingPopups: [DropFloatingPopup] = []
        var didSwallowAny = false
        var didLevelUp = false
        var hitHazard = false
        var didWinNow = false
        var comboCount = swallowedTotal

        for entity in propEntities where !entity.isSwallowed {
            // Active zone: only pieces near the hole are simulated. Still pieces farther away become
            // static bodies (no simulation cost; flat cylinders never fall asleep on their own in
            // Bullet and kept ~200 bodies jittering every frame), and wake up as the hole comes near.
            if entity.fallState == .ground {
                let far = max(abs(entity.approxX - holeX), abs(entity.approxZ - holeZ))
                if entity.isFrozen {
                    if far < holeRadius + Self.wakeDistance {
                        entity.isFrozen = false
                        entity.body.type = .dynamic
                    } else {
                        continue
                    }
                } else if far > holeRadius + Self.freezeDistance {
                    let v = entity.body.velocity
                    if v.x * v.x + v.y * v.y + v.z * v.z < 0.0025 {
                        entity.isFrozen = true
                        entity.body.type = .static
                        continue
                    }
                }
                if entity.body.isResting && far > awakeCheckMargin { continue }
            }

            let pos = entity.node.presentation.position
            entity.approxX = pos.x
            entity.approxZ = pos.z

            if pos.y < -1.85 {
                entity.isSwallowed = true
                entity.node.physicsBody = nil
                entity.node.removeFromParentNode()
                didSwallowAny = true

                let jitterX = CGFloat.random(in: -34 ... 34)
                let jitterY = CGFloat.random(in: -16 ... 12)

                if entity.data.isHazard {
                    remainingTime = max(0, remainingTime - 8.0)
                    lastReportedSecond = Int(ceil(remainingTime))
                    hitHazard = true
                    pendingPopups.append(
                        DropFloatingPopup(text: "-8s", isPenalty: true, offsetX: jitterX, offsetY: jitterY)
                    )
                } else {
                    swallowedTotal += 1
                    comboCount = swallowedTotal
                    let pts = entity.data.points
                    pendingPopups.append(
                        DropFloatingPopup(text: "+\(pts)", isPenalty: false, offsetX: jitterX, offsetY: jitterY)
                    )
                    if let gid = entity.data.targetGroupID, let rem = remainingByTarget[gid], rem > 0 {
                        remainingByTarget[gid] = rem - 1
                    }
                    if addXP(pts) {
                        didLevelUp = true
                    }
                }
                continue
            }

            let dx = holeX - pos.x
            let dz = holeZ - pos.z
            let distSq = dx * dx + dz * dz

            switch entity.fallState {
            case .ground:
                if entity.retryCooldown > 0 {
                    entity.retryCooldown -= dt
                    continue
                }
                // A piece starts to fall once its center is over the hole and it can fit, lying flat or
                // (for long pieces) end-first. From then on it rests only on the rim, so gravity tips
                // it over the edge: a real, progressive fall instead of a snap.
                guard entity.narrowFitRadius <= maxFitRadius else { continue }
                guard pos.y <= entity.mouthMaxY else { continue }

                let captureR: Float = entity.data.isHazard ? holeRadius * 0.72 : holeRadius * 0.97
                if distSq < captureR * captureR {
                    setPropFalling(entity)
                } else if !entity.data.isHazard && entity.fitRadius <= maxFitRadius
                    && distSq < rimNudgeSq && distSq > 0.0004
                {
                    // Gentle pull for fitting pieces hanging over the edge of the hole.
                    let dist = sqrt(distSq)
                    let nudge = 1.6 * Float(entity.data.mass)
                    entity.body.applyForce(
                        SCNVector3((dx / dist) * nudge, 0, (dz / dist) * nudge),
                        asImpulse: false
                    )
                }

            case .falling:
                entity.overHoleTime += dt
                let fitsFlat = entity.fitRadius <= maxFitRadius

                if pos.y < -0.32 {
                    // Below the rim: it is in. Drop collisions so it never wedges in the pit.
                    setPropSwallowing(entity)
                } else if distSq >= exitSq {
                    // Center no longer over the hole (the hole moved away): back on the floor.
                    restorePropGround(entity, currentY: pos.y)
                } else if pos.y > entity.mouthMaxY && entity.overHoleTime > 0.15 {
                    restorePropGround(entity, currentY: pos.y)
                } else if entity.overHoleTime > 1.1 {
                    if fitsFlat {
                        // Anti-arch: a fitting piece bridged by others still goes in.
                        setPropSwallowing(entity)
                    } else {
                        // A tilted attempt that didn't work: leave it on the floor and retry later.
                        restorePropGround(entity, currentY: pos.y)
                        entity.retryCooldown = 1.0
                    }
                } else if distSq > 0.0004 {
                    // Light centering so a piece resting on the rim keeps tipping inwards.
                    let dist = sqrt(distSq)
                    let pull = (fitsFlat ? 1.4 : 0.8) * Float(entity.data.mass)
                    entity.body.applyForce(
                        SCNVector3((dx / dist) * pull, 0, (dz / dist) * pull),
                        asImpulse: false
                    )
                }

            case .swallowing:
                // Zero-collision committed drop: track the moving pit horizontally and accelerate cleanly down
                // so swallowed props never snag, never bridge, and never poke back through the floor mesh.
                let curVel = entity.body.velocity
                let vx = velX + dx * 10.0
                let vz = velZ + dz * 10.0
                let vy = min(curVel.y - 32.0 * dt, -5.5)
                entity.body.velocity = SCNVector3(vx, vy, vz)
            }
        }

        if didSwallowAny {
            propEntities.removeAll(where: \.isSwallowed)
            updateXPRingGeometry(fraction: Float(xpFraction))

            if didLevelUp {
                rimPulse = 1.0
            }

            if remainingByTarget.values.allSatisfy({ $0 <= 0 }) && !isFinished {
                isFinished = true
                didWinNow = true
                inputLock.withLock { $0 = InputSnapshot() }
            }

            let snapshot = makeHUDSnapshot()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                for p in pendingPopups {
                    self.onPopup?(p)
                }
                if hitHazard {
                    Haptics.shared.error()
                    SoundEngine.shared.playError()
                } else if didWinNow {
                    Haptics.shared.win()
                    SoundEngine.shared.playWin()
                } else if didLevelUp {
                    Haptics.shared.disintegrate(duration: 0.28)
                    SoundEngine.shared.playWin()
                } else {
                    Haptics.shared.disintegrate(duration: 0.14, overrideMode: .single)
                    SoundEngine.shared.playSwallow(comboIndex: comboCount)
                }
                self.onHUDChange?(snapshot)
            }
        }
    }

    private func setPropFalling(_ entity: PropEntity) {
        entity.fallState = .falling
        entity.overHoleTime = 0
        entity.body.categoryBitMask = PhysicsCategory.propFalling
        entity.body.collisionBitMask = PhysicsCategory.holeCollar
            | PhysicsCategory.propGround
            | PhysicsCategory.propFalling
            | PhysicsCategory.arenaBorder
    }

    private func setPropSwallowing(_ entity: PropEntity) {
        entity.fallState = .swallowing
        entity.body.categoryBitMask = PhysicsCategory.propSwallowing
        entity.body.collisionBitMask = 0
    }

    private func restorePropGround(_ entity: PropEntity, currentY: Float) {
        entity.fallState = .ground
        entity.overHoleTime = 0
        entity.body.categoryBitMask = PhysicsCategory.propGround
        entity.body.collisionBitMask = PhysicsCategory.floor
            | PhysicsCategory.propGround
            | PhysicsCategory.propFalling
            | PhysicsCategory.arenaBorder
        if currentY < 0.08 {
            let v = entity.body.velocity
            entity.body.velocity = SCNVector3(v.x, max(v.y, 1.5), v.z)
        }
    }

    private func addXP(_ points: Int) -> Bool {
        guard sizeIndex < level.pointsPerLevelUp.count else { return false }
        currentXP += points
        var leveledUp = false
        while sizeIndex < level.pointsPerLevelUp.count && currentXP >= level.pointsPerLevelUp[sizeIndex] {
            currentXP -= level.pointsPerLevelUp[sizeIndex]
            sizeIndex += 1
            let nextRadius = Float(level.sizeRadii[min(sizeIndex, level.sizeRadii.count - 1)])
            targetHoleRadius = nextRadius
            rebuildHoleCollarPhysics(radius: nextRadius)
            leveledUp = true
        }
        return leveledUp
    }

    private var xpFraction: Double {
        guard sizeIndex < level.pointsPerLevelUp.count else { return 1.0 }
        let needed = max(1, level.pointsPerLevelUp[sizeIndex])
        return min(1.0, max(0.0, Double(currentXP) / Double(needed)))
    }

    private func makeHUDSnapshot() -> DropHUDState {
        DropHUDState(
            remainingByTarget: remainingByTarget,
            sizeLevel: sizeIndex + 1,
            remainingSeconds: lastReportedSecond,
            totalSeconds: level.timeLimitSeconds,
            isWon: isFinished && !isTimeUp,
            isTimeUp: isTimeUp
        )
    }

    // MARK: - Scene Construction

    private func setupCameraAndLights() {
        let camera = SCNCamera()
        camera.fieldOfView = 44
        camera.zNear = 0.5
        camera.zFar = 140
        cameraNode.camera = camera
        cameraNode.eulerAngles = SCNVector3(-Float.pi * 0.36, 0, 0)
        scene.rootNode.addChildNode(cameraNode)

        // Optimized crisp directional shadow light (1024 map, 2 samples = buttery 120 fps on iPhone 17).
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.intensity = 820
        keyLight.castsShadow = true
        keyLight.shadowMode = .forward
        keyLight.shadowRadius = 2.0
        keyLight.shadowSampleCount = 2
        keyLight.shadowMapSize = CGSize(width: 1024, height: 1024)
        keyLight.orthographicScale = 12.5
        keyLight.zNear = 2
        keyLight.zFar = 45
        keyLightNode.light = keyLight
        keyLightNode.eulerAngles = SCNVector3(-Float.pi * 0.38, Float.pi * 0.16, 0)
        keyLightNode.position = SCNVector3(6, 20, 8)
        scene.rootNode.addChildNode(keyLightNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 560
        ambientLightNode.light = ambient
        scene.rootNode.addChildNode(ambientLightNode)
    }

    private func setupStaticFloorPhysics() {
        let floorBox = SCNBox(width: 160, height: 1.0, length: 160, chamferRadius: 0)
        let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: floorBox))
        body.categoryBitMask = PhysicsCategory.floor
        body.collisionBitMask = PhysicsCategory.propGround
        body.friction = 0.65
        body.restitution = 0.08
        floorPhysicsNode.physicsBody = body
        floorPhysicsNode.position = SCNVector3(0, -0.5, 0)
        scene.rootNode.addChildNode(floorPhysicsNode)
    }

    private func setupHoleRig() {
        floorMeshNode.geometry = Self.makeFloorWithHoleGeometry(segments: 48, outerHalfExtent: 72.0)
        floorMeshNode.position = SCNVector3(0, 0, 0)
        floorMeshNode.castsShadow = false
        holeRig.addChildNode(floorMeshNode)

        let pitTube = SCNTube(innerRadius: 0.985, outerRadius: 1.04, height: 2.6)
        pitTube.radialSegmentCount = 36
        pitNode.geometry = pitTube
        pitNode.position = SCNVector3(0, -1.30, 0)
        pitNode.castsShadow = false
        holeRig.addChildNode(pitNode)

        let pitBottom = SCNCylinder(radius: 1.06, height: 0.08)
        pitBottom.radialSegmentCount = 28
        pitBottomNode.geometry = pitBottom
        pitBottomNode.position = SCNVector3(0, -2.55, 0)
        pitBottomNode.castsShadow = false
        holeRig.addChildNode(pitBottomNode)

        let torus = SCNTorus(ringRadius: 1.03, pipeRadius: 0.072)
        torus.ringSegmentCount = 44
        torus.pipeSegmentCount = 12
        rimNode.geometry = torus
        rimNode.position = SCNVector3(0, 0.014, 0)
        rimNode.castsShadow = false
        holeRig.addChildNode(rimNode)

        // Single-draw-call 3D XP progress track + fill arc around the hole rim!
        xpTrackNode.geometry = Self.makeArcRingGeometry(innerR: 1.11, outerR: 1.19, fraction: 1.0, segments: 44)
        xpTrackNode.position = SCNVector3(0, 0.015, 0)
        xpTrackNode.castsShadow = false
        holeRig.addChildNode(xpTrackNode)

        xpFillNode.position = SCNVector3(0, 0.019, 0)
        xpFillNode.castsShadow = false
        holeRig.addChildNode(xpFillNode)

        scene.rootNode.addChildNode(holeRig)
    }

    /// Physical rim of the hole, for falling pieces only (ground pieces stand on the full floor):
    /// - a lip at floor level (`-0.32 … 0`) whose inner face is the hole's edge, so a piece over the
    ///   hole rests on the rim and tips in under gravity;
    /// - below it, a frictionless liner slightly wider (`1.05 × radius`), so nothing wedges in the pit.
    private func rebuildHoleCollarPhysics(radius: Float) {
        var shapes: [SCNPhysicsShape] = []
        var transforms: [NSValue] = []

        func ring(segments: Int, innerRadius: Float, thickness: Float, height: Float, centerY: Float) {
            let segWidth = CGFloat(2.0 * Float.pi * (innerRadius + thickness * 0.5) / Float(segments)) * 1.12
            let shape = SCNPhysicsShape(geometry: SCNBox(
                width: segWidth, height: CGFloat(height), length: CGFloat(thickness), chamferRadius: 0
            ))
            let centerR = innerRadius + thickness * 0.5
            for i in 0 ..< segments {
                let angle = Float(i) / Float(segments) * Float.pi * 2.0
                var m = SCNMatrix4Identity
                m = SCNMatrix4Translate(m, cos(angle) * centerR, centerY, sin(angle) * centerR)
                m = SCNMatrix4Rotate(m, -(angle - Float.pi * 0.5), 0, 1, 0)
                shapes.append(shape)
                transforms.append(NSValue(scnMatrix4: m))
            }
        }

        let lipHeight: Float = 0.32
        ring(segments: 24, innerRadius: radius, thickness: radius + 0.6, height: lipHeight, centerY: -lipHeight * 0.5)
        let linerHeight: Float = 1.3
        ring(segments: 16, innerRadius: radius * 1.05, thickness: 0.24, height: linerHeight,
             centerY: -lipHeight - linerHeight * 0.5)

        let compound = SCNPhysicsShape(shapes: shapes, transforms: transforms)
        let body = SCNPhysicsBody(type: .kinematic, shape: compound)
        body.categoryBitMask = PhysicsCategory.holeCollar
        body.collisionBitMask = PhysicsCategory.propFalling
        body.friction = 0.25
        body.restitution = 0.02
        holeCollarNode.physicsBody = body
        holeCollarNode.position = SCNVector3(holeX, 0, holeZ)
    }

    private func applyPaletteToScene() {
        scene.background.contents = palette.background
        keyLightNode.light?.shadowColor = UIColor(white: 0, alpha: isDark ? 0.42 : 0.15)
        ambientLightNode.light?.intensity = isDark ? 460 : 620

        let floorMat = SCNMaterial()
        floorMat.lightingModel = .lambert
        floorMat.diffuse.contents = palette.floor
        floorMeshNode.geometry?.materials = [floorMat]

        let pitMat = SCNMaterial()
        pitMat.lightingModel = .constant
        pitMat.diffuse.contents = palette.holePit
        pitNode.geometry?.materials = [pitMat]
        pitBottomNode.geometry?.materials = [pitMat]

        let rimMat = SCNMaterial()
        rimMat.lightingModel = .blinn
        rimMat.diffuse.contents = palette.holeRim
        rimMat.specular.contents = UIColor(white: 0.45, alpha: 1.0)
        rimMat.shininess = 0.35
        rimNode.geometry?.materials = [rimMat]

        xpFillMaterial = SCNMaterial()
        xpFillMaterial.lightingModel = .constant
        xpFillMaterial.diffuse.contents = palette.xpFill

        xpTrackMaterial = SCNMaterial()
        xpTrackMaterial.lightingModel = .constant
        xpTrackMaterial.diffuse.contents = palette.xpTrack
        xpTrackNode.geometry?.materials = [xpTrackMaterial]
        xpFillNode.geometry?.materials = [xpFillMaterial]

        // Build/update shared prop materials (only 7 materials for the whole scene!).
        for color in DropPropColor.allCases {
            let mat = sharedPropMaterials[color] ?? SCNMaterial()
            mat.lightingModel = .blinn
            mat.diffuse.contents = palette.propColor(color)
            mat.specular.contents = UIColor(white: color == .hazard ? 0.45 : 0.25, alpha: 1.0)
            mat.shininess = color == .hazard ? 0.45 : 0.22
            sharedPropMaterials[color] = mat
        }

        sharedHazardBandMaterial.lightingModel = .constant
        sharedHazardBandMaterial.diffuse.contents = UIColor(red: 1.0, green: 0.24, blue: 0.24, alpha: 1.0)
    }

    private func updateXPRingGeometry(fraction: Float) {
        let clamped = min(1.0, max(0.0, fraction))
        guard abs(clamped - lastXPRingFraction) > 0.005 else { return }
        lastXPRingFraction = clamped
        if clamped < 0.01 {
            xpFillNode.geometry = nil
        } else {
            let geom = Self.makeArcRingGeometry(innerR: 1.11, outerR: 1.19, fraction: clamped, segments: 44)
            geom.materials = [xpFillMaterial]
            xpFillNode.geometry = geom
        }
    }

    private func updateArenaColorsOnly() {
        for child in arenaRoot.childNodes {
            if child.name == "borderWall" {
                child.geometry?.firstMaterial?.diffuse.contents = palette.borderWall
            } else if child.name == "skirt" {
                child.geometry?.firstMaterial?.diffuse.contents = palette.background
            }
        }
    }

    private func rebuildArenaAndProps() {
        arenaRoot.childNodes.forEach { $0.removeFromParentNode() }
        propEntities.removeAll()

        let w = Float(level.arenaWidth)
        let d = Float(level.arenaDepth)
        let wallThick: Float = 0.70
        let wallHeight: Float = 0.6

        let borderMat = SCNMaterial()
        borderMat.lightingModel = .lambert
        borderMat.diffuse.contents = palette.borderWall

        // Walls along every edge between an open sector and a closed one (or the outside).
        let layout = level.layout
        let cell = Float(layout.cellSize)
        var wallSpecs: [(Float, Float, Float, Float)] = []
        // Grid vertices touched by a wall get a square post, so segments meet cleanly at every corner.
        var posts: Set<Int> = []
        func post(_ c: Int, _ r: Int) { posts.insert(r * (layout.columns + 1) + c) }
        for r in 0 ..< layout.rows {
            for c in 0 ..< layout.columns where layout.isOpen(column: c, row: r) {
                let center = layout.center(column: c, row: r)
                let cx = Float(center.x), cz = Float(center.z)
                if !layout.isOpen(column: c, row: r - 1) {
                    wallSpecs.append((cx, cz - (cell + wallThick) * 0.5, cell, wallThick))
                    post(c, r); post(c + 1, r)
                }
                if !layout.isOpen(column: c, row: r + 1) {
                    wallSpecs.append((cx, cz + (cell + wallThick) * 0.5, cell, wallThick))
                    post(c, r + 1); post(c + 1, r + 1)
                }
                if !layout.isOpen(column: c - 1, row: r) {
                    wallSpecs.append((cx - (cell + wallThick) * 0.5, cz, wallThick, cell))
                    post(c, r); post(c, r + 1)
                }
                if !layout.isOpen(column: c + 1, row: r) {
                    wallSpecs.append((cx + (cell + wallThick) * 0.5, cz, wallThick, cell))
                    post(c + 1, r); post(c + 1, r + 1)
                }
            }
        }
        for key in posts {
            let c = key % (layout.columns + 1), r = key / (layout.columns + 1)
            let vx = Float(c) * cell - w * 0.5, vz = Float(r) * cell - d * 0.5
            // The post sits in the corner outside the open floor, matching the walls' offset.
            let openNE = layout.isOpen(column: c, row: r), openNW = layout.isOpen(column: c - 1, row: r)
            let openSE = layout.isOpen(column: c, row: r - 1), openSW = layout.isOpen(column: c - 1, row: r - 1)
            let openCount = [openNE, openNW, openSE, openSW].filter { $0 }.count
            if openCount == 1 {
                // Convex corner: the post goes diagonally outside the single open cell.
                let sx: Float = (openNE || openSE) ? -1 : 1
                let sz: Float = (openNE || openNW) ? -1 : 1
                wallSpecs.append((vx + sx * wallThick * 0.5, vz + sz * wallThick * 0.5, wallThick, wallThick))
            } else if openCount == 3 {
                // Concave corner: the post fills the closed quadrant's corner.
                let sx: Float = (!openNE || !openSE) ? 1 : -1
                let sz: Float = (!openNE || !openNW) ? 1 : -1
                wallSpecs.append((vx + sx * wallThick * 0.5, vz + sz * wallThick * 0.5, wallThick, wallThick))
            }
        }
        for (px, pz, bw, bd) in wallSpecs {
            let box = SCNBox(width: CGFloat(bw), height: CGFloat(wallHeight), length: CGFloat(bd), chamferRadius: 0.10)
            box.materials = [borderMat]
            let n = SCNNode(geometry: box)
            n.name = "borderWall"
            n.position = SCNVector3(px, wallHeight * 0.5, pz)
            let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: box))
            body.categoryBitMask = PhysicsCategory.arenaBorder
            body.collisionBitMask = PhysicsCategory.propGround | PhysicsCategory.propFalling
            n.physicsBody = body
            arenaRoot.addChildNode(n)
        }

        // Background-colored covers over everything outside the open sectors (the floor mesh around
        // the hole is endless).
        let skirtMat = SCNMaterial()
        skirtMat.lightingModel = .constant
        skirtMat.diffuse.contents = palette.background
        let skirtSpan: Float = 60.0
        var skirtSpecs: [(Float, Float, Float, Float)] = [
            (0, -(d * 0.5 + wallThick + skirtSpan * 0.5), w + skirtSpan * 2, skirtSpan),
            (0, (d * 0.5 + wallThick + skirtSpan * 0.5), w + skirtSpan * 2, skirtSpan),
            (-(w * 0.5 + wallThick + skirtSpan * 0.5), 0, skirtSpan, d + wallThick * 2),
            ((w * 0.5 + wallThick + skirtSpan * 0.5), 0, skirtSpan, d + wallThick * 2),
        ]
        for r in 0 ..< layout.rows {
            for c in 0 ..< layout.columns where !layout.isOpen(column: c, row: r) {
                // Reach under the walls only on sides that aren't playable floor.
                let center = layout.center(column: c, row: r)
                let left: Float = layout.isOpen(column: c - 1, row: r) ? 0 : wallThick
                let right: Float = layout.isOpen(column: c + 1, row: r) ? 0 : wallThick
                let back: Float = layout.isOpen(column: c, row: r - 1) ? 0 : wallThick
                let front: Float = layout.isOpen(column: c, row: r + 1) ? 0 : wallThick
                skirtSpecs.append((
                    Float(center.x) + (right - left) * 0.5, Float(center.z) + (front - back) * 0.5,
                    cell + left + right, cell + back + front
                ))
            }
        }
        for (sx, sz, sw, sd) in skirtSpecs {
            let plane = SCNBox(width: CGFloat(sw), height: 0.14, length: CGFloat(sd), chamferRadius: 0)
            plane.materials = [skirtMat]
            let n = SCNNode(geometry: plane)
            n.name = "skirt"
            n.position = SCNVector3(sx, 0.06, sz)
            n.castsShadow = false
            arenaRoot.addChildNode(n)
        }

        // Cache geometries & physics shapes per (kind, tier, color, isHazard) for fast instancing!
        struct ShapeKey: Hashable {
            let kind: DropPropKind
            let tier: Int
            let color: DropPropColor
            let isHazard: Bool
        }
        var geoCache: [ShapeKey: (SCNGeometry, SCNPhysicsShape)] = [:]

        for prop in level.props {
            let key = ShapeKey(kind: prop.kind, tier: prop.tier, color: prop.color, isHazard: prop.isHazard)
            let (geometry, physicsShape): (SCNGeometry, SCNPhysicsShape)
            if let cached = geoCache[key] {
                (geometry, physicsShape) = cached
            } else {
                let built = buildGeometryAndShape(for: prop)
                geoCache[key] = built
                (geometry, physicsShape) = built
            }

            let node = SCNNode(geometry: geometry)
            node.position = SCNVector3(Float(prop.x), Float(prop.y), Float(prop.z))
            node.castsShadow = true

            if prop.isHazard {
                let r = CGFloat(prop.radius)
                let band = SCNTorus(ringRadius: r * 0.95, pipeRadius: r * 0.15)
                band.ringSegmentCount = 18
                band.pipeSegmentCount = 8
                band.materials = [sharedHazardBandMaterial]
                let bandNode = SCNNode(geometry: band)
                bandNode.castsShadow = false
                node.addChildNode(bandNode)
            }

            let body = SCNPhysicsBody(type: .dynamic, shape: physicsShape)
            body.mass = CGFloat(prop.mass)
            body.friction = 0.56
            body.restitution = 0.10
            body.damping = 0.16
            body.angularDamping = 0.22
            if prop.kind.isRound {
                // Round pieces slow down and stop instead of rolling across the whole map.
                body.rollingFriction = prop.kind == .sphere ? 0.08 : 0.05
                body.angularDamping = 0.6
                body.damping = 0.3
            }
            body.allowsResting = true
            body.categoryBitMask = PhysicsCategory.propGround
            body.collisionBitMask = PhysicsCategory.floor
                | PhysicsCategory.propGround
                | PhysicsCategory.propFalling
                | PhysicsCategory.arenaBorder
            node.physicsBody = body

            arenaRoot.addChildNode(node)
            propEntities.append(PropEntity(data: prop, node: node, body: body))
        }
    }

    private func buildGeometryAndShape(for prop: DropProp) -> (SCNGeometry, SCNPhysicsShape) {
        let r = CGFloat(prop.radius)
        let h = CGFloat(prop.height)
        let mat = sharedPropMaterials[prop.color] ?? SCNMaterial()

        let geometry: SCNGeometry
        let physicsShape: SCNPhysicsShape

        switch prop.kind {
        case .cube:
            let side = r * 1.48
            let box = SCNBox(width: side, height: h, length: side, chamferRadius: side * 0.12)
            geometry = box
            physicsShape = SCNPhysicsShape(geometry: SCNBox(width: side, height: h, length: side, chamferRadius: 0))
        case .cylinder:
            let cyl = SCNCylinder(radius: r * 0.94, height: h)
            cyl.radialSegmentCount = 18
            geometry = cyl
            physicsShape = SCNPhysicsShape(geometry: cyl)
        case .disc:
            let cyl = SCNCylinder(radius: r * 0.96, height: h)
            cyl.radialSegmentCount = 18
            geometry = cyl
            physicsShape = SCNPhysicsShape(geometry: cyl)
        case .sphere:
            let sph = SCNSphere(radius: r * 0.94)
            sph.segmentCount = 16
            geometry = sph
            physicsShape = SCNPhysicsShape(geometry: sph)
        case .capsule:
            let cap = SCNCapsule(capRadius: r * 0.68, height: max(h * 1.1, r * 1.65))
            cap.radialSegmentCount = 14
            geometry = cap
            physicsShape = SCNPhysicsShape(geometry: cap)
        case .pyramid:
            let cone = SCNCone(topRadius: r * 0.10, bottomRadius: r * 0.98, height: h)
            cone.radialSegmentCount = 4
            geometry = cone
            physicsShape = SCNPhysicsShape(geometry: cone)
        case .ring:
            let pipe = min(h * 0.5, r * 0.26)
            let torus = SCNTorus(ringRadius: r * 0.97 - pipe, pipeRadius: pipe)
            torus.ringSegmentCount = 24
            torus.pipeSegmentCount = 10
            geometry = torus
            // A flat puck is enough to collide with: same footprint and height, far cheaper.
            physicsShape = SCNPhysicsShape(geometry: SCNCylinder(radius: r * 0.97, height: pipe * 2))
        case .bar:
            let box = SCNBox(width: r * 2.0, height: h, length: r * 0.62, chamferRadius: min(h, r * 0.62) * 0.3)
            geometry = box
            physicsShape = SCNPhysicsShape(geometry: SCNBox(width: r * 2.0, height: h, length: r * 0.62, chamferRadius: 0))
        }

        geometry.materials = [mat]
        return (geometry, physicsShape)
    }

    private func syncHoleTransform() {
        holeRig.position = SCNVector3(holeX, 0, holeZ)
        holeCollarNode.position = SCNVector3(holeX, 0, holeZ)

        let pulseBoost = 1.0 + rimPulse * 0.10
        floorMeshNode.scale = SCNVector3(holeRadius, 1.0, holeRadius)
        pitNode.scale = SCNVector3(holeRadius, 1.0, holeRadius)
        pitBottomNode.scale = SCNVector3(holeRadius, 1.0, holeRadius)
        rimNode.scale = SCNVector3(holeRadius * pulseBoost, 1.0, holeRadius * pulseBoost)
        xpTrackNode.scale = SCNVector3(holeRadius * pulseBoost, 1.0, holeRadius * pulseBoost)
        xpFillNode.scale = SCNVector3(holeRadius * pulseBoost, 1.0, holeRadius * pulseBoost)
    }

    private func updateCamera(dt: Float, instant: Bool) {
        let desiredHeight: Float = 6.8 + holeRadius * 4.5
        if instant {
            currentCamHeight = desiredHeight
        } else {
            let f = 1.0 - exp(-7.5 * dt)
            currentCamHeight += (desiredHeight - currentCamHeight) * f
        }
        let camZOffset = currentCamHeight * 0.4706
        cameraNode.position = SCNVector3(holeX, currentCamHeight, holeZ + camZOffset)

        // Snap shadow frustum center in 0.5-unit steps to eliminate shadow-edge shimmer while moving!
        let snapX = round(holeX * 2.0) * 0.5
        let snapZ = round(holeZ * 2.0) * 0.5
        keyLightNode.position = SCNVector3(snapX + 6, 20, snapZ + 8)
    }

    // MARK: - Procedural Meshes

    private static func makeFloorWithHoleGeometry(segments: Int, outerHalfExtent: Float) -> SCNGeometry {
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(segments * 2)
        normals.reserveCapacity(segments * 2)
        indices.reserveCapacity(segments * 6)

        for i in 0 ..< segments {
            let angle = Float(i) / Float(segments) * Float.pi * 2.0
            let cx = cos(angle)
            let cz = sin(angle)

            vertices.append(SCNVector3(cx, 0, cz))
            normals.append(SCNVector3(0, 1, 0))

            let scale = outerHalfExtent / max(abs(cx), abs(cz), 0.0001)
            vertices.append(SCNVector3(cx * scale, 0, cz * scale))
            normals.append(SCNVector3(0, 1, 0))
        }

        for i in 0 ..< segments {
            let next = (i + 1) % segments
            let i0 = UInt32(i * 2)
            let o0 = UInt32(i * 2 + 1)
            let i1 = UInt32(next * 2)
            let o1 = UInt32(next * 2 + 1)
            indices.append(contentsOf: [i0, i1, o1, i0, o1, o0])
        }

        let vertexSource = SCNGeometrySource(vertices: vertices)
        let normalSource = SCNGeometrySource(normals: normals)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }

    private static func makeArcRingGeometry(
        innerR: Float,
        outerR: Float,
        fraction: Float,
        segments: Int
    ) -> SCNGeometry {
        let steps = max(2, Int(ceil(Float(segments) * min(1.0, max(0.01, fraction)))))
        let sweep = Float.pi * 2.0 * min(1.0, max(0.01, fraction))
        let startAngle: Float = Float.pi * 0.5

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity((steps + 1) * 2)
        normals.reserveCapacity((steps + 1) * 2)
        indices.reserveCapacity(steps * 6)

        for i in 0 ... steps {
            let a = startAngle + (Float(i) / Float(steps)) * sweep
            let cx = cos(a)
            let cz = sin(a)
            vertices.append(SCNVector3(cx * innerR, 0, cz * innerR))
            normals.append(SCNVector3(0, 1, 0))
            vertices.append(SCNVector3(cx * outerR, 0, cz * outerR))
            normals.append(SCNVector3(0, 1, 0))
        }

        for i in 0 ..< steps {
            let i0 = UInt32(i * 2)
            let o0 = UInt32(i * 2 + 1)
            let i1 = UInt32((i + 1) * 2)
            let o1 = UInt32((i + 1) * 2 + 1)
            indices.append(contentsOf: [i0, i1, o1, i0, o1, o0])
        }

        let vertexSource = SCNGeometrySource(vertices: vertices)
        let normalSource = SCNGeometrySource(normals: normals)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }
}

extension DropSceneController: SCNSceneRendererDelegate {
    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        stepBeforePhysics(time: time)
    }

    func renderer(_ renderer: any SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
        stepAfterPhysics()
    }
}
