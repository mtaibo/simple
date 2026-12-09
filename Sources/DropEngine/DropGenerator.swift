import Foundation
import SimpleCore

public enum DropGenerator {
    private enum ArenaShape: CaseIterable {
        case full, octagon, lShape, tShape, uShape
    }

    private struct Profile {
        let columns: Int
        let rows: Int
        let shapes: [ArenaShape]
        let timeLimitSeconds: Int
        let hazardCount: Int
    }

    /// Sector side: small enough that formations nearly touch, so the map reads as full.
    private static let cellSize = 4.8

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
        let profile = Profile(columns: 4, rows: 4, shapes: [.octagon, .lShape, .tShape, .uShape],
                              timeLimitSeconds: 120, hazardCount: 3)
        return generate(id: "drop-daily-\(day.isoString)", seed: seed, profile: profile)
    }

    public static func freePlay(difficulty: FreePlayDifficulty, seed: UInt64) -> DropLevel {
        let profile: Profile = switch difficulty {
        case .easy:
            Profile(columns: 3, rows: 4, shapes: [.full, .lShape], timeLimitSeconds: 130, hazardCount: 0)
        case .medium:
            Profile(columns: 4, rows: 4, shapes: [.octagon, .lShape, .tShape, .uShape], timeLimitSeconds: 120, hazardCount: 3)
        case .hard:
            Profile(columns: 4, rows: 5, shapes: [.octagon, .lShape, .tShape, .uShape], timeLimitSeconds: 115, hazardCount: 6)
        }
        return generate(id: "drop-free-\(difficulty.rawValue)-\(seed)", seed: seed, profile: profile)
    }

    private static func profile(forLevel level: Int) -> Profile {
        switch level {
        case 1:
            Profile(columns: 3, rows: 3, shapes: [.full], timeLimitSeconds: 125, hazardCount: 0)
        case 2 ... 3:
            Profile(columns: 3, rows: 4, shapes: [.full], timeLimitSeconds: 125, hazardCount: 0)
        case 4 ... 6:
            Profile(columns: 4, rows: 4, shapes: [.full, .octagon, .lShape], timeLimitSeconds: 120, hazardCount: 2)
        case 7 ... 10:
            Profile(columns: 4, rows: 4 + level % 2, shapes: [.octagon, .lShape, .tShape, .uShape],
                    timeLimitSeconds: 115, hazardCount: 4)
        default:
            Profile(columns: 4, rows: 5, shapes: [.octagon, .lShape, .tShape, .uShape],
                    timeLimitSeconds: 115, hazardCount: 6)
        }
    }

    /// Open sectors for a shape, randomly mirrored. Every shape stays connected.
    private static func layout(_ profile: Profile, rng: inout SeededGenerator) -> DropArenaLayout {
        let cols = profile.columns, rows = profile.rows
        let shape = profile.shapes.randomElement(using: &rng) ?? .full
        let flipX = Bool.random(using: &rng), flipZ = Bool.random(using: &rng)
        var open = [Bool](repeating: true, count: cols * rows)
        for r in 0 ..< rows {
            for c in 0 ..< cols {
                let x = flipX ? cols - 1 - c : c
                let z = flipZ ? rows - 1 - r : r
                let closed: Bool = switch shape {
                case .full: false
                case .octagon: (x == 0 || x == cols - 1) && (z == 0 || z == rows - 1)
                case .lShape: x >= cols - cols / 2 && z >= rows - rows / 2
                case .tShape: (x == 0 || x == cols - 1) && z < rows / 2
                case .uShape: x > 0 && x < cols - 1 && z >= rows - max(1, rows / 2 - 1)
                }
                open[r * cols + c] = !closed
            }
        }
        return DropArenaLayout(columns: cols, rows: rows, cellSize: cellSize, open: open)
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
        let arena = layout(profile, rng: &rng)
        let arenaWidth = arena.width
        let arenaDepth = arena.depth

        // The hole starts in the open sector nearest the middle, which keeps only the welcome ring.
        var spawnCell = (column: 0, row: 0)
        var bestDistance = Double.infinity
        for r in 0 ..< arena.rows {
            for c in 0 ..< arena.columns where arena.isOpen(column: c, row: r) {
                let center = arena.center(column: c, row: r)
                let d = hypot(center.x, center.z)
                if d < bestDistance - 0.01 {
                    bestDistance = d
                    spawnCell = (c, r)
                }
            }
        }
        let holeStartX = arena.center(column: spawnCell.column, row: spawnCell.row).x
        let holeStartZ = arena.center(column: spawnCell.column, row: spawnCell.row).z

        let palette = Array([DropPropColor.blue, .coral, .mint, .amber, .indigo, .rose].shuffled(using: &rng))
        let targetSpec1 = (kind: DropPropKind.cube, color: palette[0], tier: 1)
        let targetSpec2 = (kind: DropPropKind.cylinder, color: palette[1], tier: 2)
        let targetSpec3 = (kind: DropPropKind.capsule, color: palette[2], tier: 3)
        let targetSpec4 = (kind: DropPropKind.sphere, color: palette[3], tier: 4)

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
            let h: Double = switch kind {
            case .disc: spec.height * 0.44
            case .ring, .bar: spec.height * 0.42
            default: spec.height
            }
            let r = isHazard ? 0.36 : spec.radius
            let m = isHazard ? 1.0 : spec.mass
            let pts = isHazard ? 0 : spec.points

            // Never spawn inside the hole's start zone, near a wall or on top of another piece.
            guard arena.contains(x: x, z: z, margin: r + 0.3) else { return }
            if hypot(x - holeStartX, z - holeStartZ) < (1.25 + r) { return }
            let footprint = r * 1.05
            for other in props where abs(other.y - y) < (other.height + h) * 0.5 {
                if hypot(other.x - x, other.z - z) < (other.radius * 1.05 + footprint) * 0.92 { return }
            }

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

        // A formation in every open sector except the spawn one.
        let sectorW = cellSize
        let sectorD = cellSize
        var sectors: [(cx: Double, cz: Double, dist: Double)] = []
        for r in 0 ..< arena.rows {
            for c in 0 ..< arena.columns where arena.isOpen(column: c, row: r) {
                if c == spawnCell.column && r == spawnCell.row { continue }
                let center = arena.center(column: c, row: r)
                sectors.append((center.x, center.z, hypot(center.x - holeStartX, center.z - holeStartZ)))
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
                let kind: DropPropKind = isTarget ? targetSpec1.kind : (idx % 2 == 0 ? .disc : .ring)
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
                let k: DropPropKind = isTarget ? targetSpec1.kind : .ring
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
                            kind: row == 0 ? .ring : .disc,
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
                let baseN = (tier == 1) ? 3 : 2
                // Small cubes are a goal shape: the small pyramid is always goal cubes, the big one is
                // built from filler discs so it never looks like a goal.
                let useTarget = (tier == 1)
                let col = useTarget ? targetSpec1.color : accentColor
                let blockKind: DropPropKind = useTarget ? .cube : .disc
                // Cubes are 1.48r wide, discs 1.92r: space each so nothing overlaps at spawn.
                let step = (useTarget ? sp.radius * 1.48 : sp.radius * 1.92) + 0.05
                for layer in 0 ..< baseN {
                    let n = baseN - layer
                    let py = sp.height * 0.5 + Double(layer) * (sp.height + 0.015)
                    for rx in 0 ..< n {
                        for rz in 0 ..< n {
                            let px = cx + (Double(rx) - Double(n - 1) * 0.5) * step
                            let pz = cz + (Double(rz) - Double(n - 1) * 0.5) * step
                            let layerY = useTarget ? py : sp.height * 0.22 + Double(layer) * (sp.height * 0.44 + 0.015)
                            addProp(
                                kind: blockKind, color: col, tier: tier,
                                x: px, y: layerY, z: pz,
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
                        kind: .ring, color: palette[(idx + 3) % palette.count], tier: 1,
                        x: cx + cos(a) * ringR, y: sp1.height * 0.2, z: cz + sin(a) * ringR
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
                let towerKind: DropPropKind = isTarget ? .cylinder : .disc
                let layerH = isTarget ? sp.height : sp.height * 0.44
                let spots = [(-offset, -offset), (offset, -offset), (-offset, offset), (offset, offset)]
                for (ox, oz) in spots {
                    for layer in 0 ..< stackH {
                        let py = layerH * 0.5 + Double(layer) * (layerH + 0.015)
                        addProp(
                            kind: towerKind, color: col, tier: tier,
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
                        kind: .disc, color: accentColor, tier: 1,
                        x: cx + ax * 1.85, y: sp1.height * 0.22, z: cz + az * 1.85
                    )
                    addProp(
                        kind: .bar, color: accentColor, tier: 1,
                        x: cx + ax * 2.40, y: sp1.height * 0.21, z: cz + az * 2.40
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
                        kind: .ring, color: palette[(idx + 4) % palette.count], tier: 1,
                        x: cx + cos(a) * 2.18, y: sp1.height * 0.2, z: cz + sin(a) * 2.18
                    )
                }

            case .giantCore:
                // Massive Tier 5 cylinder flanked by Tier 3 targets & Tier 2/1 orbiters!
                let sp5 = tiers[5]!
                addProp(
                    kind: .disc, color: palette[(idx + 5) % palette.count], tier: 5,
                    x: cx, y: sp5.height * 0.22, z: cz
                )
                let sp3 = tiers[3]!
                for i in 0 ..< 4 {
                    let a = (Double(i) / 4.0) * .pi * 2.0 + 0.4
                    let isTarget3 = (i < 2)
                    addProp(
                        kind: isTarget3 ? targetSpec3.kind : .bar,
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
            let px = holeStartX + cos(a) * 1.95
            let pz = holeStartZ + sin(a) * 1.95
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

        // The spawn sector has no formation: an inner ring and four small corner clusters fill it.
        for i in 0 ..< 10 {
            let a = (Double(i) / 10.0) * .pi * 2.0 + 0.3
            addProp(kind: .ring, color: .rose, tier: 1,
                    x: holeStartX + cos(a) * 1.5, y: sp1.height * 0.21, z: holeStartZ + sin(a) * 1.5)
        }
        for (sx, sz) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
            for (ox, oz) in [(0.0, 0.0), (-0.5, 0.0), (0.0, -0.5)] {
                addProp(kind: .cube, color: .blue, tier: 1,
                        x: holeStartX + sx * (1.85 + ox), y: sp1.height * 0.5, z: holeStartZ + sz * (1.85 + oz))
            }
        }

        // Paths of small pieces along the borders between open sectors: the formations read as blocks
        // of a composed map instead of piles scattered on an empty floor.
        let pathTier = tiers[1]!
        let pathStep = 0.95
        let inset = 0.5
        for r in 0 ..< arena.rows {
            for c in 0 ..< arena.columns where arena.isOpen(column: c, row: r) {
                let center = arena.center(column: c, row: r)
                if arena.isOpen(column: c + 1, row: r) {
                    let x = center.x + cellSize * 0.5
                    var z = center.z - cellSize * 0.5 + inset
                    while z <= center.z + cellSize * 0.5 - inset {
                        addProp(kind: .ring, color: .rose, tier: 1, x: x, y: pathTier.height * 0.21, z: z)
                        z += pathStep
                    }
                }
                if arena.isOpen(column: c, row: r + 1) {
                    let z = center.z + cellSize * 0.5
                    var x = center.x - cellSize * 0.5 + inset
                    while x <= center.x + cellSize * 0.5 - inset {
                        addProp(kind: .bar, color: .teal, tier: 1, x: x, y: pathTier.height * 0.21, z: z)
                        x += pathStep
                    }
                }
            }
        }

        // Dark hazard spheres (-8s penalty) placed cleanly in gaps on Level 4+
        for _ in 0 ..< profile.hazardCount {
            for _ in 0 ..< 80 {
                let hx = Double.random(in: -(arenaWidth * 0.5 - 1.8) ... (arenaWidth * 0.5 - 1.8), using: &rng)
                let hz = Double.random(in: -(arenaDepth * 0.5 - 1.8) ... (arenaDepth * 0.5 - 1.8), using: &rng)
                guard arena.contains(x: hx, z: hz, margin: 1.0) else { continue }
                if hypot(hx - holeStartX, hz - holeStartZ) < 3.6 { continue }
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

        // One color per shape, and every goal-shaped piece counts for its goal.
        let groupOfKind: [DropPropKind: Int] = [
            targetSpec1.kind: 1, targetSpec2.kind: 2, targetSpec3.kind: 3, targetSpec4.kind: 4,
        ]
        props = props.map { prop in
            let group = prop.isHazard ? nil : groupOfKind[prop.kind]
            return DropProp(
                id: prop.id, kind: prop.kind, color: prop.isHazard ? .hazard : prop.kind.signatureColor,
                tier: prop.tier, x: prop.x, y: prop.y, z: prop.z, radius: prop.radius, height: prop.height,
                mass: prop.mass, points: prop.points, targetGroupID: group, isHazard: prop.isHazard
            )
        }

        // Build target list from spawned target props
        var targets: [DropTargetGoal] = []
        let specsByGroup: [(Int, DropPropKind, DropPropColor, Int)] = [
            (1, targetSpec1.kind, targetSpec1.kind.signatureColor, targetSpec1.tier),
            (2, targetSpec2.kind, targetSpec2.kind.signatureColor, targetSpec2.tier),
            (3, targetSpec3.kind, targetSpec3.kind.signatureColor, targetSpec3.tier),
            (4, targetSpec4.kind, targetSpec4.kind.signatureColor, targetSpec4.tier),
        ]
        for (gid, kind, color, tier) in specsByGroup {
            let available = props.filter { $0.targetGroupID == gid }.count
            // Small goal shapes ask for most of them, not all: no hunting the last lost cube.
            // The few big ones (capsules, spheres) are all needed.
            let count = tier <= 2 ? min(available, max(1, Int(Double(available) * 0.7)), tier == 1 ? 30 : 20) : available
            if count > 0 {
                targets.append(DropTargetGoal(id: gid, kind: kind, color: color, tier: tier, count: count))
            }
        }

        // Calibrate XP thresholds so reaching the biggest targets is hard but always 100% possible.
        var xpThresholds = defaultLevelUpXP
        var level = DropLevel(
            id: id,
            arenaWidth: arenaWidth,
            arenaDepth: arenaDepth,
            timeLimitSeconds: profile.timeLimitSeconds,
            sizeRadii: defaultRadii,
            pointsPerLevelUp: xpThresholds,
            holeStartX: holeStartX,
            holeStartZ: holeStartZ,
            targets: targets,
            props: props,
            layout: arena
        )

        if !level.isGrowthCompletable {
            for scale in [0.85, 0.72, 0.60, 0.48, 0.38] {
                xpThresholds = defaultLevelUpXP.map { max(12, Int(Double($0) * scale)) }
                let candidate = DropLevel(
                    id: id,
                    arenaWidth: arenaWidth,
                    arenaDepth: arenaDepth,
                    timeLimitSeconds: profile.timeLimitSeconds,
                    sizeRadii: defaultRadii,
                    pointsPerLevelUp: xpThresholds,
                    holeStartX: holeStartX,
                    holeStartZ: holeStartZ,
                    targets: targets,
                    props: props,
                    layout: arena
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
