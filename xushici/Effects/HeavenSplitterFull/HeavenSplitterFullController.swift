//
//  HeavenSplitterFullController.swift
//  xushici
//
//  Top-level controller (`HeavenSplitterController`) for the complete Apple Vision Pro
//  native spatial VFX "Heaven Splitter (一剑开天)" — EffectID.heavenSplitterFull.
//
//  Timeline (~2.5s):
//    0.00 ~ 0.08s: CoreLine razor sword flash + InnerGlow (5×) + OuterGlow (15×)
//    0.08 ~ 0.35s: Spatial Rift opens center → ends (3D recessed deep purple-black abyss + glowing lips)
//    0.35 ~ 0.80s: Shockwave expansion (~0.5s) + SlashSparks + 3D Space Debris eruption
//    0.80 ~ 1.80s: Rift holds in world space (head-turn stereo parallax observation) + RiftParticles
//    1.80 ~ 2.50s: Rift contracts & seals + ResidualMist & ResidualEmbers dissolve cleanly
//

import ARKit
import QuartzCore
import RealityKit
import SwiftUI
import simd

@MainActor
final class HeavenSplitterFullController {

    var config: HeavenSplitterFullConfig

    private var root: Entity?
    private var stageRoot: Entity?

    private let slashModule = HeavenSplitterSlashModule()
    private let riftModule = HeavenSplitterRiftModule()
    private let shockwaveModule = HeavenSplitterShockwaveModule()
    private let particlesModule = HeavenSplitterParticlesModule()

    // World-space head pose provider (no permission prompt required on visionOS).
    private let arSession = ARKitSession()
    private let worldTracking = WorldTrackingProvider()
    private var trackingStarted = false

    private(set) var isBuilt = false
    private(set) var isPlaying = false

    private var activeElapsed: Float = 0
    private var activeTotalDuration: Float = 2.50
    private var idleElapsed: Float = 0
    private var cycleCounter: Int = 0

