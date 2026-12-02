//
//  CelNoiseCoreConfig.swift
//  xushici
//
//  Code-only tunables for cel B&W noise-flow core (no UI).
//  Pipeline: hard noise regions → UV warp flow → rim + bloom (吸光).
//

import Foundation

struct CelNoiseCoreConfig: Sendable, Equatable {
    /// Core radius as fraction of former shellRadius (core-only effect).
    var coreRadiusScale: Float = 1.0

    /// Noise frequency on UV (texture tiling in ShaderGraph path).
    var noiseScale: Float = 2.6

    /// UV warp strength (sin-driven).
    var distortAmp: Float = 0.18

    /// Flow scroll speed (into FlowPhase).
    var flowSpeed: Float = 0.55

    /// Secondary axis / swirl multiplier.
    var swirlSpeed: Float = 0.68

    /// Hard threshold: below → black void, above → white (irregular regions).
    var noiseThreshold: Float = 0.48

    /// Soft edge width around threshold (0 = hard binary).
    var edgeSoftness: Float = 0.08

    /// Fresnel rim strength (吸光边缘光).
    var rimIntensity: Float = 0.35

    /// Fresnel power (higher = tighter rim).
    var rimPower: Float = 2.8

    /// Unlit / shader emissive brightness (1 = full white noise).
    var emissiveBrightness: Float = 0.42

    /// Core base opacity.
    var opacity: Float = 1.0

    /// Bloom shell opacities (kept light so B&W core isn't fogged).
    var bloomInnerAlpha: Float = 0.22
    var bloomOuterAlpha: Float = 0.10
    var bloomLightIntensity: Float = 4800

    /// See-through shell face / edge opacity.
    var shellFaceOpacity: Float = 0.06
    var shellEdgeOpacity: Float = 0.48

    /// Mild entity spin (rad/s).
    var spinSpeed: Float = 0.35

    /// Freeze flow + warp.
    var reducedMotion: Bool = false

    static let `default` = CelNoiseCoreConfig()

    mutating func clamp() {
        coreRadiusScale = min(1.35, max(0.40, coreRadiusScale))
        noiseScale = min(10.0, max(1.2, noiseScale))
        distortAmp = min(0.7, max(0, distortAmp))
        flowSpeed = min(2.2, max(0, flowSpeed))
        swirlSpeed = min(2.0, max(0.15, swirlSpeed))
        noiseThreshold = min(0.85, max(0.15, noiseThreshold))
        edgeSoftness = min(0.25, max(0.01, edgeSoftness))
        rimIntensity = min(2.5, max(0, rimIntensity))
        rimPower = min(6.0, max(1.2, rimPower))
        emissiveBrightness = min(1.0, max(0.08, emissiveBrightness))
        opacity = min(1.0, max(0.5, opacity))
        bloomInnerAlpha = min(0.5, max(0.04, bloomInnerAlpha))
        bloomOuterAlpha = min(0.28, max(0.02, bloomOuterAlpha))
        bloomLightIntensity = min(8000, max(1500, bloomLightIntensity))
        shellFaceOpacity = min(0.25, max(0.02, shellFaceOpacity))
        shellEdgeOpacity = min(0.85, max(0.15, shellEdgeOpacity))
        spinSpeed = min(2.5, max(0, spinSpeed))
    }

    func clamped() -> CelNoiseCoreConfig {
        var copy = self
        copy.clamp()
        return copy
    }
}
