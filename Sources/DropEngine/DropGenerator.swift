import Foundation
import SimpleCore

public enum DropGenerator {
    private struct Profile {
        let arenaWidth: Double
        let arenaDepth: Double
        let sectorCols: Int
        let sectorRows: Int
        let timeLimitSeconds: Int
        let hazardCount: Int
    }

    private struct TierSpec {
        let tier: Int
        let radius: Double
        let height: Double
        let mass: Double
        let points: Int
    }

    // 5 crisp physical size steps mapped across 8 gradual Size levels (Size 1..8).
    private static let tiers: [Int: TierSpec] = [
        1: TierSpec(tier: 1, radius: 0.20, height: 0.32, mass: 0.28, points: 1),
        2: TierSpec(tier: 2, radius: 0.34, height: 0.50, mass: 0.65, points: 2),
        3: TierSpec(tier: 3, radius: 0.54, height: 0.74, mass: 1.40, points: 4),
        4: TierSpec(tier: 4, radius: 0.78, height: 1.02, mass: 2.80, points: 8),
        5: TierSpec(tier: 5, radius: 1.08, height: 1.34, mass: 4.80, points: 16),
    ]

    // Smaller starting hole (0.46) and gentler, more gradual growth steps across 8 sizes.
    private static let defaultRadii: [Double] = [0.46, 0.58, 0.72, 0.88, 1.08, 1.32, 1.60, 1.94]
    private static let defaultLevelUpXP: [Int] = [34, 62, 96, 138, 188, 245, 310]

    public static func level(number: Int) -> DropLevel {
        let clamped = max(1, number)
        let seed = DailySeed.seed(for: .drop, level: clamped)
        return generate(id: "drop-level-\(clamped)", seed: seed, profile: profile(forLevel: clamped))
    }

    public static func daily(day: DayKey) -> DropLevel {
        let seed = DailySeed.seed(for: .drop, day: day)
        let profile = Profile(
            arenaWidth: 22.0,
            arenaDepth: 22.0,
            sectorCols: 4,
            sectorRows: 4,
            timeLimitSeconds: 120,
            hazardCount: 3
        )
        return generate(id: "drop-daily-\(day.isoString)", seed: seed, profile: profile)
    }

    public static func freePlay(difficulty: FreePlayDifficulty, seed: UInt64) -> DropLevel {
        let profile: Profile
        switch difficulty {
        case .easy:
            profile = Profile(
                arenaWidth: 19.0, arenaDepth: 19.0,
                sectorCols: 3, sectorRows: 3,
                timeLimitSeconds: 130, hazardCount: 0
            )
        case .medium:
            profile = Profile(
                arenaWidth: 22.0, arenaDepth: 22.0,
                sectorCols: 4, sectorRows: 4,
                timeLimitSeconds: 120, hazardCount: 3
            )
        case .hard:
            profile = Profile(
                arenaWidth: 24.0, arenaDepth: 24.0,
                sectorCols: 4, sectorRows: 4,
                timeLimitSeconds: 110, hazardCount: 6
            )
        }
        return generate(id: "drop-free-\(difficulty.rawValue)-\(seed)", seed: seed, profile: profile)
    }

    private static func profile(forLevel level: Int) -> Profile {
        switch level {
        case 1:
            return Profile(
                arenaWidth: 18.5, arenaDepth: 18.5,
                sectorCols: 3, sectorRows: 3,
                timeLimitSeconds: 125, hazardCount: 0
            )
        case 2 ... 3:
            return Profile(
                arenaWidth: 20.5, arenaDepth: 20.5,
                sectorCols: 4, sectorRows: 4,
                timeLimitSeconds: 125, hazardCount: 0
            )
        case 4 ... 6:
            return Profile(
                arenaWidth: 22.0, arenaDepth: 22.0,
                sectorCols: 4, sectorRows: 4,
                timeLimitSeconds: 120, hazardCount: 2
            )
        case 7 ... 10:
            return Profile(
                arenaWidth: 23.5, arenaDepth: 23.5,
                sectorCols: 4, sectorRows: 4,
                timeLimitSeconds: 115, hazardCount: 4
            )
        default:
            return Profile(
                arenaWidth: 25.0, arenaDepth: 25.0,
                sectorCols: 4, sectorRows: 4,
                timeLimitSeconds: 110, hazardCount: 6
            )
        }
    }

