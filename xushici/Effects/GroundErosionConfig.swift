//
//  GroundErosionConfig.swift
//  xushici
//
//  Unified timing / intensity for worldTransitionGroundErosion.
//

import Foundation

struct GroundErosionConfig: Sendable, Equatable {
    /// Total transition length in seconds (progress 0→1).
    var duration: TimeInterval
    /// Multiplier on wall-clock progress (1 = normal; 3 speed presets use this).
    var speedMultiplier: Float
    /// Progress at which ImmersionManager requests `.full` (plan phase 4 ≈ 6/8).
    var immersionRequestProgress: Float
    /// Progress where veil should be nearly opaque before style switch.
    var veilOpaqueProgress: Float
    /// Soft settle after ImmersiveSpace mounts (avoids remount flash).
    var settleDelaySeconds: TimeInterval
    /// How long to wait for system to confirm FullImmersionStyle before fallback.
    var immersionConfirmTimeoutSeconds: TimeInterval

    var glowIntensity: Float
    var particleIntensity: Float
    var propagationSpeed: Float

    static let `default` = GroundErosionConfig(
        duration: 8,
        speedMultiplier: 1,
        /// Request full only after occlusion shell is solid (~phase 4).
        immersionRequestProgress: 0.78,
        /// Occlusion reaches full cover slightly before immersion request.
        veilOpaqueProgress: 0.70,
        settleDelaySeconds: 0.4,
        immersionConfirmTimeoutSeconds: 2.5,
        glowIntensity: 1,
        particleIntensity: 0.35,
        propagationSpeed: 1
    )

    /// Three acceptance-required speed presets (duration wall-clock = duration / multiplier).
    static let speedPresets: [(title: String, multiplier: Float)] = [
        ("慢", 0.65),
        ("标准", 1.0),
        ("快", 1.55),
    ]
}
