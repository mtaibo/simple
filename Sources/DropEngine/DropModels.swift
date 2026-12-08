import Foundation

public enum DropPropKind: String, CaseIterable, Codable, Sendable, Hashable {
    case cube
    case cylinder
    case sphere
    case capsule
    case pyramid
    case disc
}

public enum DropPropColor: Int, CaseIterable, Codable, Sendable, Hashable {
    case coral = 0
    case blue = 1
    case mint = 2
    case amber = 3
    case indigo = 4
    case rose = 5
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
        }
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
        props: [DropProp]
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