    init(config: HeavenSplitterFullConfig = .default) {
        self.config = config
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "HeavenSplitterFullRoot"
        content.add(root)
        self.root = root

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.startWorldTrackingIfPossible()
            await self.assembleModules(on: root, cfg: cfg)
        }
    }

    func teardown() {
        slashModule.teardown()
        riftModule.teardown()
        shockwaveModule.teardown()
        particlesModule.teardown()

        stageRoot?.removeFromParent()
        stageRoot = nil
        root?.removeFromParent()
        root = nil

        if trackingStarted {
            arSession.stop()
            trackingStarted = false
        }

        isBuilt = false
        isPlaying = false
        activeElapsed = 0
        idleElapsed = 0
    }

    // MARK: - Per-Frame Update

    func tick(deltaTime: Float, autoLoopOverride: Bool? = nil) {
        guard isBuilt else { return }
        let dt = max(0.0, min(deltaTime, 0.05))
        var cfg = config.clamped()
        if let autoLoopOverride {
            cfg.mockAutoTrigger = autoLoopOverride
        }
        config = cfg

        if !isPlaying {
            idleElapsed += dt
            if cfg.mockAutoTrigger, idleElapsed >= cfg.mockCycleGap {
                let swing = presetSwingDirection(index: cycleCounter)
                _ = triggerSlash(swingDirection: swing, speed: 1.35, forceRestart: false)
            }
            return
        }

        activeElapsed += dt
        if activeElapsed >= activeTotalDuration {
            finishCurrentSlash(cfg: cfg)
            return
        }

        slashModule.update(elapsed: activeElapsed, totalDuration: activeTotalDuration, cfg: cfg)
        riftModule.update(elapsed: activeElapsed, totalDuration: activeTotalDuration, cfg: cfg)
        shockwaveModule.update(elapsed: activeElapsed, totalDuration: activeTotalDuration, cfg: cfg)
        particlesModule.update(
            dt: dt,
            elapsed: activeElapsed,
            totalDuration: activeTotalDuration,
            riftOpen: riftModule.currentOpenAmount,
            cfg: cfg
        )
    }

    // MARK: - Trigger API (Safe Cancellation & World-Space Lock)

    /// Triggers one complete "Heaven Splitter" slash in world space in front of the wearer's
    /// current observation direction. Once placed, `stageRoot` stays locked in world coordinates
    /// so head rotation never drags the slash or rift along.
    @discardableResult
    func triggerSlash(
        swingDirection: SIMD3<Float>? = nil,
        speed: Float = 1.35,
        forceRestart: Bool = true
    ) -> Bool {
        guard isBuilt else { return false }
        if isPlaying && !forceRestart {
            return false
        }

        let cfg = config.clamped()
        config = cfg

        // Cancel & scrub any previous animation state cleanly before starting fresh.
        if isPlaying {
            slashModule.resetToIdle(cfg: cfg)
            riftModule.resetToIdle(cfg: cfg)
            shockwaveModule.resetToIdle()
            particlesModule.resetToIdle(cfg: cfg)
        }

        let swing = swingDirection ?? presetSwingDirection(index: cycleCounter)
        cycleCounter &+= 1
        lockWorldSpacePose(swingDirection: swing, cfg: cfg)

        let speedFactor = max(0.75, min(1.30, 1.10 / (0.45 + max(0.3, min(3.0, speed)) * 0.48)))
        activeTotalDuration = cfg.reducedMotion
            ? min(1.15, cfg.totalDuration * 0.48)
            : cfg.totalDuration * speedFactor

        activeElapsed = 0
        idleElapsed = 0
        isPlaying = true

        particlesModule.reseedForTrigger(cfg: cfg)
        slashModule.update(elapsed: 0.004, totalDuration: activeTotalDuration, cfg: cfg)
        return true
    }

    // MARK: - World-Space Gaze Locking (Section 六)

    private func startWorldTrackingIfPossible() async {
        guard WorldTrackingProvider.isSupported, !trackingStarted else { return }
        do {
            try await arSession.run([worldTracking])
            trackingStarted = true
        } catch {
            trackingStarted = false
        }
    }

    private func lockWorldSpacePose(swingDirection: SIMD3<Float>, cfg: HeavenSplitterFullConfig) {
        guard let stage = stageRoot else { return }

        let headPos: SIMD3<Float>
        let rawForward: SIMD3<Float>

        if trackingStarted,
           worldTracking.state == .running,
           let anchor = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
            let m = anchor.originFromAnchorTransform
            headPos = SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            rawForward = -SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z)
        } else {
            headPos = SIMD3<Float>(0, cfg.fallbackEyeHeight, 0)
            rawForward = SIMD3<Float>(0, 0, -1)
        }

        // Clamp vertical pitch so the 25m rift stays comfortably framed near horizon level.
        let horiz = SIMD3<Float>(rawForward.x, 0, rawForward.z)
        let horizLen = simd_length(horiz)
        let flatDir = horizLen > 1e-4 ? (horiz / horizLen) : SIMD3<Float>(0, 0, -1)
        let rawPitch = atan2(rawForward.y, max(horizLen, 1e-4))
        let clampedPitch = max(-cfg.maxPitchRadians, min(cfg.maxPitchRadians, rawPitch))

        let forward = simd_normalize(
            flatDir * cos(clampedPitch) + SIMD3<Float>(0, sin(clampedPitch), 0)
        )

        // Place stage center in world space at distance `d` ahead of the wearer.
        let worldPos = headPos + forward * cfg.effectDistance
        stage.position = worldPos

        // Build orthonormal basis where stage `+Z` faces back toward the wearer (`-forward`),
        // `+X` is horizontal right, and `+Y` is upward, then apply subtle slash roll tilt.
        let worldUp = SIMD3<Float>(0, 1, 0)
        let zAxis = -forward // faces wearer
        var xAxis = simd_cross(worldUp, zAxis)
        if simd_length_squared(xAxis) < 1e-6 {
            xAxis = SIMD3<Float>(1, 0, 0)
        } else {
            xAxis = simd_normalize(xAxis)
        }
        let yAxis = simd_normalize(simd_cross(zAxis, xAxis))

        let basisQuat = simd_quatf(simd_float3x3(columns: (xAxis, yAxis, zAxis)))

        // Subtle slash angle from `swingDirection` (mostly horizontal per "一剑开天" visual spec).
        var sDir = swingDirection
        if simd_length_squared(sDir) < 1e-6 {
            sDir = SIMD3<Float>(1, 0, 0)
        }
        sDir = simd_normalize(sDir)
        let rollAngle = max(-0.28, min(0.28, atan2(sDir.y, max(abs(sDir.x), 0.25)) * 0.65))
        let rollQuat = simd_quatf(angle: rollAngle, axis: SIMD3<Float>(0, 0, 1))

        stage.orientation = basisQuat * rollQuat
    }

    // MARK: - Assembly & Reset

    private func assembleModules(on root: Entity, cfg: HeavenSplitterFullConfig) async {
        guard self.root === root else { return }

        let stage = Entity()
        stage.name = "HeavenSplitterFullStage"
        stage.position = SIMD3(0, cfg.fallbackEyeHeight, -cfg.effectDistance)
        root.addChild(stage)
        stageRoot = stage

        let noiseTex = HeavenSplitterFullTextures.sharedAbyssNoiseTexture()

        do {
            try await slashModule.assemble(into: stage, cfg: cfg, noiseTexture: noiseTex)
            try await riftModule.assemble(into: stage, cfg: cfg, noiseTexture: noiseTex)
            try await shockwaveModule.assemble(into: stage, cfg: cfg, noiseTexture: noiseTex)
            try await particlesModule.assemble(into: stage, cfg: cfg, noiseTexture: noiseTex)

            guard self.root === root else { return }
            isBuilt = true
            isPlaying = false
            // Trigger first demonstration slash ~0.45s after entering immersive space.
            idleElapsed = max(0, cfg.mockCycleGap - 0.45)
        } catch {
            print("HeavenSplitterFullController: assemble failed — \(error)")
            isBuilt = false
        }
    }

    private func finishCurrentSlash(cfg: HeavenSplitterFullConfig) {
        isPlaying = false
        activeElapsed = 0
        idleElapsed = 0
        slashModule.resetToIdle(cfg: cfg)
        riftModule.resetToIdle(cfg: cfg)
        shockwaveModule.resetToIdle()
        particlesModule.resetToIdle(cfg: cfg)
    }

    private func presetSwingDirection(index: Int) -> SIMD3<Float> {
        let presets: [SIMD3<Float>] = [
            SIMD3(1.0,  0.00, 0.0), // Pure horizon cut
            SIMD3(1.0,  0.14, 0.0), // Slight upward cleave
            SIMD3(1.0, -0.12, 0.0), // Slight downward cleave
            SIMD3(1.0,  0.05, 0.0)
        ]
        return presets[abs(index) % presets.count]
    }
}
