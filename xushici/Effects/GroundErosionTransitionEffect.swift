//
//  GroundErosionTransitionEffect.swift
//  xushici
//
//  worldTransitionGroundErosion — feet energy → ground/wall/ceiling crawl → full occlusion → mixed→full.
//

import RealityKit
import SwiftUI
import UIKit

@MainActor
final class GroundErosionTransitionEffect {
    private var root: Entity?
    private var energyRoot: Entity?
    private var feetRing: ModelEntity?
    private var feetRingInner: ModelEntity?
    private var groundBloom: ModelEntity?
    private var edgeCore: ModelEntity?
    private var edgeMid: ModelEntity?
    private var edgeFray: ModelEntity?
    private var wallCrawl: ModelEntity?
    private var ceilingWash: ModelEntity?
    private var stormShell: ModelEntity?
    private var occlusionShell: ModelEntity?
    private var particles: Entity?
    private var veil: ModelEntity?
    private var virtualWorld: Entity?
    private var runTask: Task<Void, Never>?

    private let controller: GroundErosionTransitionController
    private let immersion: GroundErosionImmersionManager
    private let groundDetector = GroundErosionGroundDetector()
    private var config: GroundErosionConfig

    private(set) var isBuilt = false
    private var immersionRequested = false
    private var immersionConfirmed = false
    private var originLocked = false
    private var edgeSpin: Float = 0

    init(config: GroundErosionConfig = .default) {
        self.config = config
        self.controller = GroundErosionTransitionController(config: config)
        self.immersion = GroundErosionImmersionManager()
    }

    func attachIfNeeded(into content: RealityViewContent) {
        guard let root else { return }
        if root.parent == nil {
            content.add(root)
        }
    }

    func setSpeedMultiplier(_ multiplier: Float) {
        config.speedMultiplier = multiplier
        controller.setSpeedMultiplier(multiplier)
    }

    func teardown() {
        runTask?.cancel()
        runTask = nil
        groundDetector.stop()
        [
            feetRing, feetRingInner, groundBloom, edgeCore, edgeMid, edgeFray,
            wallCrawl, ceilingWash, stormShell, occlusionShell, veil
        ].forEach { $0?.removeFromParent() }
        particles?.removeFromParent()
        virtualWorld?.removeFromParent()
        energyRoot?.removeFromParent()
        root?.removeFromParent()

        feetRing = nil
        feetRingInner = nil
        groundBloom = nil
        edgeCore = nil
        edgeMid = nil
        edgeFray = nil
        wallCrawl = nil
        ceilingWash = nil
        stormShell = nil
        occlusionShell = nil
        particles = nil
        veil = nil
        virtualWorld = nil
        energyRoot = nil
        root = nil
        isBuilt = false
        immersionRequested = false
        immersionConfirmed = false
        originLocked = false
        edgeSpin = 0
        controller.reset()
        immersion.resetState()
    }

    // MARK: - Build / run

