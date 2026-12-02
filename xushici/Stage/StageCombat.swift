//
//  StageCombat.swift
//  xushici
//
//  Shared combat vocabulary for the paper-doll stage.
//  Simulation, gestures, and visuals all speak these types.
//

import Foundation
import simd

enum StageSkill: String, CaseIterable, Identifiable, Hashable, Sendable {
    case heavenSlash
    case blueOrb
    case redOrb
    case purpleOrb

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heavenSlash: baseEffect.title
        case .blueOrb: "蓝引力核"
        case .redOrb: "红斥力核"
        case .purpleOrb: "紫气浪"
        }
    }

    var effectName: String {
        switch self {
        case .heavenSlash: "刀锋扫击"
        case .blueOrb: "牵引"
        case .redOrb: "斥退"
        case .purpleOrb: "击飞"
        }
    }

    var seal: String {
        switch self {
        case .heavenSlash: "斩"
        case .blueOrb: "蓝"
        case .redOrb: "赤"
        case .purpleOrb: "紫"
        }
    }

    var gesture: String {
        switch self {
        case .heavenSlash: "右食指挥斩"
        case .blueOrb: "左手捏合"
        case .redOrb: "右手捏合"
        case .purpleOrb: "双掌前推"
        }
    }

    /// Base visuals; future upgrades can select a different effect without changing skill IDs.
    var baseEffect: EffectID {
        switch self {
        case .heavenSlash: .heavenSplitter
        case .blueOrb: .animeEnergyAttract
        case .redOrb: .animeEnergyRepulse
        case .purpleOrb: .animeEnergyBerserkAirwaveShell
        }
    }

    var damageKind: PaperDamageKind {
        switch self {
        case .heavenSlash: .slash
        case .blueOrb: .pull
        case .redOrb: .knockdown
        case .purpleOrb: .launch
        }
    }
}

/// What the hit means. The doll's pose is chosen from this, not from the skill name.
enum PaperDamageKind: String, Hashable, Sendable {
    case slash
    case knockdown
    case pull
    case launch
}

enum PaperReaction: String, Hashable, Sendable {
    case none
    /// Sharp lean away from the hit, then recover. Opening of a knockdown.
    case leanBack
    /// Fall onto the back after a repulsion hit or a lethal pull.
    case knockdown
    /// Thrown off the ground. Purple orbs.
    case launch
    /// Dragged toward the blue core.
    case pull
    /// A lethally cut doll awaiting transfer to the fragment effect.
    case cutFall
}

struct StagePlayerPose: Equatable, Sendable {
    var feet: SIMD3<Float>
    var forward: SIMD3<Float>
    var head: SIMD3<Float>
    var viewUp: SIMD3<Float> = SIMD3(0, 1, 0)

    static let lookingForward = StagePlayerPose(
        feet: .zero,
        forward: SIMD3(0, 0, -1),
        head: SIMD3(0, 1.5, 0)
    )
}

struct StageCastRequest: Equatable, Sendable {
    var skill: StageSkill
    /// The projectile spawn point or the head position for a slash.
    var origin: SIMD3<Float>
    /// Projectile heading, or the wearer's gaze for orienting the slash plane.
    var aim: SIMD3<Float>
    var stroke: StageSlashStroke? = nil

    static func looking(_ skill: StageSkill, pose: StagePlayerPose) -> StageCastRequest {
        let aim = StageMath.horizontalOr(pose.forward, fallback: SIMD3(0, 0, -1))
        if skill == .heavenSlash {
            return StageCastRequest(
                skill: skill,
                origin: pose.head,
                aim: pose.forward,
                stroke: StageSlashStroke(start: SIMD2(-0.22, -0.30), end: SIMD2(0.22, -0.30), viewUp: pose.viewUp)
            )
        }
        let origin = pose.feet + aim * 0.42 + SIMD3(0, 0.95, 0)
        return StageCastRequest(skill: skill, origin: origin, aim: aim)
    }
}