    private enum SectorFormation: CaseIterable {
        case denseMiniGrid
        case spiral
        case waveRibbon
        case pyramid3D
        case towerCluster
        case diamondCross
        case concentricRing
        case giantCore
    }

    private static func generate(id: String, seed: UInt64, profile: Profile) -> DropLevel {
        var rng = SeededGenerator(seed: seed)
        let halfW = profile.arenaWidth * 0.5
        let halfD = profile.arenaDepth * 0.5

        let holeStartX = 0.0
        let holeStartZ = 0.0

        let palette = Array([DropPropColor.blue, .coral, .mint, .amber, .indigo, .rose].shuffled(using: &rng))
        let targetSpec1 = (kind: DropPropKind.cube, color: palette[0], tier: 1)
        let targetSpec2 = (kind: DropPropKind.cylinder, color: palette[1], tier: 2)
        let targetSpec3 = (kind: DropPropKind.capsule, color: palette[2], tier: 3)
        let targetSpec4 = (kind: DropPropKind.cube, color: palette[3], tier: 4)

        var props: [DropProp] = []
        var nextID = 1

        func addProp(
            kind: DropPropKind,
            color: DropPropColor,
            tier: Int,
            x: Double,
            y: Double,
            z: Double,
            targetGroupID: Int? = nil,
            isHazard: Bool = false
        ) {
            guard let spec = tiers[tier] else { return }
            let h = (kind == .disc) ? spec.height * 0.44 : spec.height
            let r = isHazard ? 0.36 : spec.radius
            let m = isHazard ? 1.0 : spec.mass
            let pts = isHazard ? 0 : spec.points

            // Never spawn inside the small central hole start zone or outside walls.
            guard abs(x) <= halfW - r - 0.35, abs(z) <= halfD - r - 0.35 else { return }
            if hypot(x - holeStartX, z - holeStartZ) < (1.25 + r) { return }

            props.append(
                DropProp(
                    id: nextID,
                    kind: kind,
                    color: isHazard ? .hazard : color,
                    tier: tier,
                    x: x,
                    y: y,
                    z: z,
                    radius: r,
                    height: h,
                    mass: m,
                    points: pts,
                    targetGroupID: targetGroupID,
                    isHazard: isHazard
                )
            )
            nextID += 1
        }

        // Pack EVERY sector of the arena systematically so there are zero empty deserts!
        let usableW = profile.arenaWidth - 1.4
        let usableD = profile.arenaDepth - 1.4
        let sectorW = usableW / Double(profile.sectorCols)
        let sectorD = usableD / Double(profile.sectorRows)

        var sectors: [(cx: Double, cz: Double, dist: Double)] = []
        for r in 0 ..< profile.sectorRows {
            for c in 0 ..< profile.sectorCols {
                let cx = -usableW * 0.5 + (Double(c) + 0.5) * sectorW
                let cz = -usableD * 0.5 + (Double(r) + 0.5) * sectorD
                let d = hypot(cx, cz)
                // Skip exact dead-center cell on odd grids (3x3) so the hole spawns in a clean ring of pieces.
                if d < 0.8 { continue }
                sectors.append((cx, cz, d))
            }
        }
        // Sort inner sectors first (easy small food close to spawn) -> outer sectors (bigger prizes!).
        sectors.sort { $0.dist < $1.dist }

        let innerFormations: [SectorFormation] = [
            .denseMiniGrid, .spiral, .waveRibbon, .towerCluster, .pyramid3D, .denseMiniGrid,
        ]
        let outerFormations: [SectorFormation] = [
            .diamondCross, .concentricRing, .giantCore, .pyramid3D, .spiral, .towerCluster, .concentricRing, .giantCore,
        ]

        let innerCount = max(3, sectors.count / 2)
        var innerBag = innerFormations.shuffled(using: &rng)
        var outerBag = outerFormations.shuffled(using: &rng)

        for (idx, sector) in sectors.enumerated() {
            let isInner = idx < innerCount
            let formation: SectorFormation
            if isInner {
                if innerBag.isEmpty { innerBag = innerFormations.shuffled(using: &rng) }
                formation = innerBag.removeFirst()
            } else {
                if outerBag.isEmpty { outerBag = outerFormations.shuffled(using: &rng) }
                formation = outerBag.removeFirst()
            }

            let cx = sector.cx
            let cz = sector.cz
            let accentColor = palette[(idx + 2) % palette.count]

            switch formation {
            case .denseMiniGrid:
                // Tight 5x4 grid (20 tiny +1 pieces) — pure sweeping satisfaction!
                let cols = 5
                let rows = 4
                let step = 0.52
                let isTarget = (idx < 2)
                let kind: DropPropKind = isTarget ? targetSpec1.kind : (idx % 2 == 0 ? .disc : .sphere)
                let color = isTarget ? targetSpec1.color : accentColor
                let sp = tiers[1]!
                let y = (kind == .disc ? sp.height * 0.44 : sp.height) * 0.5
                for r in 0 ..< rows {
                    for c in 0 ..< cols {
                        let px = cx + (Double(c) - Double(cols - 1) * 0.5) * step
                        let pz = cz + (Double(r) - Double(rows - 1) * 0.5) * step
                        addProp(kind: kind, color: color, tier: 1, x: px, y: y, z: pz, targetGroupID: isTarget ? 1 : nil)
                    }
                }

            case .spiral:
                // 20-piece Archimedean spiral of Tier 1 around a Tier 2/3 centerpiece.
                let coreTier = isInner ? 2 : 3
                let coreSp = tiers[coreTier]!
                addProp(
                    kind: coreTier == 2 ? targetSpec2.kind : targetSpec3.kind,
                    color: coreTier == 2 ? targetSpec2.color : targetSpec3.color,
                    tier: coreTier,
                    x: cx, y: coreSp.height * 0.5, z: cz,
                    targetGroupID: coreTier
                )
                let sp1 = tiers[1]!
                let isTarget = (idx < 3)
                let k: DropPropKind = isTarget ? targetSpec1.kind : .capsule
                let col = isTarget ? targetSpec1.color : accentColor
                let count = 20
                let maxR = min(sectorW, sectorD) * 0.43
                for i in 0 ..< count {
                    let t = Double(i) / Double(count - 1)
                    let a = t * .pi * 3.6
                    let r = (coreSp.radius + 0.44) + t * max(0.6, maxR - coreSp.radius - 0.44)
                    addProp(
                        kind: k, color: col, tier: 1,
                        x: cx + cos(a) * r, y: sp1.height * 0.5, z: cz + sin(a) * r,
                        targetGroupID: isTarget ? 1 : nil
                    )
                }

            case .waveRibbon:
                // Double parallel sine wave of 20 tiny +1 pieces!
                let rot = Double.random(in: 0 ... .pi, using: &rng)
                let cosR = cos(rot), sinR = sin(rot)
                let len = min(sectorW, sectorD) * 0.86
                let sp1 = tiers[1]!
                let colA = palette[(idx + 1) % palette.count]
                let colB = palette[(idx + 4) % palette.count]
                for row in 0 ..< 2 {
                    let laneShift = (row == 0 ? -0.34 : 0.34)
                    for i in 0 ..< 10 {
                        let u = (Double(i) / 9.0 - 0.5) * len
                        let v = sin(Double(i) * 0.85) * 0.55 + laneShift
                        let px = cx + u * cosR - v * sinR
                        let pz = cz + u * sinR + v * cosR
                        addProp(
                            kind: row == 0 ? .sphere : .disc,
                            color: row == 0 ? colA : colB,
                            tier: 1,
                            x: px, y: sp1.height * 0.45, z: pz
                        )
                    }
                }

            case .pyramid3D:
                // 3x3 -> 2x2 -> 1 real 3D rigid-body cube pyramid (14 cubes) + corner Tier 1 accents.
                let tier = isInner ? 1 : 2
                let sp = tiers[tier]!
                let side = sp.radius * 1.48
                let step = side + 0.04
                let baseN = (tier == 1) ? 3 : 2
                let useTarget = (tier == 1 && idx < 4)
                let col = useTarget ? targetSpec1.color : accentColor
                for layer in 0 ..< baseN {
                    let n = baseN - layer
                    let py = sp.height * 0.5 + Double(layer) * (sp.height + 0.015)
                    for rx in 0 ..< n {
                        for rz in 0 ..< n {
                            let px = cx + (Double(rx) - Double(n - 1) * 0.5) * step
                            let pz = cz + (Double(rz) - Double(n - 1) * 0.5) * step
                            addProp(
                                kind: .cube, color: col, tier: tier,
                                x: px, y: py, z: pz,
                                targetGroupID: useTarget ? 1 : nil
                            )
                        }
                    }
                }
                // Surround base with 8 tiny +1 spheres so even Size 1 can chip at it!
                let sp1 = tiers[1]!
                let ringR = step * Double(baseN) * 0.65 + 0.45
                for i in 0 ..< 8 {
                    let a = (Double(i) / 8.0) * .pi * 2.0
                    addProp(
                        kind: .sphere, color: palette[(idx + 3) % palette.count], tier: 1,
                        x: cx + cos(a) * ringR, y: sp1.height * 0.5, z: cz + sin(a) * ringR
                    )
                }

            case .towerCluster:
                // 4 vertical cylinder stacks (each 4 high = 16 rigid pieces!) arranged in a neat square!
                let tier = isInner ? 1 : 2
                let sp = tiers[tier]!
                let stackH = (tier == 1) ? 5 : 4
                let offset = sp.radius * 2.6 + 0.35
                let isTarget = (tier == 2)
                let col = isTarget ? targetSpec2.color : accentColor
                let spots = [(-offset, -offset), (offset, -offset), (-offset, offset), (offset, offset)]
                for (ox, oz) in spots {
                    for layer in 0 ..< stackH {
                        let py = sp.height * 0.5 + Double(layer) * (sp.height + 0.015)
                        addProp(
                            kind: .cylinder, color: col, tier: tier,
                            x: cx + ox, y: py, z: cz + oz,
                            targetGroupID: isTarget ? 2 : nil
                        )
                    }
                }

            case .diamondCross:
                // Crisp X / + cross of Tier 2 cylinders & Tier 1 cubes radiating from a Tier 3 pyramid!
                let sp3 = tiers[3]!
                addProp(
                    kind: targetSpec3.kind, color: targetSpec3.color, tier: 3,
                    x: cx, y: sp3.height * 0.5, z: cz, targetGroupID: 3
                )
                let sp2 = tiers[2]!
                let sp1 = tiers[1]!
                let arms = [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)]
                for (ax, az) in arms {
                    addProp(
                        kind: targetSpec2.kind, color: targetSpec2.color, tier: 2,
                        x: cx + ax * 1.15, y: sp2.height * 0.5, z: cz + az * 1.15,
                        targetGroupID: 2
                    )
                    addProp(
                        kind: .cube, color: accentColor, tier: 1,
                        x: cx + ax * 1.85, y: sp1.height * 0.5, z: cz + az * 1.85
                    )
                    addProp(
                        kind: .cube, color: accentColor, tier: 1,
                        x: cx + ax * 2.32, y: sp1.height * 0.5, z: cz + az * 2.32
                    )
                }

            case .concentricRing:
                // Tier 4 target centerpiece inside a double ring of Tier 2 + Tier 1 pieces!
                let sp4 = tiers[4]!
                addProp(
                    kind: targetSpec4.kind, color: targetSpec4.color, tier: 4,
                    x: cx, y: sp4.height * 0.5, z: cz, targetGroupID: 4
                )
                let sp2 = tiers[2]!
                for i in 0 ..< 6 {
                    let a = (Double(i) / 6.0) * .pi * 2.0
                    let isTarget2 = (i % 2 == 0)
                    addProp(
                        kind: isTarget2 ? targetSpec2.kind : .disc,
                        color: isTarget2 ? targetSpec2.color : accentColor,
                        tier: 2,
                        x: cx + cos(a) * 1.48, y: sp2.height * 0.45, z: cz + sin(a) * 1.48,
                        targetGroupID: isTarget2 ? 2 : nil
                    )
                }
                let sp1 = tiers[1]!
                for i in 0 ..< 10 {
                    let a = (Double(i) / 10.0) * .pi * 2.0 + 0.15
                    addProp(
                        kind: .sphere, color: palette[(idx + 4) % palette.count], tier: 1,
                        x: cx + cos(a) * 2.18, y: sp1.height * 0.5, z: cz + sin(a) * 2.18
                    )
                }

            case .giantCore:
                // Massive Tier 5 cylinder flanked by Tier 3 targets & Tier 2/1 orbiters!
                let sp5 = tiers[5]!
                addProp(
                    kind: .cylinder, color: palette[(idx + 5) % palette.count], tier: 5,
                    x: cx, y: sp5.height * 0.5, z: cz
                )
                let sp3 = tiers[3]!
                for i in 0 ..< 4 {
                    let a = (Double(i) / 4.0) * .pi * 2.0 + 0.4
                    let isTarget3 = (i < 2)
                    addProp(
                        kind: isTarget3 ? targetSpec3.kind : .cube,
                        color: isTarget3 ? targetSpec3.color : accentColor,
                        tier: 3,
                        x: cx + cos(a) * 1.88, y: sp3.height * 0.5, z: cz + sin(a) * 1.88,
                        targetGroupID: isTarget3 ? 3 : nil
                    )
                }
                let sp1 = tiers[1]!
                for i in 0 ..< 8 {
                    let a = (Double(i) / 8.0) * .pi * 2.0
                    addProp(
                        kind: .disc, color: palette[(idx + 1) % palette.count], tier: 1,
                        x: cx + cos(a) * 2.35, y: sp1.height * 0.25, z: cz + sin(a) * 2.35
                    )
                }
            }
        }

