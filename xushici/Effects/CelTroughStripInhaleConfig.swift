//
//  CelTroughStripInhaleConfig.swift
//  xushici
//
//  Code-only tunables for cel trough-strip inhale (U-channel opening toward center).
//  Separate from flat CelStripInhaleConfig — do not share defaults.
//

import Foundation

/// Spiral U-trough arms + UV-scroll cel airflow. Mutate on the live effect to tweak.
struct CelTroughStripInhaleConfig: Sendable, Equatable {
    /// Number of helix trough arms (merged into one mesh).
    var armCount: Int = 5

    /// Segments along each arm (mesh density).
    var segmentsPerArm: Int = 144

    /// Vertices across the U cross-section (lips → bottom → lips). ≥3.
    var crossSectionCount: Int = 11

    /// Orbital plane tilt (radians).
    var orbitTiltRadians: Float = 1.15

    /// Revolutions while radius collapses.
    var turnCount: Float = 3.2

    /// Outer / inner orbital radius (meters, local to sphere root).
    var outerRadius: Float = 0.30
    var innerRadius: Float = 0.0015

    /// Half-width of the trough opening at the outer end (meters). Tapers to tip.
    var troughHalfWidth: Float = 0.012

    /// Depth of the U (meters): bottom sits outward; opening aims at ball center.
    var troughDepth: Float = 0.008

    /// UV tile count along each arm.
    var uvTile: Float = 2.2

    /// Base UV scroll speed (cycles / second along U).
    var flowSpeed: Float = 0.55

    /// Near-core flow multiplier.
    var coreFlowAccel: Float = 1.45

    /// Strip opacity scale.
    var stripOpacity: Float = 0.78

    /// Slow whole-arm spin (rad/s) around Y — visual only, mesh stays static.
    var armSpinSpeed: Float = 0.22

    /// Bake mild sine displace into mesh at build (0 = flat). No per-frame morph.
    var bakedDisplaceAmp: Float = 0.004

    static let `default` = CelTroughStripInhaleConfig()

    static let maxArms = 8
    static let minArms = 3
    static let maxSegments = 192
    static let minSegments = 16
    static let maxCross = 16
    static let minCross = 3

    mutating func clamp() {
        armCount = min(Self.maxArms, max(Self.minArms, armCount))
        segmentsPerArm = min(Self.maxSegments, max(Self.minSegments, segmentsPerArm))
        crossSectionCount = min(Self.maxCross, max(Self.minCross, crossSectionCount))
        orbitTiltRadians = min(1.4, max(0.4, orbitTiltRadians))
        turnCount = min(5.5, max(1.0, turnCount))
        outerRadius = min(0.5, max(0.16, outerRadius))
        innerRadius = min(outerRadius * 0.35, max(0.0005, innerRadius))
        troughHalfWidth = min(0.028, max(0.004, troughHalfWidth))
        troughDepth = min(0.02, max(0.002, troughDepth))
        uvTile = min(5.0, max(0.8, uvTile))
        flowSpeed = min(2.5, max(0.05, flowSpeed))
        coreFlowAccel = min(2.2, max(1.0, coreFlowAccel))
        stripOpacity = min(1.0, max(0.15, stripOpacity))
        armSpinSpeed = min(1.5, max(0, armSpinSpeed))
        bakedDisplaceAmp = min(0.012, max(0, bakedDisplaceAmp))
    }

    func clamped() -> CelTroughStripInhaleConfig {
        var copy = self
        copy.clamp()
        return copy
    }
}
