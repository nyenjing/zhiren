//
//  FingerSilkTrailConfig.swift
//  xushici
//
//  Tunables for continuous left/right index fingertip silk trails.
//

import Foundation
import simd

nonisolated struct FingerSilkTrailConfig: Sendable, Equatable {
    /// Max samples kept per hand (oldest drop).
    var historyLength: Int = 56
    /// Min travel before appending a sample (meters).
    var minSegMeters: Float = 0.004
    /// If tip jumps farther than this, clear history (lost-tracking / teleport).
    var gapBreakMeters: Float = 0.12
    /// Soft bloom ribbon half-width at tip (meters).
    var softHalfWidth: Float = 0.0065
    /// Bright core ribbon half-width at tip (meters).
    var coreHalfWidth: Float = 0.0022
    /// Tip glow sphere radius (meters).
    var tipRadius: Float = 0.0045
    /// Soft tip outer shell scale vs tipRadius.
    var tipHaloScale: Float = 2.4
    /// Seconds for trail to dissolve after tip lost / reduced motion fade.
    var fadeOutSeconds: Float = 0.38
    /// Cap active hand trails (always ≤ 2).
    var spawnCap: Int = 2
    /// Prefer tip-only / ultra-short ribbon when true.
    var reducedMotion: Bool = false

    nonisolated static let `default` = FingerSilkTrailConfig()

    nonisolated static let minHistory = 8
    nonisolated static let maxHistory = 96

    func clamped() -> FingerSilkTrailConfig {
        var c = self
        c.historyLength = min(Self.maxHistory, max(Self.minHistory, historyLength))
        c.minSegMeters = min(0.02, max(0.0015, minSegMeters))
        c.gapBreakMeters = min(0.35, max(0.04, gapBreakMeters))
        c.softHalfWidth = min(0.014, max(0.002, softHalfWidth))
        c.coreHalfWidth = min(0.006, max(0.0008, coreHalfWidth))
        c.tipRadius = min(0.01, max(0.002, tipRadius))
        c.tipHaloScale = min(3.5, max(1.4, tipHaloScale))
        c.fadeOutSeconds = min(1.2, max(0.12, fadeOutSeconds))
        c.spawnCap = min(2, max(1, spawnCap))
        return c
    }
}