        // Add an inviting ring of 12 tiny +1 pieces right around the player's spawn (radius ~2.0)
        // so you start sweeping within 0.3 seconds of moving!
        let sp1 = tiers[1]!
        for i in 0 ..< 12 {
            let a = (Double(i) / 12.0) * .pi * 2.0
            let px = cos(a) * 1.95
            let pz = sin(a) * 1.95
            let tooClose = props.contains { hypot($0.x - px, $0.z - pz) < ($0.radius + sp1.radius + 0.16) }
            if !tooClose {
                addProp(
                    kind: .disc,
                    color: palette[4],
                    tier: 1,
                    x: px,
                    y: sp1.height * 0.22,
                    z: pz
                )
            }
        }

        // Dark hazard spheres (-8s penalty) placed cleanly in gaps on Level 4+
        for _ in 0 ..< profile.hazardCount {
            for _ in 0 ..< 80 {
                let hx = Double.random(in: -(halfW - 1.8) ... (halfW - 1.8), using: &rng)
                let hz = Double.random(in: -(halfD - 1.8) ... (halfD - 1.8), using: &rng)
                if hypot(hx, hz) < 3.6 { continue }
                let clear = props.allSatisfy { hypot($0.x - hx, $0.z - hz) > ($0.radius + 0.85) }
                if clear {
                    addProp(
                        kind: .sphere, color: .hazard, tier: 1,
                        x: hx, y: 0.36, z: hz, isHazard: true
                    )
                    break
                }
            }
        }

