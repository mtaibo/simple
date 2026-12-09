import Foundation

public enum DropPropKind: String, CaseIterable, Codable, Sendable, Hashable {
    case cube
    case cylinder
    case sphere
    case capsule
    case pyramid
    case disc
    case ring
    case bar

    /// Goal shapes, each in a single size: small cube, cylinder, capsule and big sphere.
    /// Filler never uses them, so what the goal strip shows is unmistakable on the map.
    public static let goalKinds: [DropPropKind] = [.cube, .cylinder, .capsule, .sphere]

    /// Every shape has its own color, in the world and in the goal strip.
    public var signatureColor: DropPropColor {
        switch self {
        case .cube: .blue
        case .cylinder: .coral
        case .capsule: .mint
        case .sphere: .amber
        case .disc: .indigo
        case .ring: .rose
        case .bar: .teal
        case .pyramid: .lime
        }
    }

    /// Rolls if nudged: gets rolling friction so it doesn't roll forever.
    public var isRound: Bool {
        self == .sphere || self == .capsule || self == .cylinder
    }
}

public enum DropPropColor: Int, CaseIterable, Codable, Sendable, Hashable {
    case coral = 0
    case blue = 1
    case mint = 2
    case amber = 3
    case indigo = 4
    case rose = 5
    case teal = 6
    case lime = 7
    case hazard = 99
}

public struct DropTargetGoal: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let kind: DropPropKind
    public let color: DropPropColor
    public let tier: Int
    public let count: Int

    public init(id: Int, kind: DropPropKind, color: DropPropColor, tier: Int, count: Int) {
        self.id = id
        self.kind = kind
        self.color = color
        self.tier = tier
        self.count = count
    }
}

public struct DropProp: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let kind: DropPropKind
    public let color: DropPropColor
    public let tier: Int
    public let x: Double
    public let y: Double
    public let z: Double
    public let radius: Double
    public let height: Double
    public let mass: Double
    public let points: Int
    public let targetGroupID: Int?
    public let isHazard: Bool

    public init(
        id: Int,
        kind: DropPropKind,
        color: DropPropColor,
        tier: Int,
        x: Double,
        y: Double,
        z: Double,
        radius: Double,
        height: Double,
        mass: Double,
        points: Int,
        targetGroupID: Int? = nil,
        isHazard: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.color = color
        self.tier = tier
        self.x = x
        self.y = y
        self.z = z
        self.radius = radius
        self.height = height
        self.mass = mass
        self.points = points
        self.targetGroupID = targetGroupID
        self.isHazard = isHazard
    }
    public var physicalFitRadius: Double {
        switch kind {
        case .cube:
            // Matches cube side = radius * 1.48 -> 2D circumradius = 1.48 * sqrt(2) / 2 ≈ 1.0465 * r
            return radius * 1.05
        case .cylinder:
            return radius * 0.94
        case .disc:
            return radius * 0.96
        case .sphere:
            return radius * 0.94
        case .capsule:
            // Matches SCNCapsule(capRadius: r * 0.68, height: max(h * 1.1, r * 1.65)) -> half-length when tipped
            return max(height * 0.55, radius * 0.83)
        case .pyramid:
            return radius * 0.98
        case .ring:
            return radius * 0.97
        case .bar:
            // Box of length 2r and width 0.62r lying flat -> half-diagonal ≈ 1.047r
            return radius * 1.05
        }
    }

    /// Smallest cross-section: a long piece can go in end-first or tilted once this fits, even if
    /// `physicalFitRadius` (lying flat) doesn't. The rim physics decides whether it actually drops.
    public var narrowFitRadius: Double {
        switch kind {
        case .capsule: radius * 0.70
        case .bar: radius * 0.45
        default: physicalFitRadius
        }
    }
}