enum StageBalance {
    static let playerHealth: Float = 100
    static let dollHealth: Float = 100
    static let slashDamage: Float = 70
    static let knockdownDamage: Float = 55
    static let pullDamage: Float = 34
    static let launchDamage: Float = 70
    static let attackDamage: Float = 9
    static let attackPeriod: Float = 1.25
    static let attackRange: Float = 0.95
    static let marchSpeed: Float = 0.78
    static let orbSpeed: Float = 8
    static let orbRadius: Float = 0.72
    static let orbAoe: Float = 1.05
    static let pullRadius: Float = 2.55
    static let pullSpeed: Float = 4.2
    static let slashDuration: Float = 0.32
    static let slashAfterglow: Float = 0.20
    static let lockRange: Float = 9.5
    static let lockConeCos: Float = 0.5
    static let spawnHalfAngle: Float = 80 * .pi / 180
    static let maxDolls = 5
    static let spawnInterval: Float = 2.15
    static let minSpawnRadius: Float = 4.7
    static let maxSpawnRadius: Float = 6.2

    static let swipeWindow: TimeInterval = 0.16
    static let swipeLength: Float = 0.18
    static let swipeSpeed: Float = 1.05
    static let pinchClosed: Float = 0.022
    static let thrustSpeed: Float = 0.7
    static let gestureRefractory: TimeInterval = 0.35

    static func cooldown(_ skill: StageSkill) -> Float {
        switch skill {
        case .heavenSlash: 1.05
        case .blueOrb: 0.72
        case .redOrb: 0.72
        case .purpleOrb: 1.1
        }
    }

    static func damage(for kind: PaperDamageKind) -> Float {
        switch kind {
        case .slash: slashDamage
        case .knockdown: knockdownDamage
        case .pull: pullDamage
        case .launch: launchDamage
        }
    }
}

enum StageMath {
    static func horizontal(_ value: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(value.x, 0, value.z)
    }

    static func horizontalOr(_ value: SIMD3<Float>, fallback: SIMD3<Float>) -> SIMD3<Float> {
        let flat = horizontal(value)
        let length = simd_length(flat)
        if length > 1e-4 { return flat / length }
        let fallbackFlat = horizontal(fallback)
        let fallbackLength = simd_length(fallbackFlat)
        if fallbackLength > 1e-4 { return fallbackFlat / fallbackLength }
        return SIMD3(0, 0, -1)
    }

    static func segmentSphereContact(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        center: SIMD3<Float>,
        radius: Float
    ) -> SIMD3<Float>? {
        let span = end - start
        let a = simd_length_squared(span)
        guard a > 1e-6 else {
            return simd_distance(start, center) <= radius ? start : nil
        }
        let offset = start - center
        let b = 2 * simd_dot(offset, span)
        let c = simd_length_squared(offset) - radius * radius
        if c <= 0 { return start }
        let discriminant = b * b - 4 * a * c
        guard discriminant >= 0 else { return nil }
        let entry = (-b - sqrt(discriminant)) / (2 * a)
        guard entry >= 0, entry <= 1 else { return nil }
        return start + span * entry
    }

    /// Rotation whose local +Z is `forward` and local +X is as close as possible to `xAxis`.
    static func basis(xAxis: SIMD3<Float>, zAxis: SIMD3<Float>) -> simd_quatf {
        let z = horizontalOr(zAxis, fallback: SIMD3(0, 0, -1))
        var x = xAxis - z * simd_dot(xAxis, z)
        if simd_length(x) < 1e-4 {
            x = simd_cross(SIMD3(0, 1, 0), SIMD3(z.x, 0.01, z.z))
        }
        x = simd_normalize(x)
        let y = simd_normalize(simd_cross(SIMD3(z.x, 0, z.z), x))
        let uprightZ = SIMD3<Float>(z.x, 0, z.z)
        return simd_quatf(simd_float3x3(columns: (x, y, uprightZ)))
    }

    static func lookRotation(_ forward: SIMD3<Float>) -> simd_quatf {
        lookRotation3D(SIMD3(forward.x, 0, forward.z))
    }

    static func lookRotation3D(_ forward: SIMD3<Float>) -> simd_quatf {
        let length = simd_length(forward)
        let f = length > 1e-4 ? forward / length : SIMD3<Float>(0, 0, -1)
        let reference = abs(f.y) > 0.92 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
        let right = simd_normalize(simd_cross(f, reference))
        let up = simd_normalize(simd_cross(right, f))
        return simd_quatf(simd_float3x3(columns: (right, up, f)))
    }
}
