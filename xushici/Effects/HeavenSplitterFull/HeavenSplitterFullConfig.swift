//
//  HeavenSplitterFullConfig.swift
//  xushici
//
//  Tunable parameters for the full "Heaven Splitter (一剑开天)" spatial VFX
//  (EffectID.heavenSplitterFull).
//

import Foundation
import simd

/// Runtime configuration for `HeavenSplitterFullController`.
struct HeavenSplitterFullConfig: Sendable, Equatable {

    // MARK: - Spatial Placement & FOV Coverage (Section 六)

    /// Default world-space distance in front of the wearer when triggered (meters).
    var effectDistance: Float = 8.0

    /// Reference horizontal FOV (degrees) used for initial span estimation.
    var horizontalFOVDegrees: Float = 100.0

    /// Extra margin multiplier applied to `2 * d * tan(FOVh / 2)`.
    var fovCoverageMultiplier: Float = 1.3

    /// Fallback eye height in immersive space when device anchor isn't yet available.
    var fallbackEyeHeight: Float = 1.48

    /// Maximum vertical pitch angle (radians) allowed when locking gaze direction,
    /// keeping the rift comfortably framed in front of the user.
    var maxPitchRadians: Float = 0.38

    // MARK: - CoreLine & Multi-Layer Glow (Section 五.1–3)

    /// Core sword line full thickness in meters (~0.08 m per spec).
    var coreWidth: Float = 0.08

    /// InnerGlow width relative to `coreWidth` (~5× per spec).
    var innerGlowWidthMultiplier: Float = 5.0

    /// OuterGlow width relative to `coreWidth` (~15× per spec).
    var outerGlowWidthMultiplier: Float = 15.0

    /// Adjustable HDR-style brightness for CoreLine.
    var coreIntensity: Float = 2.35

    /// Adjustable brightness multiplier for InnerGlow / OuterGlow.
    var glowIntensity: Float = 1.05

    // MARK: - Spatial Rift 3D Geometry & Look (Section 五.4)

    /// Maximum vertical opening height of the spatial rift in meters (~0.8 m per spec).
    var riftMaxHeight: Float = 0.82

    /// Stereoscopic 3D depth of the recessed abyssal rift pocket behind the torn lips (meters).
    var riftDepthMeters: Float = 1.85

    /// Emissive intensity of the white / ice-blue / violet torn rift edges.
    var riftEdgeIntensity: Float = 1.85

    /// Mesh tessellation segments along the horizontal span.
    var lengthSegments: Int = 144

    // MARK: - Timeline Durations (Section 七, ~2.5s total)

    /// Total duration of one complete Heaven Splitter sequence (~2.5 s).
    var totalDuration: Float = 2.50

    /// Shockwave expansion duration (~0.5 s per spec).
    var shockwaveDuration: Float = 0.50

    /// Peak shockwave expansion radius in meters.
    var shockwaveMaxRadius: Float = 7.2

    // MARK: - Particles & 3D Debris Budgets (Section 五.6)

    /// SlashSparks count (~80 per spec, speed 3~8 m/s, life 0.4~0.8s, size 0.01~0.04m).
    var sparkCount: Int = 80

    /// RiftParticles count drifting along upper & lower rift lips (life 0.8~1.5s).
    var riftParticleCount: Int = 64

    /// Residual floating energy motes after closure.
    var residualParticleCount: Int = 32

    /// Pooled 3D faceted space-shard entities (~20 per spec, speed 1~3 m/s, size 0.03~0.12m).
    var debrisCount: Int = 20

    // MARK: - Playback & Comfort (Section 十)

    /// Automatically fire on a comfortable loop while immersive space is open.
    var mockAutoTrigger: Bool = true

    /// Quiet pause between auto-triggered cycles (seconds).
    var mockCycleGap: Float = 2.0

    /// Reduced-motion accessibility mode: brief clean slash without heavy burst/debris.
    var reducedMotion: Bool = false

    nonisolated static let `default` = HeavenSplitterFullConfig()

    // MARK: - Derived Geometry Metrics

    /// `L = 2 * d * tan(FOVh / 2) * fovCoverageMultiplier` (~24.77 m at d=8m, FOV=100°, ×1.3).
    var computedSlashWidth: Float {
        let halfFOV = (horizontalFOVDegrees * .pi / 180.0) * 0.5
        let baseSpan = 2.0 * effectDistance * tan(halfFOV)
        return min(46.0, max(10.0, baseSpan * fovCoverageMultiplier))
    }

    var innerGlowWidth: Float {
        coreWidth * innerGlowWidthMultiplier
    }

    var outerGlowWidth: Float {
        coreWidth * outerGlowWidthMultiplier
    }

    var totalGPUParticleCount: Int {
        sparkCount + riftParticleCount + residualParticleCount
    }

    // MARK: - Sanitization

    mutating func clamp() {
        effectDistance = min(16.0, max(5.0, effectDistance))
        horizontalFOVDegrees = min(120.0, max(70.0, horizontalFOVDegrees))
        fovCoverageMultiplier = min(1.6, max(0.9, fovCoverageMultiplier))
        fallbackEyeHeight = min(2.1, max(1.0, fallbackEyeHeight))
        maxPitchRadians = min(0.65, max(0.1, maxPitchRadians))

        coreWidth = min(0.20, max(0.03, coreWidth))
        innerGlowWidthMultiplier = min(8.0, max(2.5, innerGlowWidthMultiplier))
        outerGlowWidthMultiplier = min(22.0, max(8.0, outerGlowWidthMultiplier))
        coreIntensity = min(3.8, max(0.8, coreIntensity))
        glowIntensity = min(2.2, max(0.3, glowIntensity))

        riftMaxHeight = min(1.6, max(0.25, riftMaxHeight))
        riftDepthMeters = min(3.5, max(0.6, riftDepthMeters))
        riftEdgeIntensity = min(3.0, max(0.6, riftEdgeIntensity))
        lengthSegments = min(220, max(64, lengthSegments))

        totalDuration = min(4.5, max(1.6, totalDuration))
        shockwaveDuration = min(1.0, max(0.25, shockwaveDuration))
        shockwaveMaxRadius = min(14.0, max(2.5, shockwaveMaxRadius))

        sparkCount = min(160, max(16, sparkCount))
        riftParticleCount = min(128, max(16, riftParticleCount))
        residualParticleCount = min(64, max(8, residualParticleCount))
        debrisCount = min(36, max(4, debrisCount))

        mockCycleGap = min(6.0, max(0.8, mockCycleGap))
    }

    func clamped() -> HeavenSplitterFullConfig {
        var copy = self
        copy.clamp()
        return copy
    }
}
