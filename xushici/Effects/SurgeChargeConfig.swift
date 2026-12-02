//
//  SurgeChargeConfig.swift
//  xushici
//
//  Tunables for amber surge-charge (环压蓄力) persona.
//

import Foundation

/// Runtime knobs for surge charge. Mutate on the live effect to tweak.
struct SurgeChargeConfig: Sendable, Equatable {
    /// Seconds for one charge cycle (collapse → peak flash → reset).
    var cycleDuration: Float = 2.0

    /// Collapsing ring arcs (hard-capped).
    var ringCount: Int = 3

    /// Orbiting charge beads (hard-capped).
    var beadCount: Int = 6

    /// Start / end scale of rings relative to shell radius.
    var ringOuterScale: Float = 1.85
    var ringInnerScale: Float = 1.04

    /// Bead orbital radii (meters, local).
    var beadOuterRadius: Float = 0.26
    var beadInnerRadius: Float = 0.07

    /// Revolutions a bead completes during one charge.
    var beadTurns: Float = 2.4

    /// Peak core scale multiplier at charge climax.
    var peakCoreScale: Float = 1.22

    /// When true, hide rings/beads and only breathe the core (reduced motion).
    var reducedMotion: Bool = false

    static let `default` = SurgeChargeConfig()

    static let maxRingCount = 4
    static let maxBeadCount = 8
    static let minRingCount = 1
    static let minBeadCount = 2

    mutating func clamp() {
        cycleDuration = min(6.0, max(0.8, cycleDuration))
        ringCount = min(Self.maxRingCount, max(Self.minRingCount, ringCount))
        beadCount = min(Self.maxBeadCount, max(Self.minBeadCount, beadCount))
        ringOuterScale = min(2.4, max(1.25, ringOuterScale))
        ringInnerScale = min(ringOuterScale * 0.75, max(1.0, ringInnerScale))
        beadOuterRadius = min(0.45, max(0.14, beadOuterRadius))
        beadInnerRadius = min(beadOuterRadius * 0.55, max(0.03, beadInnerRadius))
        beadTurns = min(5.0, max(0.8, beadTurns))
        peakCoreScale = min(1.45, max(1.05, peakCoreScale))
    }

    func clamped() -> SurgeChargeConfig {
        var copy = self
        copy.clamp()
        return copy
    }
}
