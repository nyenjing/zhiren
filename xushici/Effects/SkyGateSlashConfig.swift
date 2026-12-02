//
//  SkyGateSlashConfig.swift
//  xushici
//
//  Tunables for far-field sky-gate slash (挥手一剑开天门).
//

import Foundation
import simd

/// Runtime knobs for sky-gate slash. Mutate on the live effect to tweak.
struct SkyGateSlashConfig: Sendable, Equatable {
    // MARK: Far-field placement (meters) — keep out of near stereo discomfort zone

    /// Slash arc radius / distance from wearer (18…26).
    var slashRadius: Float = 20
    /// Sky gate depth behind slash.
    var gateDistance: Float = 25
    /// Horizontal arc span in degrees (longer = wraps more of the horizon).
    var arcDegrees: Float = 168
    /// Ribbon half-width on the arc (meters) — wider canvas for soft bloom.
    var ribbonHalfWidth: Float = 0.95
    /// Extra camber toward wearer as fraction of radius (subtle bow).
    var camberFraction: Float = 0.04
    /// Arc mesh segments along length (scale with span).
    var arcSegments: Int = 128
    /// Gate starts just behind the slash (front), then settles to `gateDistance` (back).
    var gateStartDistance: Float = 21
    /// Eye-height offset for stage center.
    var stageHeight: Float = 1.45

    // MARK: Timeline (seconds)

    /// Phase 1 — white line flash / progress sweep.
    var flashDuration: Float = 0.07
    /// Phase 2 — rift open + gate pushes front → back.
    var openDuration: Float = 0.65
    /// Phase 3 — fade / restore.
    var fadeDuration: Float = 0.55
    /// Idle gap before mock auto-retrigger.
    var mockCycleGap: Float = 2.4

    // MARK: Look

    var coreSharpness: Float = 0.72
    var emissivePeak: Float = 1.35
    var dimPeakOpacity: Float = 0.58
    /// Gate final height scale (meters tall ≈ pillars * scale).
    var gateHeight: Float = 6.5
    var gateWidth: Float = 5.2

    /// When true: short white arc only; no rift / gate / dim.
    var reducedMotion: Bool = false
    /// Catalog / preview: auto `triggerSlash` while immersive.
    var mockAutoTrigger: Bool = true

    nonisolated static let `default` = SkyGateSlashConfig()

    var totalActiveDuration: Float {
        flashDuration + openDuration + fadeDuration
    }

    mutating func clamp() {
        slashRadius = min(26, max(18, slashRadius))
        gateDistance = min(32, max(slashRadius + 2, gateDistance))
        gateStartDistance = min(gateDistance - 1.5, max(slashRadius * 0.85, gateStartDistance))
        arcDegrees = min(178, max(100, arcDegrees))
        ribbonHalfWidth = min(2.0, max(0.25, ribbonHalfWidth))
        camberFraction = min(0.12, max(0, camberFraction))
        arcSegments = min(192, max(48, arcSegments))
        stageHeight = min(2.2, max(0.9, stageHeight))
        flashDuration = min(0.14, max(0.04, flashDuration))
        openDuration = min(1.2, max(0.35, openDuration))
        fadeDuration = min(1.2, max(0.25, fadeDuration))
        mockCycleGap = min(6, max(0.8, mockCycleGap))
        coreSharpness = min(0.95, max(0.35, coreSharpness))
        emissivePeak = min(1.5, max(0.4, emissivePeak))
        dimPeakOpacity = min(0.85, max(0.15, dimPeakOpacity))
        gateHeight = min(12, max(3, gateHeight))
        gateWidth = min(10, max(2.5, gateWidth))
        if reducedMotion {
            openDuration = min(openDuration, 0.2)
            fadeDuration = min(fadeDuration, 0.25)
            dimPeakOpacity = 0
        }
    }

    func clamped() -> SkyGateSlashConfig {
        var copy = self
        copy.clamp()
        return copy
    }

    /// Flash duration scaled by swing speed (faster swing → snappier flash).
    func flashDuration(forSpeed speed: Float) -> Float {
        let s = max(0.2, min(4, speed))
        // Reference speed 1.0 → base flash; higher speed shortens toward 0.045s.
        let t = flashDuration * (1.15 / (0.55 + s * 0.6))
        return min(0.12, max(0.045, t))
    }
}
