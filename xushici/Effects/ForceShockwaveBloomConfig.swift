//
//  ForceShockwaveBloomConfig.swift
//  xushici
//
//  Tunables for force shockwave + fullscreen B/W flash + soft bloom.
//

import Foundation

/// Runtime knobs for force shockwave bloom. Mutate on the live effect to tweak.
struct ForceShockwaveBloomConfig: Sendable, Equatable {
    /// Seconds for one burst (telegraph → flash → expand → fade).
    var burstDuration: Float = 2.6
    /// Idle gap between auto-loop bursts.
    var cycleGap: Float = 2.8

    /// Expanding shock rings (hard-capped).
    var ringCount: Int = 3
    /// Outward debris sparks (hard-capped).
    var debrisCount: Int = 16

    /// Ring expand radii (meters, local to impact).
    var ringStartRadius: Float = 0.06
    var ringEndRadius: Float = 1.55

    /// Head-locked flash plane size (meters).
    var flashPlaneWidth: Float = 2.6
    var flashPlaneHeight: Float = 2.6
    /// Distance in front of head (meters).
    var flashDistance: Float = 0.52

    /// Peak PointLight intensity at contact (soft bloom stand-in).
    var bloomPeakIntensity: Float = 42_000
    var bloomIdleIntensity: Float = 400
    var bloomAttenuation: Float = 2.8

    /// When true: brief white flash + one static ring fade only.
    var reducedMotion: Bool = false

    nonisolated static let `default` = ForceShockwaveBloomConfig()

    nonisolated static let maxRingCount = 3
    nonisolated static let maxDebrisCount = 20
    nonisolated static let minRingCount = 1
    nonisolated static let minDebrisCount = 0

    mutating func clamp() {
        burstDuration = min(2.8, max(0.7, burstDuration))
        cycleGap = min(4.0, max(0.4, cycleGap))
        ringCount = min(Self.maxRingCount, max(Self.minRingCount, ringCount))
        debrisCount = min(Self.maxDebrisCount, max(Self.minDebrisCount, debrisCount))
        ringStartRadius = min(0.25, max(0.02, ringStartRadius))
        ringEndRadius = min(3.2, max(ringStartRadius + 0.35, ringEndRadius))
        flashPlaneWidth = min(4.0, max(1.2, flashPlaneWidth))
        flashPlaneHeight = min(4.0, max(1.2, flashPlaneHeight))
        flashDistance = min(1.2, max(0.28, flashDistance))
        bloomPeakIntensity = min(80_000, max(2_000, bloomPeakIntensity))
        bloomIdleIntensity = min(2_000, max(0, bloomIdleIntensity))
        bloomAttenuation = min(6.0, max(0.8, bloomAttenuation))
    }

    func clamped() -> ForceShockwaveBloomConfig {
        var copy = self
        copy.clamp()
        return copy
    }
}
