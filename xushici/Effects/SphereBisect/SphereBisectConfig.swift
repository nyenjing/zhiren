//
//  SphereBisectConfig.swift
//  xushici
//
//  截断 · 球体对切（EffectID.sphereBisect）— tunable parameters.
//

import simd

struct SphereBisectCutSpec: Equatable, Sendable {
    var title: String
    /// Unit plane normal. Positive half is the side `dot(position, normal) >= offset`.
    var normal: SIMD3<Float>
    /// Plane distance from the sphere center, in metres, along `normal`.
    var offset: Float
}

struct SphereBisectDurations: Equatable, Sendable {
    var intact: Float
    var telegraph: Float
    var separate: Float
    var hold: Float
    var rejoin: Float
    var gap: Float

    var cycle: Float { intact + telegraph + separate + hold + rejoin + gap }

    static let standard = SphereBisectDurations(
        intact: 0.45,
        telegraph: 0.38,
        separate: 0.72,
        hold: 2.2,
        rejoin: 0.55,
        gap: 0.28
    )

    static let reduced = SphereBisectDurations(
        intact: 0.20,
        telegraph: 0.16,
        separate: 0.22,
        hold: 1.20,
        rejoin: 0.22,
        gap: 0.24
    )
}

struct SphereBisectConfig: Equatable, Sendable {
    var radius: Float
    var worldPosition: SIMD3<Float>
    /// How far each half travels along the plane normal at full separation.
    var separationDistance: Float
    /// Cap on the extra hinge that turns each cut face toward the camera (radians).
    var maxOpenAngle: Float
    var durations: SphereBisectDurations
    var reducedMotion: Bool
    var cuts: [SphereBisectCutSpec]

    static let `default` = SphereBisectConfig(
        radius: 0.16,
        worldPosition: SIMD3(0.62, 1.42, -1.48),
        separationDistance: 0.2,
        maxOpenAngle: 0.48,
        durations: .standard,
        reducedMotion: false,
        cuts: [
            SphereBisectCutSpec(title: "水平", normal: SIMD3(0, 1, 0), offset: 0),
            SphereBisectCutSpec(title: "左右", normal: SIMD3(1, 0, 0), offset: 0),
            SphereBisectCutSpec(title: "前后", normal: SIMD3(0, 0, 1), offset: 0),
            SphereBisectCutSpec(title: "斜向", normal: SIMD3(1, 1, 0), offset: 0),
            SphereBisectCutSpec(title: "仰斜", normal: SIMD3(0.35, 0.85, 0.45), offset: 0),
            SphereBisectCutSpec(title: "偏心", normal: SIMD3(0, 1, 0), offset: 0.06),
        ]
    )

    func clamped() -> SphereBisectConfig {
        var copy = self
        copy.radius = min(max(radius, 0.05), 0.4)
        copy.separationDistance = min(max(separationDistance, 0), 0.6)
        copy.maxOpenAngle = min(max(maxOpenAngle, 0), 1.4)
        let limit = copy.radius * 0.72
        copy.cuts = cuts.map { cut in
            var item = cut
            let length = simd_length(item.normal)
            item.normal = length > 1e-4 ? item.normal / length : SIMD3(0, 1, 0)
            item.offset = min(max(item.offset, -limit), limit)
            return item
        }
        if copy.cuts.isEmpty {
            copy.cuts = Self.default.cuts
        }
        if copy.reducedMotion {
            copy.durations = .reduced
            copy.maxOpenAngle = 0
        }
        return copy
    }
}
