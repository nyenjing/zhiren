//
//  CrescentBladeFlashConfig.swift
//  xushici
//
//  Tunables for geometric crescent blade flash + afterimage stack.
//

import Foundation
import simd

/// Runtime knobs for crescent blade flash. Mutate on the live effect to tweak.
struct CrescentBladeFlashConfig: Sendable, Equatable {
    /// Primary blade flash duration (seconds).
    var bladeDuration: Float = 0.160
    /// Afterimage linger after blade peak (seconds).
    var ghostDuration: Float = 0.280
    /// Full blade width at mid-arc (meters).
    var bladeWidth: Float = 0.038
    /// Crescent camber as fraction of chord length (bulge / chord).
    var camber: Float = 0.34
    /// Samples along fitted crescent (hard-capped in clamp). Higher = smoother arc.
    var arcSamples: Int = 72

    /// Afterimage count (0…2).
    var ghostCount: Int = 2
    /// Side offset of first ghost (meters), opposite slash normal.
    var ghostOffsetMeters: Float = 0.012
    /// Extra delay before second ghost envelope (seconds).
    var ghostStaggerSeconds: Float = 0.05

    /// Spark beads along revealed arc (hard-capped).
    var sparkCount: Int = 8

    /// Short strokes only flash blade (no ghosts / sparks).
    var minStrokeMeters: Float = 0.08
    var minSegMeters: Float = 0.010
    var maxPoints: Int = 24
    var spawnCap: Int = 3

    var startSpeedMetersPerSecond: Float = 0.10
    var endSpeedMetersPerSecond: Float = 0.12
    var idleEndSeconds: Float = 0.14

    /// Draft preview opacity while finger is moving.
    var draftPreviewFade: Float = 0.48

    /// When true: single short white core + tip only.
    var reducedMotion: Bool = false

    nonisolated static let `default` = CrescentBladeFlashConfig()

    nonisolated static let maxArcSamples = 96
    nonisolated static let minArcSamples = 24
    nonisolated static let maxGhostCount = 2
    nonisolated static let maxSparkCount = 10
    nonisolated static let maxSpawnCap = 3

    mutating func clamp() {
        bladeDuration = min(0.28, max(0.08, bladeDuration))
        ghostDuration = min(0.55, max(0.08, ghostDuration))
        bladeWidth = min(0.07, max(0.018, bladeWidth))
        camber = min(0.55, max(0.18, camber))
        arcSamples = min(Self.maxArcSamples, max(Self.minArcSamples, arcSamples))
        ghostCount = min(Self.maxGhostCount, max(0, ghostCount))
        ghostOffsetMeters = min(0.04, max(0.004, ghostOffsetMeters))
        ghostStaggerSeconds = min(0.12, max(0, ghostStaggerSeconds))
        sparkCount = min(Self.maxSparkCount, max(0, sparkCount))
        minStrokeMeters = min(0.2, max(0.03, minStrokeMeters))
        minSegMeters = min(0.025, max(0.004, minSegMeters))
        maxPoints = min(48, max(8, maxPoints))
        spawnCap = min(Self.maxSpawnCap, max(1, spawnCap))
        startSpeedMetersPerSecond = min(0.45, max(0.04, startSpeedMetersPerSecond))
        endSpeedMetersPerSecond = min(0.45, max(0.04, endSpeedMetersPerSecond))
        idleEndSeconds = min(0.35, max(0.06, idleEndSeconds))
        draftPreviewFade = min(0.85, max(0.2, draftPreviewFade))
        if reducedMotion {
            ghostCount = 0
            sparkCount = 0
        }
    }

    func clamped() -> CrescentBladeFlashConfig {
        var copy = self
        copy.clamp()
        return copy
    }

    var bladeHalfWidth: Float { bladeWidth * 0.5 }
}
