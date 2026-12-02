//
//  HeavenSplitterEffect.swift
//  xushici
//
//  一剑开天 — progressive slash driven by SlashProgress (0…1).
//  Step 4 (complete): SlashFront + SlashTrail + scan-masked gray-white Rift
//  + optional end burst / sparks / debris (`config.enableEndBurstAndParticles`).
//  Endpoint shockwave stays off unless `config.showShockwave`.
//
//  Spec
//  ----
//  Trigger: EffectID.heavenSplitter + triggerSlash / mock auto
//  Owner: HeavenSplitterEffect (controller)
//  Clock: SlashProgress 0→1 over slashTravelDuration (~0.45s)
//  Toggle: config.enableEndBurstAndParticles (false = slash + rift only)
//  Cap: front×1 + trail×1 + rift×1 + shockwave×1 + endBurst×1 + sparks≤80 + debris≤40 + light×1
//  Cleanup: teardown / idle reset idempotent; no re-entry while playing
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class HeavenSplitterEffect {
    var config: HeavenSplitterConfig

    private var root: Entity?
    private var stageRoot: Entity?

    private var frontEntity: ModelEntity?
    private var frontMaterial: ShaderGraphMaterial?
    private var trailEntity: ModelEntity?
    private var trailMaterial: ShaderGraphMaterial?
    private var riftEntity: ModelEntity?
    private var riftMaterial: ShaderGraphMaterial?
    private var bloomLight: Entity?

    // Step 4: end burst + shockwave + pooled streak sparks / flat debris
    private var shockwaveEntity: ModelEntity?
    private var shockwaveMat: UnlitMaterial = UnlitMaterial(color: .white)
    private var endBurstEntity: ModelEntity?
    private var endBurstMat: UnlitMaterial = UnlitMaterial(color: .white)

    private var sparkEntities: [ModelEntity] = []
    private var sparkMats: [UnlitMaterial] = []
    private var sparkDirs: [SIMD3<Float>] = []
    private var sparkSpeeds: [Float] = []
    private var sparkAges: [Float] = []
    private var sparkLives: [Float] = []
    private var sparkSpawned: [Bool] = []
    private var sparkTriggerU: [Float] = []

    private var debrisEntities: [ModelEntity] = []
    private var debrisMats: [UnlitMaterial] = []
    private var debrisDirs: [SIMD3<Float>] = []
    private var debrisSpeeds: [Float] = []
    private var debrisAges: [Float] = []
    private var debrisLives: [Float] = []
    private var debrisSpawned: [Bool] = []
    private var debrisTriggerU: [Float] = []

    private var isBuilt = false
    private var isPlaying = false
    private var phase: Phase = .idle
    private var phaseElapsed: Float = 0
    private var travelDur: Float = 0.45
    private var idleElapsed: Float = 0
    private var mockIndex: Int = 0
    private var flowPhase: Float = 0

    /// Unified slash clock — all modules sync to this.
    private var slashProgress: Float = 0
    private var frontOpacity: Float = 0
    private var trailOpacity: Float = 0
    private var riftOpenProgress: Float = 0
    private var riftOpacity: Float = 0
    private var shockwaveElapsed: Float = -1
    private var endBurstElapsed: Float = -1

    private enum Phase {
        case idle
        /// SlashProgress 0→1; rift scans open right behind tip.
        case travel
        /// Tip/trail fade out, end burst/shockwave fire at progress==1, full rift holds open.
        case hold
        /// Rift closes (riftOpenProgress 1→0) and fades.
        case fade
    }

    init(config: HeavenSplitterConfig = .default) {
        self.config = config
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "HeavenSplitterRoot"
        content.add(root)
        self.root = root

        Task { @MainActor in
            await assemble(on: root, cfg: cfg)
        }
    }

    func prepare(in parent: Entity) async -> Bool {
        teardown()
        config = config.clamped()
        let node = Entity()
        node.name = "TrainingHeavenSplitter"
        parent.addChild(node)
        root = node
        await assemble(on: node, cfg: config)
        guard !Task.isCancelled, root === node else {
            teardown()
            return false
        }
        return isBuilt
    }

    func resetPlayback() {
        phase = .idle
        isPlaying = false
        phaseElapsed = 0
        idleElapsed = 0
        applyIdlePose(cfg: config)
    }

    var canTrigger: Bool { isBuilt && !isPlaying }

    func triggerCombatSlash(origin: SIMD3<Float>, aim: SIMD3<Float>, swing: SIMD3<Float>) {
        guard triggerSlash(swingDirection: swing), let stage = stageRoot else { return }
        stage.position = origin
        stage.orientation = StageMath.basis(xAxis: swing, zAxis: -aim)
        stage.scale = .one
    }

    func teardown() {
        root?.removeFromParent()
        root = nil
        stageRoot = nil
        frontEntity = nil
        frontMaterial = nil
        trailEntity = nil
        trailMaterial = nil
        riftEntity = nil
        riftMaterial = nil
        shockwaveEntity = nil
        endBurstEntity = nil
        bloomLight = nil
        sparkEntities.removeAll(keepingCapacity: true)
        sparkMats.removeAll(keepingCapacity: true)
        sparkDirs.removeAll(keepingCapacity: true)
        sparkSpeeds.removeAll(keepingCapacity: true)
        sparkAges.removeAll(keepingCapacity: true)
        sparkLives.removeAll(keepingCapacity: true)
        sparkSpawned.removeAll(keepingCapacity: true)
        sparkTriggerU.removeAll(keepingCapacity: true)
        debrisEntities.removeAll(keepingCapacity: true)
        debrisMats.removeAll(keepingCapacity: true)
        debrisDirs.removeAll(keepingCapacity: true)
        debrisSpeeds.removeAll(keepingCapacity: true)
        debrisAges.removeAll(keepingCapacity: true)
        debrisLives.removeAll(keepingCapacity: true)
        debrisSpawned.removeAll(keepingCapacity: true)
        debrisTriggerU.removeAll(keepingCapacity: true)
        isBuilt = false
        isPlaying = false
        phase = .idle
        phaseElapsed = 0
        idleElapsed = 0
        slashProgress = 0
        frontOpacity = 0
        trailOpacity = 0
        riftOpenProgress = 0
        riftOpacity = 0
        shockwaveElapsed = -1
        endBurstElapsed = -1
    }

    func tick(deltaTime: Float) {
        guard isBuilt else { return }
        let dt = max(0, min(deltaTime, 0.05))
        let cfg = config.clamped()
        config = cfg
        flowPhase += dt * 0.6

        let burstFXEnabled = cfg.progressiveStep >= 4 && cfg.enableEndBurstAndParticles && !cfg.reducedMotion

        switch phase {
        case .idle:
            idleElapsed += dt
            applyIdlePose(cfg: cfg)
            if cfg.mockAutoTrigger, idleElapsed >= cfg.mockCycleGap {
                let dir = mockSwingDirection(index: mockIndex)
                mockIndex &+= 1
                _ = triggerSlash(swingDirection: dir, speed: 1.2 + Float(mockIndex % 3) * 0.35)
            }

        case .travel:
            phaseElapsed += dt
            let u = min(1, phaseElapsed / max(0.001, travelDur))
            slashProgress = easeOutCubic(u)
            frontOpacity = 1
            trailOpacity = cfg.progressiveStep >= 2 ? smoothstep(0.02, 0.08, slashProgress) : 0
            if cfg.progressiveStep >= 3 {
                riftOpenProgress = cfg.riftOpenProgress
                riftOpacity = 1
            } else {
                riftOpenProgress = 0
                riftOpacity = 0
            }
            if burstFXEnabled {
                tickProgressiveParticles(dt: dt, cfg: cfg)
            } else {
                hideBurstAndParticles()
            }
            pushMaterials(cfg: cfg, burstFXEnabled: burstFXEnabled)
            if u >= 1 {
                slashProgress = 1
                if burstFXEnabled {
                    fireEndBurst(cfg: cfg)
                }
                phase = cfg.progressiveStep >= 3 ? .hold : .fade
                phaseElapsed = 0
                pushMaterials(cfg: cfg, burstFXEnabled: burstFXEnabled)
            }

        case .hold:
            phaseElapsed += dt
            slashProgress = 1
            let frontFadeT = min(1, phaseElapsed / 0.16)
            let trailFadeT = min(1, phaseElapsed / 0.42)
            frontOpacity = max(0, 1 - easeInCubic(frontFadeT))
            trailOpacity = (cfg.progressiveStep >= 2 ? 1 : 0) * max(0, 1 - easeInCubic(trailFadeT))
            riftOpenProgress = cfg.riftOpenProgress
            riftOpacity = 1
            if burstFXEnabled {
                advanceEndBurst(dt: dt)
                tickProgressiveParticles(dt: dt, cfg: cfg)
            } else {
                hideBurstAndParticles()
            }
            pushMaterials(cfg: cfg, burstFXEnabled: burstFXEnabled)
            if phaseElapsed >= cfg.holdDuration {
                phase = .fade
                phaseElapsed = 0
            }

        case .fade:
            phaseElapsed += dt
            slashProgress = 1
            let dur = cfg.progressiveStep >= 3 ? cfg.fadeDuration : 0.42
            let u = min(1, phaseElapsed / max(0.001, dur))
            let e = easeInCubic(u)
            let trailFadeT = min(1, (cfg.holdDuration + phaseElapsed) / 0.42)
            frontOpacity = 0
            trailOpacity = (cfg.progressiveStep >= 2 ? 1 : 0) * max(0, 1 - easeInCubic(trailFadeT))
            riftOpenProgress = cfg.progressiveStep >= 3 ? cfg.riftOpenProgress * max(0, 1 - e) : 0
            riftOpacity = cfg.progressiveStep >= 3 ? max(0, 1 - e) : 0
            if burstFXEnabled {
                advanceEndBurst(dt: dt)
                tickProgressiveParticles(dt: dt, cfg: cfg)
            } else {
                hideBurstAndParticles()
            }
            pushMaterials(cfg: cfg, burstFXEnabled: burstFXEnabled)
            if u >= 1 {
                phase = .idle
                isPlaying = false
                phaseElapsed = 0
                idleElapsed = 0
                slashProgress = 0
                frontOpacity = 0
                trailOpacity = 0
                riftOpenProgress = 0
                riftOpacity = 0
                shockwaveElapsed = -1
                endBurstElapsed = -1
                applyIdlePose(cfg: cfg)
            }
        }
    }

    // MARK: - External trigger

    @discardableResult
    func triggerSlash(swingDirection: SIMD3<Float>, speed: Float? = nil) -> Bool {
        guard isBuilt, !isPlaying else { return false }
        let cfg = config.clamped()
        config = cfg

        alignStage(to: swingDirection)
        travelDur = speed.map { cfg.slashTravelDuration(forSpeed: $0) } ?? cfg.slashTravelDuration
        isPlaying = true
        phase = .travel
        phaseElapsed = 0
        idleElapsed = 0
        slashProgress = 0
        frontOpacity = 1
        trailOpacity = 0
        riftOpenProgress = cfg.progressiveStep >= 3 ? cfg.riftOpenProgress : 0
        riftOpacity = cfg.progressiveStep >= 3 ? 1 : 0
        shockwaveElapsed = -1
        endBurstElapsed = -1
        resetProgressiveParticles()

        let burstFXEnabled = cfg.progressiveStep >= 4 && cfg.enableEndBurstAndParticles && !cfg.reducedMotion
        pushMaterials(cfg: cfg, burstFXEnabled: burstFXEnabled)
        frontEntity?.isEnabled = true
        if cfg.progressiveStep >= 2 {
            trailEntity?.isEnabled = true
        }
        if cfg.progressiveStep >= 3 {
            riftEntity?.isEnabled = true
        }
        return true
    }

    // MARK: - Assemble

    private func assemble(on root: Entity, cfg: HeavenSplitterConfig) async {
        guard self.root === root else { return }
        do {
            var frontMat = try await HeavenSplitterMaterial.makeSlashFront()
            HeavenSplitterMaterial.applySlashFront(
                &frontMat,
                slashProgress: 0,
                frontWidth: cfg.slashFrontWidth,
                frontIntensity: cfg.slashFrontIntensity,
                opacity: 0
            )
            frontMaterial = frontMat

            var trailMat = try await HeavenSplitterMaterial.makeSlashTrail()
            HeavenSplitterMaterial.applySlashTrail(
                &trailMat,
                slashProgress: 0,
                trailLength: cfg.trailLength,
                trailFade: cfg.trailFade,
                intensity: cfg.glowIntensity,
                opacity: 0
            )
            trailMaterial = trailMat

            let interiorTex = HeavenSplitterRiftTexture.makeInteriorTexture(size: 256)
            var riftMat = try await HeavenSplitterMaterial.makeProgressiveRift(interiorTexture: interiorTex)
            HeavenSplitterMaterial.applyProgressiveRift(
                &riftMat,
                slashProgress: 0,
                riftOpenProgress: 0,
                riftEdgeGlow: cfg.riftEdgeGlow,
                riftNoiseStrength: cfg.riftNoiseStrength,
                flowPhase: 0,
                opacity: 0
            )
            riftMaterial = riftMat

            let stage = Entity()
            stage.name = "HeavenSplitterStage"
            stage.position = SIMD3(0, cfg.stageHeight, -cfg.effectDistance)
            root.addChild(stage)
            stageRoot = stage

            let riftMesh = try HeavenSplitterMeshFactory.makeRiftBand(
                width: cfg.effectWidth,
                maxHeight: cfg.riftMaxHeight,
                segments: cfg.lengthSegments
            )
            let rift = ModelEntity(mesh: riftMesh, materials: [riftMat])
            rift.name = "RiftMesh"
            rift.isEnabled = false
            rift.position = SIMD3(0, 0, -0.02)
            stage.addChild(rift)
            riftEntity = rift

            let trailMesh = try HeavenSplitterMeshFactory.makeHorizontalRibbon(
                width: cfg.effectWidth,
                halfHeight: cfg.innerGlowHalfWidth,
                segments: cfg.lengthSegments,
                name: "HeavenTrail"
            )
            let trail = ModelEntity(mesh: trailMesh, materials: [trailMat])
            trail.name = "SlashTrail"
            trail.isEnabled = false
            trail.position = SIMD3(0, 0, 0.01)
            stage.addChild(trail)
            trailEntity = trail

            let frontMesh = try HeavenSplitterMeshFactory.makeHorizontalRibbon(
                width: cfg.effectWidth,
                halfHeight: cfg.coreHalfWidth,
                segments: cfg.lengthSegments,
                name: "HeavenFront"
            )
            let front = ModelEntity(mesh: frontMesh, materials: [frontMat])
            front.name = "SlashFront"
            front.isEnabled = false
            front.position = SIMD3(0, 0, 0.03)
            stage.addChild(front)
            frontEntity = front

            // Shockwave ring at the slash end point (x = +width * 0.5).
            shockwaveMat = makeUnlit(UIColor(red: 0.86, green: 0.86, blue: 0.88, alpha: 1), opacity: 0)
            let ring = ModelEntity(
                mesh: HeavenSplitterMeshFactory.makeRingMesh(majorRadius: 1.0, minorRadius: 0.018),
                materials: [shockwaveMat]
            )
            ring.name = "Shockwave"
            ring.isEnabled = false
            ring.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0))
            ring.position = SIMD3(cfg.effectWidth * 0.48, 0, 0.04)
            stage.addChild(ring)
            shockwaveEntity = ring

            // End-burst diamond/flare bar at the slash end point.
            endBurstMat = makeUnlit(UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1), opacity: 0)
            let burstMesh = MeshResource.generateBox(size: SIMD3(0.45, 0.08, 0.04), cornerRadius: 0.02)
            let burst = ModelEntity(mesh: burstMesh, materials: [endBurstMat])
            burst.name = "EndBurst"
            burst.isEnabled = false
            burst.position = SIMD3(cfg.effectWidth * 0.48, 0, 0.05)
            stage.addChild(burst)
            endBurstEntity = burst

            assembleParticlePools(on: stage, cfg: cfg)

            let lightHost = Entity()
            lightHost.name = "HeavenBloomLight"
            lightHost.position = SIMD3(0, 0, 0.2)
            let light = PointLightComponent(
                color: UIColor(white: 0.92, alpha: 1),
                intensity: 0,
                attenuationRadius: 36
            )
            lightHost.components.set(light)
            stage.addChild(lightHost)
            bloomLight = lightHost

            isBuilt = true
            phase = .idle
            idleElapsed = cfg.mockCycleGap * 0.55
        } catch {
            print("HeavenSplitterEffect: assemble failed — \(error)")
            isBuilt = false
        }
    }

    private func assembleParticlePools(on parent: Entity, cfg: HeavenSplitterConfig) {
        sparkEntities.removeAll(keepingCapacity: true)
        sparkMats.removeAll(keepingCapacity: true)
        sparkDirs.removeAll(keepingCapacity: true)
        sparkSpeeds.removeAll(keepingCapacity: true)
        sparkAges.removeAll(keepingCapacity: true)
        sparkLives.removeAll(keepingCapacity: true)
        sparkSpawned.removeAll(keepingCapacity: true)
        sparkTriggerU.removeAll(keepingCapacity: true)

        let sparkMesh = MeshResource.generateBox(size: SIMD3(0.16, 0.012, 0.012), cornerRadius: 0.004)
        for i in 0..<cfg.sparkCount {
            let mat = makeUnlit(UIColor(white: 0.92, alpha: 1), opacity: 0)
            let spark = ModelEntity(mesh: sparkMesh, materials: [mat])
            spark.name = "SlashSpark_\(i)"
            spark.isEnabled = false
            parent.addChild(spark)
            sparkEntities.append(spark)
            sparkMats.append(mat)

            let signY: Float = (i % 2 == 0) ? 1 : -1
            let spreadY = signY * (0.25 + 0.65 * Float(i % 5) / 4)
            let spreadZ = (Float(i % 7) / 6 - 0.5) * 0.45
            let dir = simd_normalize(SIMD3(0.55 + 0.45 * Float(i % 3) / 2, spreadY, spreadZ))
            sparkDirs.append(dir)
            sparkSpeeds.append(3.2 + 4.5 * Float(i % 6) / 5)
            sparkAges.append(0)
            sparkLives.append(0.35 + 0.35 * Float(i % 5) / 4)
            sparkSpawned.append(false)
            sparkTriggerU.append(Float(i + 1) / Float(max(cfg.sparkCount + 1, 2)))
        }

        debrisEntities.removeAll(keepingCapacity: true)
        debrisMats.removeAll(keepingCapacity: true)
        debrisDirs.removeAll(keepingCapacity: true)
        debrisSpeeds.removeAll(keepingCapacity: true)
        debrisAges.removeAll(keepingCapacity: true)
        debrisLives.removeAll(keepingCapacity: true)
        debrisSpawned.removeAll(keepingCapacity: true)
        debrisTriggerU.removeAll(keepingCapacity: true)

        for i in 0..<cfg.debrisCount {
            let mat = makeUnlit(UIColor(white: 0.55, alpha: 1), opacity: 0)
            let size: Float = 0.035 + 0.045 * Float(i % 4) / 3
            let shardMesh = MeshResource.generateBox(
                size: SIMD3(size * 1.4, size * 0.25, size * 0.6),
                cornerRadius: size * 0.05
            )
            let shard = ModelEntity(mesh: shardMesh, materials: [mat])
            shard.name = "RiftDebris_\(i)"
            shard.isEnabled = false
            parent.addChild(shard)
            debrisEntities.append(shard)
            debrisMats.append(mat)

            let signY: Float = (i % 2 == 0) ? 1 : -1
            let dir = simd_normalize(SIMD3(
                (Float(i % 5) / 4 - 0.5) * 0.6,
                signY * (0.35 + 0.5 * Float(i % 4) / 3),
                0.35 + 0.45 * Float(i % 3) / 2
            ))
            debrisDirs.append(dir)
            debrisSpeeds.append(1.1 + 1.8 * Float(i % 5) / 4)
            debrisAges.append(0)
            debrisLives.append(0.75 + 0.65 * Float(i % 5) / 4)
            debrisSpawned.append(false)
            debrisTriggerU.append(min(0.96, Float(i + 1) / Float(max(cfg.debrisCount + 1, 2)) + 0.04))
        }
    }

    // MARK: - Step 4 burst & particles

    private func fireEndBurst(cfg: HeavenSplitterConfig) {
        shockwaveElapsed = 0
        endBurstElapsed = 0
        let endX = cfg.effectWidth * 0.48
        shockwaveEntity?.position = SIMD3(endX, 0, 0.04)
        endBurstEntity?.position = SIMD3(endX, 0, 0.05)
    }

    private func advanceEndBurst(dt: Float) {
        if shockwaveElapsed >= 0 {
            shockwaveElapsed += dt
        }
        if endBurstElapsed >= 0 {
            endBurstElapsed += dt
        }
    }

    private func resetProgressiveParticles() {
        for i in sparkEntities.indices {
            sparkSpawned[i] = false
            sparkAges[i] = 0
            setOpacity(&sparkMats[i], on: sparkEntities[i], 0)
            sparkEntities[i].isEnabled = false
        }
        for i in debrisEntities.indices {
            debrisSpawned[i] = false
            debrisAges[i] = 0
            setOpacity(&debrisMats[i], on: debrisEntities[i], 0)
            debrisEntities[i].isEnabled = false
        }
    }

    private func hideBurstAndParticles() {
        setOpacity(&shockwaveMat, on: shockwaveEntity, 0)
        shockwaveEntity?.isEnabled = false
        setOpacity(&endBurstMat, on: endBurstEntity, 0)
        endBurstEntity?.isEnabled = false
        for i in sparkEntities.indices {
            setOpacity(&sparkMats[i], on: sparkEntities[i], 0)
            sparkEntities[i].isEnabled = false
        }
        for i in debrisEntities.indices {
            setOpacity(&debrisMats[i], on: debrisEntities[i], 0)
            debrisEntities[i].isEnabled = false
        }
    }

    private func tickProgressiveParticles(dt: Float, cfg: HeavenSplitterConfig) {
        // Sparks spawn strictly as SlashProgress passes their trigger U.
        for i in sparkEntities.indices {
            if !sparkSpawned[i], slashProgress >= sparkTriggerU[i] {
                sparkSpawned[i] = true
                sparkAges[i] = 0
                let x = (sparkTriggerU[i] - 0.5) * cfg.effectWidth
                sparkEntities[i].position = SIMD3(x, 0, 0.03)
                sparkEntities[i].isEnabled = true
            }
            guard sparkSpawned[i] else { continue }
            sparkAges[i] += dt
            let t = sparkAges[i] / max(0.001, sparkLives[i])
            if t >= 1 {
                setOpacity(&sparkMats[i], on: sparkEntities[i], 0)
                sparkEntities[i].isEnabled = false
                continue
            }
            sparkEntities[i].position += sparkDirs[i] * sparkSpeeds[i] * dt
            let alpha = (1 - t) * (t < 0.12 ? t / 0.12 : 1)
            setOpacity(&sparkMats[i], on: sparkEntities[i], alpha)
            sparkEntities[i].isEnabled = alpha > 0.02
        }

        // Debris shards spawn slightly behind the tip where rift tears open.
        for i in debrisEntities.indices {
            if !debrisSpawned[i], slashProgress >= debrisTriggerU[i] {
                debrisSpawned[i] = true
                debrisAges[i] = 0
                let x = (debrisTriggerU[i] - 0.5) * cfg.effectWidth
                debrisEntities[i].position = SIMD3(x, 0, 0.0)
                debrisEntities[i].isEnabled = true
            }
            guard debrisSpawned[i] else { continue }
            debrisAges[i] += dt
            let t = debrisAges[i] / max(0.001, debrisLives[i])
            if t >= 1 {
                setOpacity(&debrisMats[i], on: debrisEntities[i], 0)
                debrisEntities[i].isEnabled = false
                continue
            }
            debrisEntities[i].position += debrisDirs[i] * debrisSpeeds[i] * dt
            debrisEntities[i].orientation *= simd_quatf(angle: dt * 2.4, axis: debrisDirs[i])
            let alpha = (1 - t) * 0.85
            setOpacity(&debrisMats[i], on: debrisEntities[i], alpha)
            debrisEntities[i].isEnabled = alpha > 0.02
        }
    }

    // MARK: - Pose / materials

    private func alignStage(to swingDirection: SIMD3<Float>) {
        guard let stage = stageRoot else { return }
        var dir = swingDirection
        if simd_length_squared(dir) < 1e-8 {
            dir = SIMD3(1, 0.15, 0)
        }
        dir = simd_normalize(dir)

        let flat = SIMD3(dir.x, 0, dir.z)
        let flatLen = simd_length(flat)
        let yaw: Float = flatLen > 1e-5 ? atan2(dir.x, -dir.z) * 0.15 : 0
        let roll = atan2(dir.y, max(flatLen, 1e-5))
        let qYaw = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
        let qRoll = simd_quatf(angle: roll * 0.85, axis: SIMD3(0, 0, 1))
        stage.orientation = qYaw * qRoll
    }

    private func pushMaterials(cfg: HeavenSplitterConfig, burstFXEnabled: Bool) {
        if var mat = frontMaterial {
            HeavenSplitterMaterial.applySlashFront(
                &mat,
                slashProgress: slashProgress,
                frontWidth: cfg.slashFrontWidth,
                frontIntensity: cfg.slashFrontIntensity,
                opacity: frontOpacity
            )
            frontMaterial = mat
            frontEntity?.model?.materials = [mat]
            frontEntity?.isEnabled = frontOpacity > 0.02
        }

        let trailOn = cfg.progressiveStep >= 2 && trailOpacity > 0.02
        if var tMat = trailMaterial {
            HeavenSplitterMaterial.applySlashTrail(
                &tMat,
                slashProgress: slashProgress,
                trailLength: cfg.trailLength,
                trailFade: cfg.trailFade,
                intensity: cfg.glowIntensity * 0.95,
                opacity: trailOn ? trailOpacity : 0
            )
            trailMaterial = tMat
            trailEntity?.model?.materials = [tMat]
        }
        trailEntity?.isEnabled = trailOn

        let riftOn = cfg.progressiveStep >= 3 && riftOpacity > 0.02 && riftOpenProgress > 0.01 && slashProgress > 0.005
        if var rMat = riftMaterial {
            HeavenSplitterMaterial.applyProgressiveRift(
                &rMat,
                slashProgress: slashProgress,
                riftOpenProgress: riftOn ? riftOpenProgress : 0,
                riftEdgeGlow: cfg.riftEdgeGlow,
                riftNoiseStrength: cfg.riftNoiseStrength,
                flowPhase: flowPhase,
                opacity: riftOn ? riftOpacity : 0
            )
            riftMaterial = rMat
            riftEntity?.model?.materials = [rMat]
        }
        riftEntity?.isEnabled = riftOn

        // Shockwave + end burst (only when toggled on).
        var burstLightBoost: Float = 0
        if burstFXEnabled, cfg.showShockwave, shockwaveElapsed >= 0 {
            let swU = min(1, shockwaveElapsed / max(0.001, cfg.shockwaveDuration))
            let swAlpha = swU < 0.98 ? (1 - easeOutCubic(swU)) * 0.65 : 0
            setOpacity(&shockwaveMat, on: shockwaveEntity, swAlpha)
            shockwaveEntity?.scale = SIMD3(repeating: mix(0.25, 9.0, easeOutCubic(swU)))
            shockwaveEntity?.isEnabled = swAlpha > 0.02
        } else {
            setOpacity(&shockwaveMat, on: shockwaveEntity, 0)
            shockwaveEntity?.isEnabled = false
        }

        if burstFXEnabled, endBurstElapsed >= 0 {
            let bU = min(1, endBurstElapsed / 0.24)
            let bAlpha = bU < 0.98 ? (1 - easeOutCubic(bU)) * 0.95 : 0
            setOpacity(&endBurstMat, on: endBurstEntity, bAlpha)
            let sx = mix(1.0, 5.5, easeOutCubic(bU))
            let sy = mix(1.0, 2.2, easeOutCubic(bU))
            endBurstEntity?.scale = SIMD3(sx, sy, 1)
            endBurstEntity?.isEnabled = bAlpha > 0.02
            burstLightBoost = bAlpha * 55_000
        } else {
            setOpacity(&endBurstMat, on: endBurstEntity, 0)
            endBurstEntity?.isEnabled = false
        }

        if let lightHost = bloomLight {
            let x = (slashProgress - 0.5) * cfg.effectWidth
            lightHost.position = SIMD3(x, 0, 0.2)
            let bluePulse = max(0, sin(flowPhase * 2.6) * 0.5 + 0.5)
            if var light = lightHost.components[PointLightComponent.self] {
                light.intensity = frontOpacity * cfg.slashFrontIntensity * 42_000
                    + trailOpacity * 12_000
                    + riftOpacity * riftOpenProgress * (12_000 + bluePulse * 26_000)
                    + burstLightBoost
                lightHost.components.set(light)
            }
        }
    }

    private func applyIdlePose(cfg: HeavenSplitterConfig) {
        slashProgress = 0
        frontOpacity = 0
        trailOpacity = 0
        riftOpenProgress = 0
        riftOpacity = 0
        shockwaveElapsed = -1
        endBurstElapsed = -1
        hideBurstAndParticles()
        pushMaterials(cfg: cfg, burstFXEnabled: false)
        frontEntity?.isEnabled = false
        trailEntity?.isEnabled = false
        riftEntity?.isEnabled = false
    }

    private func mockSwingDirection(index: Int) -> SIMD3<Float> {
        let table: [SIMD3<Float>] = [
            SIMD3(1, 0.05, 0),
            SIMD3(0.85, 0.35, 0.08),
            SIMD3(0.9, -0.25, 0),
            SIMD3(-1, 0.12, 0.05)
        ]
        return table[index % table.count]
    }

    // MARK: - Helpers

    private func makeUnlit(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: max(0, min(1, opacity))))
        return mat
    }

    private func setOpacity(_ mat: inout UnlitMaterial, on entity: ModelEntity?, _ opacity: Float) {
        guard let entity else { return }
        mat.blending = .transparent(opacity: .init(floatLiteral: max(0, min(1, opacity))))
        entity.model?.materials = [mat]
    }
}

// MARK: - Math

private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    a + (b - a) * t
}

private func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - e0) / max(0.0001, e1 - e0)))
    return t * t * (3 - 2 * t)
}

private func easeOutCubic(_ t: Float) -> Float {
    let u = 1 - max(0, min(1, t))
    return 1 - u * u * u
}

private func easeInCubic(_ t: Float) -> Float {
    let u = max(0, min(1, t))
    return u * u * u
}