        // Build target list from spawned target props
        var targets: [DropTargetGoal] = []
        let specsByGroup: [(Int, DropPropKind, DropPropColor, Int)] = [
            (1, targetSpec1.kind, targetSpec1.color, targetSpec1.tier),
            (2, targetSpec2.kind, targetSpec2.color, targetSpec2.tier),
            (3, targetSpec3.kind, targetSpec3.color, targetSpec3.tier),
            (4, targetSpec4.kind, targetSpec4.color, targetSpec4.tier),
        ]
        for (gid, kind, color, tier) in specsByGroup {
            let count = props.filter { $0.targetGroupID == gid }.count
            if count > 0 {
                targets.append(DropTargetGoal(id: gid, kind: kind, color: color, tier: tier, count: count))
            }
        }

        // Calibrate XP thresholds so reaching the biggest targets is hard but always 100% possible.
        var xpThresholds = defaultLevelUpXP
        var level = DropLevel(
            id: id,
            arenaWidth: profile.arenaWidth,
            arenaDepth: profile.arenaDepth,
            timeLimitSeconds: profile.timeLimitSeconds,
            sizeRadii: defaultRadii,
            pointsPerLevelUp: xpThresholds,
            holeStartX: holeStartX,
            holeStartZ: holeStartZ,
            targets: targets,
            props: props
        )

        if !level.isGrowthCompletable {
            for scale in [0.85, 0.72, 0.60, 0.48, 0.38] {
                xpThresholds = defaultLevelUpXP.map { max(12, Int(Double($0) * scale)) }
                let candidate = DropLevel(
                    id: id,
                    arenaWidth: profile.arenaWidth,
                    arenaDepth: profile.arenaDepth,
                    timeLimitSeconds: profile.timeLimitSeconds,
                    sizeRadii: defaultRadii,
                    pointsPerLevelUp: xpThresholds,
                    holeStartX: holeStartX,
                    holeStartZ: holeStartZ,
                    targets: targets,
                    props: props
                )
                if candidate.isGrowthCompletable {
                    level = candidate
                    break
                }
            }
        }

        return level
    }
}