    func buildAndRun(
        into content: RealityViewContent,
        startProgress: Float,
        speedMultiplier: Float = 1,
        currentStyle: @escaping () -> ImmersionStyle,
        applyStyle: @escaping (ImmersionStyle) -> Void,
        onProgress: @escaping (Float) -> Void,
        onFinished: @escaping () -> Void
    ) {
        teardown()
        immersion.resetToMixed(applyStyle: applyStyle)
        setSpeedMultiplier(speedMultiplier)

        let root = Entity()
        root.name = "GroundErosionRoot"

        let energyRoot = Entity()
        energyRoot.name = "GroundErosionEnergyRoot"
        root.addChild(energyRoot)

        let ring = makeFeetRingOuter()
        energyRoot.addChild(ring)
        let ringInner = makeFeetRingInner()
        energyRoot.addChild(ringInner)

        let bloom = GroundErosionEnergyVisuals.makeGroundBloom()
        energyRoot.addChild(bloom)
        let core = GroundErosionEnergyVisuals.makeEdgeCore()
        energyRoot.addChild(core)
        let mid = GroundErosionEnergyVisuals.makeEdgeMid()
        energyRoot.addChild(mid)
        let fray = GroundErosionEnergyVisuals.makeEdgeFray()
        energyRoot.addChild(fray)

        let wall = GroundErosionEnergyVisuals.makeWallCrawl()
        energyRoot.addChild(wall)
        let ceiling = GroundErosionEnergyVisuals.makeCeilingWash()
        energyRoot.addChild(ceiling)

        let particles = makeSoftParticles()
        energyRoot.addChild(particles)

        // Soft tint veil (aesthetic) + opaque occlusion shell (true passthrough cover).
        let veil = makeVeilSphere()
        root.addChild(veil)
        let storm = GroundErosionEnergyVisuals.makeStormShell(opacity: 0, scale: 9.5)
        root.addChild(storm)
        let occlusion = GroundErosionEnergyVisuals.makeOcclusionShell()
        root.addChild(occlusion)

        let world = makePreloadedVirtualWorld()
        world.isEnabled = false
        root.addChild(world)

        content.add(root)

        self.root = root
        self.energyRoot = energyRoot
        self.feetRing = ring
        self.feetRingInner = ringInner
        self.groundBloom = bloom
        self.edgeCore = core
        self.edgeMid = mid
        self.edgeFray = fray
        self.wallCrawl = wall
        self.ceilingWash = ceiling
        self.particles = particles
        self.veil = veil
        self.stormShell = storm
        self.occlusionShell = occlusion
        self.virtualWorld = world
        self.isBuilt = true

        let clamped = max(0, min(1, startProgress))
        applyVisuals(progress: clamped)
        controller.start(from: clamped)
        onProgress(clamped)

        runTask = Task { @MainActor in
            await groundDetector.start()
            applyOrigin(groundDetector.refreshOrigin(), lock: false)

            if clamped < 0.001 {
                try? await Task.sleep(for: .seconds(config.settleDelaySeconds))
            }
            guard !Task.isCancelled else { return }

            await runTimeline(
                currentStyle: currentStyle,
                applyStyle: applyStyle,
                onProgress: onProgress
            )
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }

    func buildCompleted(into content: RealityViewContent) {
        teardown()

        let root = Entity()
        root.name = "GroundErosionRoot"
        let world = makePreloadedVirtualWorld()
        world.isEnabled = true
        root.addChild(world)
        content.add(root)

        self.root = root
        self.virtualWorld = world
        self.isBuilt = true
        immersionConfirmed = true
        controller.markCompleted()
    }

    // MARK: - Timeline

    private func runTimeline(
        currentStyle: @escaping () -> ImmersionStyle,
        applyStyle: @escaping (ImmersionStyle) -> Void,
        onProgress: @escaping (Float) -> Void
    ) async {
        let frameNanos: UInt64 = 11_111_111
        var confirmDeadline: TimeInterval?
        let originLockProgress: Float = 0.12
        var lastNow = CACurrentMediaTime()

        while !Task.isCancelled {
            let now = CACurrentMediaTime()
            let dt = Float(max(0, now - lastNow))
            lastNow = now
            let p = controller.tick(now: now)

            // Slow counter-rotation so the irregular lip feels alive without remeshing.
            edgeSpin += dt * 0.18 * config.speedMultiplier
            applyEdgeSpin()

            if !originLocked {
                applyOrigin(groundDetector.refreshOrigin(), lock: false)
                if p >= originLockProgress {
                    originLocked = true
                }
            }

            applyVisuals(progress: p)
            onProgress(p)

            immersion.observeCurrentStyle(currentStyle())

            // Only request full once occlusion is solid (progress past veilOpaque + small hold).
            let coverReady = occlusionCoverage(for: p) >= 0.995
            if !immersionRequested, p >= config.immersionRequestProgress, coverReady {
                immersionRequested = true
                immersion.requestFull(applyStyle: applyStyle)
                confirmDeadline = now + config.immersionConfirmTimeoutSeconds
            }

            if immersionRequested, !immersionConfirmed {
                if immersion.state == .full {
                    immersionConfirmed = true
                    virtualWorld?.isEnabled = true
                } else if let deadline = confirmDeadline, now >= deadline {
                    if immersion.canRetry {
                        immersion.retryFull(applyStyle: applyStyle)
                        confirmDeadline = now + config.immersionConfirmTimeoutSeconds
                    } else {
                        immersion.markFailed()
                        virtualWorld?.isEnabled = true
                        immersionConfirmed = true
                    }
                }
            }

            if controller.playback == .completed, immersionConfirmed {
                applyVisuals(progress: 1)
                onProgress(1)
                clearTransientEnergy()
                groundDetector.stop()
                return
            }

            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func clearTransientEnergy() {
        feetRing?.isEnabled = false
        feetRingInner?.isEnabled = false
        groundBloom?.isEnabled = false
        edgeCore?.isEnabled = false
        edgeMid?.isEnabled = false
        edgeFray?.isEnabled = false
        wallCrawl?.isEnabled = false
        ceilingWash?.isEnabled = false
        particles?.isEnabled = false
        stormShell?.isEnabled = false
        veil?.isEnabled = false
        occlusionShell?.isEnabled = false
    }

    private func applyOrigin(_ origin: GroundErosionOrigin, lock: Bool) {
        energyRoot?.position = origin.position
        if lock { originLocked = true }
    }

    private func applyEdgeSpin() {
        let yaw = simd_quatf(angle: edgeSpin, axis: SIMD3(0, 1, 0))
        let yawOpp = simd_quatf(angle: -edgeSpin * 0.65, axis: SIMD3(0, 1, 0))
        edgeMid?.orientation = yaw
        edgeFray?.orientation = yawOpp
        edgeCore?.orientation = simd_quatf(angle: edgeSpin * 0.35, axis: SIMD3(0, 1, 0))
    }

    // MARK: - Visuals

    /// 0…1 how completely the opaque shell covers passthrough.
    private func occlusionCoverage(for p: Float) -> Float {
        let start = config.veilOpaqueProgress * 0.55
        let fullAt = config.veilOpaqueProgress
        if immersionConfirmed {
            // Peel only after full is confirmed and world is live.
            let peelStart = max(fullAt, config.immersionRequestProgress)
            let peel = smoothstep(peelStart, 1.0, p)
            return max(0, 1 - easeOutCubic(peel))
        }
        return smoothstep(start, fullAt, p)
    }

    private func applyVisuals(progress linear: Float) {
        let p = max(0, min(1, linear))
        let p1 = GroundErosionEnergyVisuals.phase1End
        let p2 = GroundErosionEnergyVisuals.phase2End
        let p3 = GroundErosionEnergyVisuals.phase3End

        // --- Phase 1: feet ring ---
        let ringT = min(1, p / max(0.001, p1))
        let ringScale = 0.25 + easeOutCubic(ringT) * 0.9
        feetRing?.scale = SIMD3(repeating: ringScale)
        feetRingInner?.scale = SIMD3(repeating: ringScale * 0.72)
        let pulse = Float(sin(Double(p) * Double.pi * 2.0))
        let glow = config.glowIntensity * (0.55 + 0.45 * pulse)
        let ringFade = 1 - smoothstep(p2, p3, p)
        setRingColor(feetRing, alpha: glow * 0.9 * ringFade)
        setRingColor(feetRingInner, alpha: glow * 0.55 * ringFade, brighter: true)

        // --- Phase 2: ground bloom + refined edge stack ---
        let groundT = smoothstep(p1 * 0.55, p2, p)
        let groundRadius = (0.35 + groundT * 8.0) * config.propagationSpeed
        groundBloom?.scale = SIMD3(groundRadius, 1, groundRadius)
        edgeCore?.scale = SIMD3(groundRadius, 1, groundRadius)
        edgeMid?.scale = SIMD3(groundRadius, 1, groundRadius)
        edgeFray?.scale = SIMD3(groundRadius, 1, groundRadius)

        let cover = occlusionCoverage(for: p)
        let edgeFade = 1 - smoothstep(0.85, 1.0, cover)

        GroundErosionEnergyVisuals.setUnlitAlpha(
            groundBloom,
            color: UIColor(red: 0.38, green: 0.72, blue: 1.0, alpha: 1),
            alpha: (0.18 + groundT * 0.45) * edgeFade
        )
        GroundErosionEnergyVisuals.setUnlitAlpha(
            edgeCore,
            color: UIColor(red: 0.95, green: 0.99, blue: 1.0, alpha: 1),
            alpha: (0.35 + groundT * 0.55) * edgeFade * (0.75 + 0.25 * pulse)
        )
        GroundErosionEnergyVisuals.setUnlitAlpha(
            edgeMid,
            color: UIColor(red: 0.55, green: 0.86, blue: 1.0, alpha: 1),
            alpha: (0.3 + groundT * 0.5) * edgeFade
        )
        GroundErosionEnergyVisuals.setUnlitAlpha(
            edgeFray,
            color: UIColor(red: 0.75, green: 0.93, blue: 1.0, alpha: 1),
            alpha: (0.18 + groundT * 0.35) * edgeFade * (0.7 + 0.3 * abs(pulse))
        )

        let wallT = smoothstep(p1 + 0.05, p2, p)
        let wallRadius = 0.6 + wallT * 6.0 * config.propagationSpeed
        let wallHeight = 0.3 + wallT * 2.8
        wallCrawl?.scale = SIMD3(wallRadius, wallHeight, wallRadius)
        wallCrawl?.position = SIMD3(0, wallHeight * 0.5, 0)
        GroundErosionEnergyVisuals.setUnlitAlpha(
            wallCrawl,
            color: UIColor(red: 0.5, green: 0.82, blue: 1.0, alpha: 1),
            alpha: (0.1 + wallT * 0.32) * edgeFade
        )

        let ceilT = smoothstep(p1 + 0.12, p2 + 0.05, p)
        let ceilRadius = 0.5 + ceilT * 6.5 * config.propagationSpeed
        ceilingWash?.scale = SIMD3(ceilRadius, 1, ceilRadius)
        ceilingWash?.position = SIMD3(0, 1.8 + ceilT * 1.2, 0)
        GroundErosionEnergyVisuals.setUnlitAlpha(
            ceilingWash,
            color: UIColor(red: 0.55, green: 0.85, blue: 1.0, alpha: 1),
            alpha: (0.08 + ceilT * 0.35) * edgeFade
        )

        // --- Phase 3: storm + soft veil + opaque occlusion ---
        let stormT = smoothstep(p2, p3, p)
        if var emitter = particles?.components[ParticleEmitterComponent.self] {
            let birthBase = Float(30) * config.particleIntensity
            emitter.mainEmitter.birthRate = birthBase * (0.25 + ringT * 0.5 + stormT * 2.0)
            emitter.emitterShapeSize = SIMD3(0.6 + stormT * 4.0, 0.5 + stormT * 2.4, 0.6 + stormT * 4.0)
            particles?.components.set(emitter)
            particles?.isEnabled = cover < 0.98 && !immersionConfirmed
        }

        // Soft tint (never relied on for full cover).
        let softVeil = stormT * 0.55 * (1 - cover * 0.3)
        setVeilOpacity(softVeil)

        let stormAlpha = stormT * 0.4 * (1 - cover * 0.5)
        GroundErosionEnergyVisuals.setUnlitAlpha(
            stormShell,
            color: UIColor(red: 0.65, green: 0.9, blue: 1.0, alpha: 1),
            alpha: stormAlpha
        )
        if stormAlpha > 0.02 {
            let s: Float = 8.5 + stormT * 3.0
            stormShell?.scale = SIMD3(-s, s, s)
        }

        // Opaque shell — this is what fully hides passthrough before style switch.
        GroundErosionEnergyVisuals.setOcclusionOpacity(occlusionShell, opacity: cover)
        if cover > 0.01 {
            let s: Float = 10 + stormT * 2
            occlusionShell?.scale = SIMD3(-s, s, s)
        }

        if immersionConfirmed, cover < 0.05, p > 0.95 {
            clearTransientEnergy()
        }
    }

    private func setRingColor(_ entity: ModelEntity?, alpha: Float, brighter: Bool = false) {
        guard let entity else { return }
        let a = max(0, min(1, alpha))
        let color = brighter
            ? UIColor(red: 0.85, green: 0.95, blue: 1.0, alpha: CGFloat(a))
            : UIColor(red: 0.45, green: 0.78, blue: 1.0, alpha: CGFloat(a))
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: a))
        entity.model?.materials = [mat]
        entity.isEnabled = a > 0.03
    }

    private func setVeilOpacity(_ alpha: Float) {
        guard let veil else { return }
        let a = max(0, min(1, alpha))
        var mat = UnlitMaterial(color: UIColor(red: 0.55, green: 0.82, blue: 1.0, alpha: CGFloat(a)))
        mat.blending = .transparent(opacity: .init(floatLiteral: a))
        veil.model?.materials = [mat]
        veil.isEnabled = a > 0.02
    }

    private func easeOutCubic(_ t: Float) -> Float {
        let u = 1 - t
        return 1 - u * u * u
    }

    private func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - edge0) / max(0.0001, edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }

