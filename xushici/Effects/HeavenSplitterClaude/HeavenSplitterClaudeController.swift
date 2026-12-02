//
//  HeavenSplitterClaudeController.swift
//  xushici
//
//  一剑开天 · Claude 制作（EffectID.heavenSplitterClaude）— orchestrator.
//  Made by Claude.
//
//  Owns the stage entity, locks it in world space in front of the wearer at trigger time,
//  drives every module from `HSCTimeline`, and guarantees a fixed entity budget across
//  any number of re-triggers.
//

import ARKit
import QuartzCore
import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class HeavenSplitterClaudeController {

    private(set) var config: HeavenSplitterClaudeConfig

    private var root: Entity?
    private var stage: Entity?

    private let slash = HSCSlashEffect()
    private let rift = HSCRiftEffect()
    private let shockwave = HSCShockwaveEffect()
    private let particles = HSCParticlesEffect()
    private let residual = HSCResidualEffect()

    private let arSession = ARKitSession()
    private let worldTracking = WorldTrackingProvider()
    private var trackingRunning = false

    private(set) var isBuilt = false
    private(set) var isPlaying = false
    private var elapsed: Float = 0
    private var idle: Float = 0
    private var activeDuration: Float = 2.5
    private var cutIndex: UInt64 = 0
    /// Bumped on every build/teardown so a stale async assembly never attaches to a dead root.
    private var generation = 0

    private static let rollPresets: [Float] = [0, 0.07, -0.06, 0.03]

    init(config: HeavenSplitterClaudeConfig = .default) {
        var cfg = config.clamped()
        if UIAccessibility.isReduceMotionEnabled {
            cfg.reducedMotion = true
        }
        self.config = cfg
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        let root = Entity()
        root.name = "HeavenSplitterClaudeRoot"
        content.add(root)
        self.root = root

        let token = generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.startWorldTracking(token: token)
            await self.assemble(on: root, token: token)
        }
    }

    func teardown() {
        generation &+= 1
        slash.teardown()
        rift.teardown()
        shockwave.teardown()
        particles.teardown()
        residual.teardown()
        stage = nil
        root?.removeFromParent()
        root = nil
        if trackingRunning {
            arSession.stop()
            trackingRunning = false
        }
        isBuilt = false
        isPlaying = false
        elapsed = 0
        idle = 0
    }

    // MARK: - Playback

    func tick(deltaTime: Float, autoLoop: Bool) {
        guard isBuilt else { return }
        let dt = max(0, min(deltaTime, 0.05))
        particles.update(dt: dt)

        guard isPlaying else {
            idle += dt
            if autoLoop, idle >= config.autoLoopGap {
                triggerSlash()
            }
            return
        }

        let previous = elapsed
        elapsed += dt
        if !config.slashOnly {
            for event in HSCTimeline.events(from: previous, to: elapsed, duration: activeDuration) {
                handle(event)
            }
        }
        if elapsed >= activeDuration {
            finish()
            return
        }
        apply(elapsed: elapsed)
    }

    /// Starts a fresh cut, cancelling whatever is on screen. Returns `false` until assets are ready.
    @discardableResult
    func triggerSlash() -> Bool {
        guard isBuilt, stage != nil else { return false }
        resetModules()

        cutIndex &+= 1
        placeStage(roll: Self.rollPresets[Int(cutIndex % UInt64(Self.rollPresets.count))])
        rift.reseed(cutIndex &* 7919 &+ 17)
        slash.setDirection(cutIndex % 2 == 0 ? -1 : 1)

        activeDuration = config.reducedMotion ? min(1.6, config.totalDuration * 0.65) : config.totalDuration
        elapsed = 0
        idle = 0
        isPlaying = true
        apply(elapsed: 0.001)
        return true
    }

    // MARK: - Private

    private func apply(elapsed t: Float) {
        let frame = HSCTimeline.sample(elapsed: t, duration: activeDuration, shockwaveDuration: config.shockwaveDuration)
        slash.update(frame, elapsed: t, cfg: config)
        guard !config.slashOnly else { return }
        rift.update(frame, elapsed: t, cfg: config)
        shockwave.update(frame, cfg: config)
        residual.update(frame, elapsed: t)
    }

    private func handle(_ event: HSCEvent) {
        switch event {
        case .sparkBurst:
            if !config.reducedMotion { particles.burstSparks() }
        case .debrisBurst:
            if !config.reducedMotion {
                particles.burstDebris(rift: rift.surface, height: rift.height, cfg: config)
            }
        case .riftMotesOn:
            if !config.reducedMotion { particles.setMotesEmitting(true) }
        case .riftMotesOff:
            particles.setMotesEmitting(false)
        case .residualOn:
            residual.setMotesEmitting(true)
        case .residualOff:
            residual.setMotesEmitting(false)
        }
    }

    private func finish() {
        isPlaying = false
        elapsed = 0
        idle = 0
        slash.reset()
        rift.reset()
        shockwave.reset()
        residual.reset()
        particles.setMotesEmitting(false)
    }

    private func resetModules() {
        slash.reset()
        rift.reset()
        shockwave.reset()
        residual.reset()
        particles.reset()
    }

    private func assemble(on root: Entity, token: Int) async {
        guard token == generation, self.root === root else { return }
        let stage = Entity()
        stage.name = "HeavenSplitterClaudeStage"
        stage.position = SIMD3(0, config.fallbackEyeHeight, -config.effectDistance)
        root.addChild(stage)

        do {
            try await slash.assemble(into: stage, cfg: config)
            try await rift.assemble(into: stage, cfg: config)
            try await shockwave.assemble(into: stage, cfg: config)
            try await particles.assemble(into: stage, cfg: config)
            try await residual.assemble(into: stage, cfg: config)
        } catch {
            print("HeavenSplitterClaudeController: assemble failed — \(error)")
            return
        }
        guard token == generation, self.root === root else { return }
        self.stage = stage
        isBuilt = true
        isPlaying = false
        // First demo cut shortly after the space opens.
        idle = max(0, config.autoLoopGap - 0.5)
    }

    private func startWorldTracking(token: Int) async {
        guard WorldTrackingProvider.isSupported, !trackingRunning else { return }
        do {
            try await arSession.run([worldTracking])
            if token == generation {
                trackingRunning = true
            } else {
                arSession.stop()
            }
        } catch {
            print("HeavenSplitterClaudeController: world tracking unavailable — \(error)")
        }
    }

    /// Locks the stage in world space ahead of the wearer; it does not follow later head motion.
    private func placeStage(roll: Float) {
        guard let stage else { return }

        var head = SIMD3<Float>(0, config.fallbackEyeHeight, 0)
        var forward = SIMD3<Float>(0, 0, -1)
        if trackingRunning,
           worldTracking.state == .running,
           let anchor = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
            let m = anchor.originFromAnchorTransform
            head = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            forward = -SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z)
        }

        let flat = SIMD3<Float>(forward.x, 0, forward.z)
        let flatLength = simd_length(flat)
        let yawDir = flatLength > 1e-4 ? flat / flatLength : SIMD3<Float>(0, 0, -1)
        let pitch = max(-config.maxPitchRadians, min(config.maxPitchRadians, atan2(forward.y, max(flatLength, 1e-4))))
        let aim = simd_normalize(yawDir * cos(pitch) + SIMD3<Float>(0, sin(pitch), 0))

        let zAxis = -aim
        let xAxis = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), zAxis))
        let yAxis = simd_cross(zAxis, xAxis)
        let basis = simd_quatf(simd_float3x3(columns: (xAxis, yAxis, zAxis)))

        stage.position = head + aim * config.effectDistance
        stage.orientation = basis * simd_quatf(angle: roll, axis: SIMD3<Float>(0, 0, 1))
    }
}
