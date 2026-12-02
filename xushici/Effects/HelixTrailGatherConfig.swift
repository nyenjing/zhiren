//
//  HelixTrailGatherConfig.swift
//  xushici
//
//  Tunables for P3 helix-inhale trail gather (defaults = grill recommendations).
//

import Foundation

/// Runtime knobs for spiral corkscrew trails. Mutate on the live effect to tweak.
struct HelixTrailGatherConfig: Sendable, Equatable {
    /// Active comet heads. Default 4, staggered on spread arcs. Hard-capped by `maxParticleCount`.
    var particleCount: Int = 4

    /// History samples per particle (拖尾长度). Longer = longer arc behind the head.
    var trailLength: Int = 72

    /// Orbital plane tilt in radians (旋转弧度 / 倾角). ~1.22 ≈ 70°.
    var orbitTiltRadians: Float = 1.22

    /// Ribbon half-width in meters (拖尾面宽). Tip also expands to ≈ headRadius so it merges into the particle.
    var trailHalfWidth: Float = 0.0035

    /// Revolutions while radius collapses (旋转圈数). Default ~3.5.
    var turnCount: Float = 3.5

    /// When true, cycle restarts at outer radius and clears that particle's trail.
    /// When false, plays once then holds near the core.
    var autoLoop: Bool = true

    /// Seconds for one inhale cycle.
    var cycleDuration: Float = 2.2

    /// Start / end orbital radius (meters, local to sphere root).
    var outerRadius: Float = 0.28
    var innerRadius: Float = 0.055

    /// Head sphere radius.
    var headRadius: Float = 0.0045

    static let `default` = HelixTrailGatherConfig()

    static let maxParticleCount = 16
    static let maxTrailLength = 128
    static let minParticleCount = 1
    static let minTrailLength = 4

    mutating func clamp() {
        particleCount = min(Self.maxParticleCount, max(Self.minParticleCount, particleCount))
        trailLength = min(Self.maxTrailLength, max(Self.minTrailLength, trailLength))
        orbitTiltRadians = min(1.45, max(0.35, orbitTiltRadians))
        trailHalfWidth = min(0.012, max(0.0006, trailHalfWidth))
        turnCount = min(6.0, max(0.75, turnCount))
        cycleDuration = min(8.0, max(0.6, cycleDuration))
        outerRadius = min(0.55, max(0.14, outerRadius))
        innerRadius = min(outerRadius * 0.55, max(0.02, innerRadius))
        headRadius = min(0.012, max(0.002, headRadius))
    }

    func clamped() -> HelixTrailGatherConfig {
        var copy = self
        copy.clamp()
        return copy
    }
}