    // MARK: - Helpers

    private func makeFeetRingOuter() -> ModelEntity {
        let mesh = GroundErosionEnergyVisuals.makeAnnulusMesh(
            innerRadius: 0.32, outerRadius: 0.48, y: 0, segments: 72, outerNoise: 0.05
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 0.85))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.85))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionFeetRingOuter"
        return entity
    }

    private func makeFeetRingInner() -> ModelEntity {
        let mesh = GroundErosionEnergyVisuals.makeAnnulusMesh(
            innerRadius: 0.18, outerRadius: 0.28, y: 0.008, segments: 56
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.85, green: 0.95, blue: 1.0, alpha: 0.6))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.6))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionFeetRingInner"
        return entity
    }

    private func makeSoftParticles() -> Entity {
        let entity = Entity()
        entity.name = "GroundErosionParticles"
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = SIMD3(0.55, 0.15, 0.55)
        emitter.birthLocation = .volume
        emitter.speed = 0.12
        emitter.speedVariation = 0.08
        emitter.mainEmitter.birthRate = 12
        emitter.mainEmitter.lifeSpan = 1.1
        emitter.mainEmitter.lifeSpanVariation = 0.4
        emitter.mainEmitter.size = 0.012
        emitter.mainEmitter.sizeVariation = 0.008
        emitter.mainEmitter.spreadingAngle = .pi / 3
        emitter.mainEmitter.color = .constant(.single(UIColor(red: 0.7, green: 0.9, blue: 1.0, alpha: 0.75)))
        emitter.isEmitting = true
        entity.components.set(emitter)
        return entity
    }

    private func makeVeilSphere() -> ModelEntity {
        var mat = UnlitMaterial(color: UIColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 0.0))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.0))
        let entity = ModelEntity(mesh: .generateSphere(radius: 1), materials: [mat])
        entity.name = "GroundErosionVeil"
        entity.scale = SIMD3(-8, 8, 8)
        entity.isEnabled = false
        return entity
    }

    private func makePreloadedVirtualWorld() -> Entity {
        let world = Entity()
        world.name = "GroundErosionVirtualWorld"

        let texture = SkyboxFactory.makeStarfieldTexture()
        let sky = SkyboxFactory.makeSkySphere(texture: texture, opacity: 1)
        sky.name = "GroundErosionSky"
        sky.scale = SIMD3(-60, 60, 60)
        world.addChild(sky)

        let ground = SkyboxFactory.makeGroundDisk()
        world.addChild(ground)
        _ = StylizedFlowerFactory.makeFlowerRing(parentedTo: world)
        return world
    }
}
