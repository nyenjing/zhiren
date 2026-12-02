//
//  HeavenSplitterClaudeConfig.swift
//  xushici
//
//  一剑开天 · Claude 制作（EffectID.heavenSplitterClaude）— tunable parameters.
//  Made by Claude.
//

import Foundation

struct HeavenSplitterClaudeConfig: Sendable, Equatable {

    // MARK: - Placement

    /// Distance from the wearer to the slash plane at trigger time (m).
    var effectDistance: Float = 8.0
    /// Reference horizontal FOV used only for span estimation; tune on device.
    var referenceFOVDegrees: Float = 100.0
    var fovCoverageMultiplier: Float = 1.3
    /// Ends of the slash curve back toward the wearer by this much (m) so the tips stay in stereo focus.
    var arcSag: Float = 2.2
    var maxPitchRadians: Float = 0.30
    var fallbackEyeHeight: Float = 1.5

    // MARK: - Slash

    var coreWidth: Float = 0.08
    var coreIntensity: Float = 2.2
    var glowIntensity: Float = 1.0
    var innerGlowWidthMultiplier: Float = 5.0
    var outerGlowWidthMultiplier: Float = 15.0

    // MARK: - Rift

    var riftMaxHeight: Float = 0.8
    /// How far the rift trough sinks behind the slash plane (m).
    var riftDepth: Float = 1.6
    var riftEdgeIntensity: Float = 1.8
    var riftColumns: Int = 128
    var riftRings: Int = 10

    // MARK: - Timeline

    var totalDuration: Float = 2.5
    var shockwaveDuration: Float = 0.5
    /// Vertical radius at full expansion (m); the ring is 2.2× wider than tall.
    var shockwaveMaxRadius: Float = 3.2

    // MARK: - Particles

    var sparkCount: Int = 80
    var riftMoteRate: Float = 70
    var residualMoteRate: Float = 22
    var debrisCount: Int = 20

    // MARK: - Playback

    var autoLoop: Bool = true
    var autoLoopGap: Float = 1.8
    /// Preview: play only the blade (core + halos). Rift, shockwave, sparks, debris and mist stay closed.
    var slashOnly: Bool = false
    /// Drops shockwave, sparks and debris; keeps a soft slash and a short rift.
    var reducedMotion: Bool = false

    nonisolated static let `default` = HeavenSplitterClaudeConfig()

    /// `L = 2·d·tan(FOVh/2)·margin` — ≈24.8 m at the defaults.
    var slashSpan: Float {
        let half = referenceFOVDegrees * .pi / 360.0
        return min(40, max(8, 2 * effectDistance * tan(half) * fovCoverageMultiplier))
    }

    var innerGlowWidth: Float { coreWidth * innerGlowWidthMultiplier }
    var outerGlowWidth: Float { coreWidth * outerGlowWidthMultiplier }

    func clamped() -> HeavenSplitterClaudeConfig {
        var c = self
        c.effectDistance = min(15, max(4, c.effectDistance))
        c.referenceFOVDegrees = min(120, max(60, c.referenceFOVDegrees))
        c.fovCoverageMultiplier = min(1.6, max(0.8, c.fovCoverageMultiplier))
        c.arcSag = min(4, max(0, c.arcSag))
        c.maxPitchRadians = min(0.6, max(0, c.maxPitchRadians))
        c.coreWidth = min(0.2, max(0.02, c.coreWidth))
        c.coreIntensity = min(4, max(0.5, c.coreIntensity))
        c.glowIntensity = min(2.5, max(0.2, c.glowIntensity))
        c.riftMaxHeight = min(1.6, max(0.2, c.riftMaxHeight))
        c.riftDepth = min(3.5, max(0.3, c.riftDepth))
        c.riftEdgeIntensity = min(3, max(0.5, c.riftEdgeIntensity))
        c.riftColumns = min(256, max(48, c.riftColumns))
        c.riftRings = min(16, max(4, c.riftRings))
        c.totalDuration = min(5, max(1.5, c.totalDuration))
        c.shockwaveDuration = min(1.2, max(0.2, c.shockwaveDuration))
        c.shockwaveMaxRadius = min(12, max(2, c.shockwaveMaxRadius))
        c.sparkCount = min(200, max(0, c.sparkCount))
        c.riftMoteRate = min(200, max(0, c.riftMoteRate))
        c.residualMoteRate = min(80, max(0, c.residualMoteRate))
        c.debrisCount = min(40, max(0, c.debrisCount))
        c.autoLoopGap = min(8, max(0.5, c.autoLoopGap))
        return c
    }
}
