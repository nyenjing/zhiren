//
//  HeavenSplitterConfig.swift
//  xushici
//
//  Tunables for heaven-splitter progressive slash (一剑开天 · 单向推进).
//

import Foundation
import simd

/// Runtime knobs for heaven splitter. Mutate on the live effect to tweak.
struct HeavenSplitterConfig: Sendable, Equatable {
    // MARK: Placement (meters)

    /// Distance of stage center in front of wearer (10…16).
    var effectDistance: Float = 12
    /// Horizontal slash / rift span (meters).
    var effectWidth: Float = 70
    /// Ribbon half-height used by SlashFront mesh.
    var coreHalfWidth: Float = 0.018
    /// Soft bloom half-height around the front (step 1 uses lightly).
    var innerGlowHalfWidth: Float = 0.05
    var outerGlowHalfWidth: Float = 0.10
    /// Max rift opening height (used from step 3).
    var riftMaxHeight: Float = 0.05
    /// Mesh segments along length.
    var lengthSegments: Int = 160
    /// Eye-height for stage center.
    var stageHeight: Float = 1.45

    // MARK: Progressive slash (SlashProgress 0…1)

    /// Time for SlashProgress to travel 0→1 (seconds).
    var slashTravelDuration: Float = 0.45
    /// UV half-width of the moving tip band.
    var slashFrontWidth: Float = 0.028
    /// Tip brightness multiplier.
    var slashFrontIntensity: Float = 1.55
    /// Trail length in UV units behind the tip.
    var trailLength: Float = 0.32
    /// Trail fade strength 0…1 (higher = dies faster toward the rear).
    var trailFade: Float = 0.9
    /// Rift open amount after tip passes (step 3+).
    var riftOpenProgress: Float = 1.0
    /// Rift lip glow (step 3+).
    var riftEdgeGlow: Float = 1.15
    /// Interior noise amount (step 3+).
    var riftNoiseStrength: Float = 0.65

    // MARK: Post-travel timeline (step 3+)

    /// Fully open rift after the tip arrives, before it starts closing.
    var holdDuration: Float = 0.32
    /// Rift close. Together with `holdDuration` the rift lasts 0.5s after the slash.
    var fadeDuration: Float = 0.18
    var mockCycleGap: Float = 2.0
    var shockwaveDuration: Float = 0.50

    // MARK: Look

    var coreIntensity: Float = 1.35
    var glowIntensity: Float = 0.85

    /// When true: shorter travel, no later FX.
    var reducedMotion: Bool = false
    /// Catalog / preview: auto `triggerSlash` while immersive.
    var mockAutoTrigger: Bool = true
    /// Toggle end burst, sparks/debris particles, and shockwave (false = slash + rift only).
    var enableEndBurstAndParticles: Bool = true
    /// Expanding ring at the slash endpoint. Off keeps the end burst and particles.
    var showShockwave: Bool = false
    /// Pooled thin-streak sparks emitted along moving tip.
    var sparkCount: Int = 36
    /// Pooled flat space-debris shards emitted along rift wake.
    var debrisCount: Int = 18

    /// Step gate for progressive rollout (4 = full progressive slash).
    var progressiveStep: Int = 4

    nonisolated static let `default` = HeavenSplitterConfig()

    var totalActiveDuration: Float {
        slashTravelDuration + holdDuration + fadeDuration
    }

    mutating func clamp() {
        effectDistance = min(16, max(10, effectDistance))
        effectWidth = min(80, max(20, effectWidth))
        coreHalfWidth = min(0.08, max(0.006, coreHalfWidth))
        innerGlowHalfWidth = min(0.25, max(coreHalfWidth * 2, innerGlowHalfWidth))
        outerGlowHalfWidth = min(0.5, max(innerGlowHalfWidth * 1.5, outerGlowHalfWidth))
        riftMaxHeight = min(0.2, max(0.03, riftMaxHeight))
        lengthSegments = min(220, max(64, lengthSegments))
        stageHeight = min(2.2, max(0.9, stageHeight))

        slashTravelDuration = min(0.7, max(0.35, slashTravelDuration))
        slashFrontWidth = min(0.08, max(0.012, slashFrontWidth))
        slashFrontIntensity = min(2.2, max(0.6, slashFrontIntensity))
        trailLength = min(0.6, max(0.05, trailLength))
        trailFade = min(1, max(0.2, trailFade))
        riftOpenProgress = min(1, max(0, riftOpenProgress))
        riftEdgeGlow = min(1.8, max(0.4, riftEdgeGlow))
        riftNoiseStrength = min(1, max(0, riftNoiseStrength))

        holdDuration = min(2.0, max(0.05, holdDuration))
        fadeDuration = min(1.4, max(0.08, fadeDuration))
        mockCycleGap = min(6, max(0.8, mockCycleGap))
        shockwaveDuration = min(0.9, max(0.25, shockwaveDuration))
        coreIntensity = min(2.0, max(0.5, coreIntensity))
        glowIntensity = min(1.5, max(0.3, glowIntensity))
        sparkCount = min(80, max(0, sparkCount))
        debrisCount = min(40, max(0, debrisCount))
        progressiveStep = min(4, max(1, progressiveStep))

        if reducedMotion {
            slashTravelDuration = min(slashTravelDuration, 0.28)
            holdDuration = 0
            fadeDuration = min(fadeDuration, 0.2)
            progressiveStep = 1
            enableEndBurstAndParticles = false
        }
    }

    func clamped() -> HeavenSplitterConfig {
        var copy = self
        copy.clamp()
        return copy
    }

    /// Travel duration scaled by swing speed (faster → snappier).
    func slashTravelDuration(forSpeed speed: Float) -> Float {
        let s = max(0.2, min(4, speed))
        let t = slashTravelDuration * (1.12 / (0.55 + s * 0.55))
        return min(0.65, max(0.32, t))
    }
}
