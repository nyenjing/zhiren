//
//  ArcSlashFlashConfig.swift
//  xushici
//
//  Tunables for auto-loop geometric arc blade flash (no hand gesture).
//

import Foundation

/// Runtime knobs for arc slash flash. Mutate on the live effect to tweak.
struct ArcSlashFlashConfig: Sendable, Equatable {
    /// Primary blade flash duration (seconds).
    var bladeDuration: Float = 0.180
    /// Afterimage linger after blade peak (seconds).
    var ghostDuration: Float = 0.300
    /// Idle gap between auto-loop slashes.
    var cycleGap: Float = 1.35

    /// Full blade width at mid-arc (meters).
    var bladeWidth: Float = 0.040
    /// Crescent camber as fraction of chord length (bulge / chord).
    var camber: Float = 0.36
    /// Samples along fitted crescent (hard-capped in clamp). Higher = smoother arc.
    var arcSamples: Int = 72

    /// Chord length of each auto slash (meters).
    var slashSpanMeters: Float = 0.42
    /// Afterimage count (0…2).
    var ghostCount: Int = 2
    /// Side offset of first ghost (meters), opposite slash normal.
    var ghostOffsetMeters: Float = 0.012
    /// Extra delay before second ghost envelope (seconds).
    var ghostStaggerSeconds: Float = 0.05

    /// Spark beads along revealed arc (hard-capped).
    var sparkCount: Int = 8
    var spawnCap: Int = 3

    /// When true: single short white core + tip only.
    var reducedMotion: Bool = false

    nonisolated static let `default` = ArcSlashFlashConfig()

    nonisolated static let maxArcSamples = 96
    nonisolated static let minArcSamples = 24
    nonisolated static let maxGhostCount = 2
    nonisolated static let maxSparkCount = 10
    nonisolated static let maxSpawnCap = 3

    mutating func clamp() {
        bladeDuration = min(0.32, max(0.08, bladeDuration))
        ghostDuration = min(0.55, max(0.08, ghostDuration))
        cycleGap = min(3.5, max(0.45, cycleGap))
        bladeWidth = min(0.08, max(0.018, bladeWidth))
        camber = min(0.55, max(0.18, camber))
        arcSamples = min(Self.maxArcSamples, max(Self.minArcSamples, arcSamples))
        slashSpanMeters = min(0.85, max(0.18, slashSpanMeters))
        ghostCount = min(Self.maxGhostCount, max(0, ghostCount))
        ghostOffsetMeters = min(0.04, max(0.004, ghostOffsetMeters))
        ghostStaggerSeconds = min(0.12, max(0, ghostStaggerSeconds))
        sparkCount = min(Self.maxSparkCount, max(0, sparkCount))
        spawnCap = min(Self.maxSpawnCap, max(1, spawnCap))
        if reducedMotion {
            ghostCount = 0
            sparkCount = 0
        }
    }

    func clamped() -> ArcSlashFlashConfig {
        var copy = self
        copy.clamp()
        return copy
    }

    var bladeHalfWidth: Float { bladeWidth * 0.5 }
}