/// The arena's shape: a grid of square sectors, some of them closed, centered on the origin.
/// Walls follow the outline of the open sectors (rectangle, octagon, L, T, U, cross…).
public struct DropArenaLayout: Codable, Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    public let cellSize: Double
    /// Row-major, row 0 at the most negative z.
    public let open: [Bool]

    public init(columns: Int, rows: Int, cellSize: Double, open: [Bool]) {
        self.columns = columns
        self.rows = rows
        self.cellSize = cellSize
        self.open = open
    }

    public static func full(columns: Int, rows: Int, cellSize: Double) -> DropArenaLayout {
        DropArenaLayout(columns: columns, rows: rows, cellSize: cellSize, open: Array(repeating: true, count: columns * rows))
    }

    public var width: Double { Double(columns) * cellSize }
    public var depth: Double { Double(rows) * cellSize }
    public var isRectangle: Bool { open.allSatisfy { $0 } }

    public func isOpen(column: Int, row: Int) -> Bool {
        column >= 0 && column < columns && row >= 0 && row < rows && open[row * columns + column]
    }

    public func center(column: Int, row: Int) -> (x: Double, z: Double) {
        ((Double(column) + 0.5) * cellSize - width * 0.5, (Double(row) + 0.5) * cellSize - depth * 0.5)
    }

    public func cell(x: Double, z: Double) -> (column: Int, row: Int) {
        (Int(floor((x + width * 0.5) / cellSize)), Int(floor((z + depth * 0.5) / cellSize)))
    }

    public func isOpen(x: Double, z: Double) -> Bool {
        let c = cell(x: x, z: z)
        return isOpen(column: c.column, row: c.row)
    }

    /// The point is inside the open area with at least `margin` to every wall (checked on the
    /// point and its eight neighbors at that distance).
    public func contains(x: Double, z: Double, margin: Double) -> Bool {
        let d = margin * 0.7071
        let probes = [(0.0, 0.0), (margin, 0), (-margin, 0), (0, margin), (0, -margin), (d, d), (d, -d), (-d, d), (-d, -d)]
        return probes.allSatisfy { isOpen(x: x + $0.0, z: z + $0.1) }
    }
}

public struct DropLevel: Codable, Equatable, Sendable {
    /// Maximum ratio of `prop.physicalFitRadius / holeRadius` allowed to fall into the hole.
    /// Shared by both the level growth validator and the 3D physics controller.
    public static let holeFitRatio: Double = 0.90

    public let id: String
    public let arenaWidth: Double
    public let arenaDepth: Double
    public let timeLimitSeconds: Int
    /// Physical hole radius at Size 1, Size 2, Size 3, ...
    public let sizeRadii: [Double]
    /// XP points required to advance from Size 1→2, Size 2→3, ...
    public let pointsPerLevelUp: [Int]
    public let holeStartX: Double
    public let holeStartZ: Double
    public let targets: [DropTargetGoal]
    public let props: [DropProp]
    public let layout: DropArenaLayout

    public init(
        id: String,
        arenaWidth: Double,
        arenaDepth: Double,
        timeLimitSeconds: Int,
        sizeRadii: [Double],
        pointsPerLevelUp: [Int],
        holeStartX: Double,
        holeStartZ: Double,
        targets: [DropTargetGoal],
        props: [DropProp],
        layout: DropArenaLayout? = nil
    ) {
        self.id = id
        self.arenaWidth = arenaWidth
        self.arenaDepth = arenaDepth
        self.timeLimitSeconds = timeLimitSeconds
        self.sizeRadii = sizeRadii
        self.pointsPerLevelUp = pointsPerLevelUp
        self.holeStartX = holeStartX
        self.holeStartZ = holeStartZ
        self.targets = targets
        self.props = props
        self.layout = layout ?? .full(columns: 1, rows: 1, cellSize: max(arenaWidth, arenaDepth))
    }

    public var totalTargetItems: Int {
        targets.reduce(0) { $0 + $1.count }
    }

    public var hazardProps: [DropProp] {
        props.filter(\.isHazard)
    }

    /// Verifies that eating available props from Size 1 upward earns enough XP to reach
    /// the size needed to physically swallow every target prop on the map.
    public var isGrowthCompletable: Bool {
        guard !targets.isEmpty, !sizeRadii.isEmpty else { return false }
        var sizeIndex = 0
        var xp = 0
        var eatenIDs: Set<Int> = []
        let edible = props.filter { !$0.isHazard }

        var progressed = true
        while progressed {
            progressed = false
            let currentRadius = sizeRadii[min(sizeIndex, sizeRadii.count - 1)]
            let maxFitRadius = currentRadius * Self.holeFitRatio
            for prop in edible where !eatenIDs.contains(prop.id) && prop.physicalFitRadius <= maxFitRadius {
                eatenIDs.insert(prop.id)
                xp += prop.points
                progressed = true
                while sizeIndex < pointsPerLevelUp.count && xp >= pointsPerLevelUp[sizeIndex] {
                    xp -= pointsPerLevelUp[sizeIndex]
                    sizeIndex += 1
                }
            }
        }

        let targetIDs = Set(edible.filter { $0.targetGroupID != nil }.map(\.id))
        return targetIDs.isSubset(of: eatenIDs)
    }
}
