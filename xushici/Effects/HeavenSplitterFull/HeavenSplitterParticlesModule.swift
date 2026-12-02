//
//  HeavenSplitterParticlesModule.swift
//  xushici
//
//  Module 6 & 7 (Particles + ResidualEffect):
//  - GPU LowLevelMesh + Metal compute (`simulateHeavenSplitterParticles`) with CPU fallback:
//      A. SlashSparks (80 bilateral high-speed sparks, 3~8 m/s, 0.4~0.8s, 0.01~0.04m)
//      B. RiftParticles (64 lip-drifting twinkling motes, 0.8~1.5s)
//      D. ResidualEmbers (32 post-closure floating violet/ice motes)
//  - C. Debris (20 pooled 3D faceted crystal space shards, 1~3 m/s, 0.8~1.5s, 0.03~0.12m)
//  - ResidualMist: lingering purple-violet haze dissolving cleanly after rift closure.
//

import Metal
import RealityKit
import UIKit
import simd

@MainActor
final class HeavenSplitterParticlesModule {

    // MARK: - GPU / CPU Shared Particle Structs (Match HeavenSplitterFullShaders.metal)

    private struct HSFGPUParticle {
        var posAge: SIMD4<Float>    // xyz = local pos, w = age (<0 delayed)
        var velLife: SIMD4<Float>   // xyz = local vel, w = lifeSpan
        var colorSize: SIMD4<Float> // rgb = base color, w = baseHalfSize
        var params: SIMD4<Float>    // x = kind (0/1/2), y = seed, z = drag, w = stretch
    }

    private struct HSFParticleUniforms {
        var dt: Float
        var elapsed: Float
        var masterOpacity: Float
        var riftOpen: Float
        var particleCount: UInt32
        var activeFlag: UInt32
        var pad0: UInt32 = 0
        var pad1: UInt32 = 0
    }

    private struct HSFParticleVertex {
        var x: Float = 0
        var y: Float = 0
        var z: Float = 0
        var u: Float = 0
        var v: Float = 0
        var color: UInt32 = 0

        static let vertexAttributes: [LowLevelMesh.Attribute] = [
            .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
            .init(semantic: .uv0, format: .float2, layoutIndex: 0, offset: 12),
            .init(semantic: .color, format: .uchar4Normalized_bgra, layoutIndex: 0, offset: 20)
        ]

        static let vertexLayouts: [LowLevelMesh.Layout] = [
            .init(bufferIndex: 0, bufferStride: 24)
        ]
    }

    // MARK: - Pooled 3D Debris State

    private struct DebrisSlot {
        var entity: ModelEntity
        var material: ShaderGraphMaterial
        var startPos: SIMD3<Float> = .zero
        var velocity: SIMD3<Float> = .zero
        var spinAxis: SIMD3<Float> = SIMD3(0, 1, 0)
        var spinSpeed: Float = 2.0
        var birthDelay: Float = 0.30
        var lifeSpan: Float = 1.15
        var baseScale: Float = 0.06
    }

    // MARK: - Properties

    private var particleEntity: Entity?
    private var lowLevelMesh: LowLevelMesh?
    private var particleShaderMaterial: ShaderGraphMaterial?

    private var device: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var computePipeline: MTLComputePipelineState?
    private var particleBuffer: MTLBuffer?
    private var uniformBuffer: MTLBuffer?
    private var metalReady = false

    private var cpuParticles: [HSFGPUParticle] = []
    private var allocatedParticleCapacity: Int = 0

    private var debrisPool: [DebrisSlot] = []
    private var residualMistEntity: ModelEntity?
    private var residualMistMaterial: ShaderGraphMaterial?

    private var triggerSeedCounter: UInt32 = 1

    // MARK: - Assemble

    func assemble(
        into stage: Entity,
        cfg: HeavenSplitterFullConfig,
        noiseTexture: TextureResource?
    ) async throws {
        let totalCount = cfg.totalGPUParticleCount
        allocatedParticleCapacity = totalCount
        cpuParticles = Array(
            repeating: HSFGPUParticle(
                posAge: SIMD4(0, 0, 0, 10),
                velLife: SIMD4(0, 0, 0, 0.5),
                colorSize: SIMD4(1, 1, 1, 0.02),
                params: .zero
            ),
            count: totalCount
        )

        metalReady = setupMetal(particleCount: totalCount)

        // LowLevelMesh single-draw-call particle cloud
        var desc = LowLevelMesh.Descriptor()
        desc.vertexCapacity = totalCount * 4
        desc.indexCapacity = totalCount * 6
        desc.vertexAttributes = HSFParticleVertex.vertexAttributes
        desc.vertexLayouts = HSFParticleVertex.vertexLayouts
        desc.indexType = .uint32

        let llm = try LowLevelMesh(descriptor: desc)
        writeQuadIndices(to: llm, count: totalCount)
        clearVerticesCPU(to: llm, count: totalCount)
        updateMeshBounds(on: llm, count: totalCount, span: cfg.computedSlashWidth)
        lowLevelMesh = llm

        let meshRes = try await MeshResource(from: llm)
        let pHost = Entity()
        pHost.name = "HSFGPUParticles"

        if let pShader = try? await HeavenSplitterFullMaterials.makeEnergyParticle() {
            particleShaderMaterial = pShader
            pHost.components.set(ModelComponent(mesh: meshRes, materials: [pShader]))
        } else {
            var fallback = UnlitMaterial(color: .white)
            if let softTex = HeavenSplitterFullTextures.sharedParticleGlowTexture() {
                fallback.color = .init(tint: .white, texture: .init(softTex))
            }
            fallback.blending = .transparent(opacity: .init(floatLiteral: 1.0))
            fallback.faceCulling = .none
            pHost.components.set(ModelComponent(mesh: meshRes, materials: [fallback]))
        }
        pHost.isEnabled = false
        stage.addChild(pHost)
        particleEntity = pHost

        // Pooled 3D Space Debris Shards (20 reusable ModelEntities, 3 crystal mesh variants)
        debrisPool.removeAll(keepingCapacity: true)
        let shardMeshes: [MeshResource] = [
            HeavenSplitterFullMeshBuilder.makeDebrisShardMesh(variant: 0),
            HeavenSplitterFullMeshBuilder.makeDebrisShardMesh(variant: 1),
            HeavenSplitterFullMeshBuilder.makeDebrisShardMesh(variant: 2)
        ]
        let baseShardMat = try await HeavenSplitterFullMaterials.makeDebrisShard()

        for i in 0..<cfg.debrisCount {
            var instMat = baseShardMat
            HeavenSplitterFullMaterials.applyDebrisShard(&instMat, rimIntensity: 1.6, opacity: 0)
            let shard = ModelEntity(mesh: shardMeshes[i % shardMeshes.count], materials: [instMat])
            shard.name = "HSFDebris_\(i)"
            shard.isEnabled = false
            stage.addChild(shard)
            debrisPool.append(DebrisSlot(entity: shard, material: instMat))
        }

        // ResidualMist ribbon (purple-violet lingering energy haze after closure)
        let span = cfg.computedSlashWidth
        let arcWrap = min(1.35, span * 0.045)
        var mistMat = try await HeavenSplitterFullMaterials.makeResidualMist(noiseTexture: noiseTexture)
        HeavenSplitterFullMaterials.applyResidualMist(
            &mistMat,
            flowPhase: 0,
            dissolve: 0,
            intensity: cfg.glowIntensity,
            opacity: 0
        )
        residualMistMaterial = mistMat

        let mistMesh = try HeavenSplitterFullMeshBuilder.makeSlashRibbon(
            width: span * 0.92,
            fullHeight: cfg.riftMaxHeight * 1.9,
            arcWrapDepth: arcWrap,
            zOffset: 0.01,
            segmentsX: max(64, cfg.lengthSegments / 2),
            segmentsY: 6,
            taperEnds: true,
            name: "HSFResidualMist"
        )
        let mist = ModelEntity(mesh: mistMesh, materials: [mistMat])
        mist.name = "ResidualMist"
        mist.isEnabled = false
        stage.addChild(mist)
        residualMistEntity = mist
    }

    // MARK: - Reseed On Trigger (Zero Allocation)

    func reseedForTrigger(cfg: HeavenSplitterFullConfig) {
        guard !cfg.reducedMotion else {
            resetToIdle(cfg: cfg)
            return
        }

        triggerSeedCounter &+= 1
        var rng = HSFDeterministicRNG(seed: 0x9E37_79B9 ^ (triggerSeedCounter &* 0x85EB_CA6B))

        let span = cfg.computedSlashWidth
        let arcWrap = min(1.35, span * 0.045)
        let scale = cfg.totalDuration / 2.50

        let nSparks = min(cfg.sparkCount, allocatedParticleCapacity)
        let nRift = min(cfg.riftParticleCount, max(0, allocatedParticleCapacity - nSparks))
        let nResid = max(0, allocatedParticleCapacity - nSparks - nRift)

        var idx = 0

        // A. SlashSparks: burst bilaterally at 0.03~0.14s, speed 3~8 m/s, life 0.4~0.8s, size 0.01~0.04m
        for _ in 0..<nSparks {
            let u = rng.nextFloat(in: 0.06...0.94)
            let x = (u - 0.5) * span
            let zBase = (u - 0.5) * (u - 0.5) * 4.0 * arcWrap + 0.06
            let sideSign: Float = rng.nextBool() ? 1.0 : -1.0

            let speed = rng.nextFloat(in: 3.0...8.0)
            let lateralAngle = rng.nextFloat(in: 0.28...1.25) * sideSign
            let vx = cos(lateralAngle) * speed * rng.nextFloat(in: -0.65...0.65)
            let vy = sin(lateralAngle) * speed
            // Keep Z velocity modest so sparks never fly near wearer's eyes!
            let vz = rng.nextFloat(in: -0.9...1.2)

            let delay = rng.nextFloat(in: 0.02...0.14) * scale
            let life = rng.nextFloat(in: 0.40...0.80)
            let halfSize = rng.nextFloat(in: 0.012...0.038)
            let isIce = rng.nextFloat(in: 0...1) > 0.45
            let col = isIce ? SIMD3<Float>(0.62, 0.88, 1.0) : SIMD3<Float>(1.0, 1.0, 1.0)

            cpuParticles[idx] = HSFGPUParticle(
                posAge: SIMD4(x, sideSign * 0.02, zBase, -delay),
                velLife: SIMD4(vx, vy, vz, life),
                colorSize: SIMD4(col.x, col.y, col.z, halfSize),
                params: SIMD4(0.0, rng.nextFloat(in: 0...1), 2.2, 2.1)
            )
            idx += 1
        }

        // B. RiftParticles: spawn along upper & lower rift edges (0.20~0.95s), life 0.8~1.5s
        for _ in 0..<nRift {
            let u = rng.nextFloat(in: 0.08...0.92)
            let x = (u - 0.5) * span * 0.92
            let arch = sin(u * .pi)
            let lipSign: Float = rng.nextBool() ? 1.0 : -1.0
            let y = lipSign * cfg.riftMaxHeight * 0.42 * arch + rng.nextFloat(in: -0.06...0.06)
            let z = (u - 0.5) * (u - 0.5) * 4.0 * arcWrap + rng.nextFloat(in: -0.45...0.15)

            let vx = rng.nextFloat(in: -0.45...0.45)
            let vy = lipSign * rng.nextFloat(in: 0.15...0.75)
            let vz = rng.nextFloat(in: -0.35...0.45)

            let delay = rng.nextFloat(in: 0.16...0.95) * scale
            let life = rng.nextFloat(in: 0.80...1.50)
            let halfSize = rng.nextFloat(in: 0.022...0.052)

            let paletteRoll = rng.nextFloat(in: 0...1)
            let col: SIMD3<Float>
            if paletteRoll < 0.34 {
                col = SIMD3(1.0, 1.0, 1.0)
            } else if paletteRoll < 0.70 {
                col = SIMD3(0.50, 0.86, 1.0)
            } else {
                col = SIMD3(0.68, 0.30, 1.0)
            }

            cpuParticles[idx] = HSFGPUParticle(
                posAge: SIMD4(x, y, z, -delay),
                velLife: SIMD4(vx, vy, vz, life),
                colorSize: SIMD4(col.x, col.y, col.z, halfSize),
                params: SIMD4(1.0, rng.nextFloat(in: 0...1), 0.8, 0.0)
            )
            idx += 1
        }

        // D. ResidualEmbers: spawn around closure (1.45~1.90s) and drift gently until 2.50s
        for _ in 0..<nResid {
            let u = rng.nextFloat(in: 0.12...0.88)
            let x = (u - 0.5) * span * 0.85
            let y = rng.nextFloat(in: -0.22...0.22)
            let z = (u - 0.5) * (u - 0.5) * 4.0 * arcWrap + rng.nextFloat(in: -0.25...0.20)

            let delay = rng.nextFloat(in: 1.42...1.85) * scale
            let life = rng.nextFloat(in: 0.65...1.05)
            let halfSize = rng.nextFloat(in: 0.020...0.048)
            let col = rng.nextBool()
                ? SIMD3<Float>(0.66, 0.34, 1.0)
                : SIMD3<Float>(0.58, 0.84, 1.0)

            cpuParticles[idx] = HSFGPUParticle(
                posAge: SIMD4(x, y, z, -delay),
                velLife: SIMD4(rng.nextFloat(in: -0.25...0.25), rng.nextFloat(in: 0.05...0.35), rng.nextFloat(in: -0.2...0.2), life),
                colorSize: SIMD4(col.x, col.y, col.z, halfSize),
                params: SIMD4(2.0, rng.nextFloat(in: 0...1), 1.2, 0.0)
            )
            idx += 1
        }

        if metalReady, let pBuf = particleBuffer {
            pBuf.contents().copyMemory(
                from: cpuParticles,
                byteCount: MemoryLayout<HSFGPUParticle>.stride * allocatedParticleCapacity
            )
        }
        particleEntity?.isEnabled = true

        // C. Seed 3D Space Debris Shards (1~3 m/s outward from inside rift, size 0.03~0.12m, life 0.8~1.5s)
        for i in debrisPool.indices {
            let u = rng.nextFloat(in: 0.14...0.86)
            let x = (u - 0.5) * span * 0.78
            let arch = max(0.25, sin(u * .pi))
            let y = rng.nextFloat(in: -0.24...0.24) * arch
            let zStart = (u - 0.5) * (u - 0.5) * 4.0 * arcWrap - rng.nextFloat(in: 0.15...0.65)

            let speed = rng.nextFloat(in: 1.0...3.0)
            // Erupt outward in +Z & lateral XY, capped so shards stay >= 4.5m away from user's eyes!
            let dir = simd_normalize(SIMD3<Float>(
                rng.nextFloat(in: -0.65...0.65),
                rng.nextFloat(in: -0.75...0.75),
                rng.nextFloat(in: 0.35...0.95)
            ))

            debrisPool[i].startPos = SIMD3(x, y, zStart)
            debrisPool[i].velocity = dir * speed
            debrisPool[i].spinAxis = simd_normalize(SIMD3<Float>(
                rng.nextFloat(in: -1...1),
                rng.nextFloat(in: -1...1) + 0.01,
                rng.nextFloat(in: -1...1)
            ))
            debrisPool[i].spinSpeed = rng.nextFloat(in: 2.2...5.8)
            debrisPool[i].birthDelay = rng.nextFloat(in: 0.28...0.48) * scale
            debrisPool[i].lifeSpan = rng.nextFloat(in: 0.80...1.50)
            debrisPool[i].baseScale = rng.nextFloat(in: 0.03...0.12)
            debrisPool[i].entity.position = debrisPool[i].startPos
            debrisPool[i].entity.isEnabled = false
        }
    }

    // MARK: - Per-Frame Tick

    func update(
        dt: Float,
        elapsed t: Float,
        totalDuration: Float,
        riftOpen: Float,
        cfg: HeavenSplitterFullConfig
    ) {
        if cfg.reducedMotion {
            resetToIdle(cfg: cfg)
            return
        }

        let endFade = 1.0 - hsfSmoothstep(totalDuration - 0.22, totalDuration, t)

        // 1) GPU / CPU Particle Cloud
        if let llm = lowLevelMesh {
            if metalReady {
                tickParticlesMetal(dt: dt, elapsed: t, masterOpacity: endFade, riftOpen: riftOpen, mesh: llm, cfg: cfg)
            } else {
                tickParticlesCPU(dt: dt, elapsed: t, masterOpacity: endFade, mesh: llm, cfg: cfg)
            }
            particleEntity?.isEnabled = endFade > 0.01
        }

        // 2) Pooled 3D Space Debris Shards
        for i in debrisPool.indices {
            let slot = debrisPool[i]
            let age = t - slot.birthDelay
            if age < 0 || age >= slot.lifeSpan {
                if slot.entity.isEnabled {
                    debrisPool[i].entity.isEnabled = false
                }
                continue
            }

            let u = max(0.0, min(1.0, age / max(0.05, slot.lifeSpan)))
            // Dragged ballistic motion
            let effTime = age * (1.0 - 0.28 * u)
            var pos = slot.startPos + slot.velocity * effTime
            pos.y -= 0.22 * age * age

            let fadeIn = hsfSmoothstep(0.0, 0.12, u)
            let fadeOut = 1.0 - hsfSmoothstep(0.58, 1.0, u)
            let alpha = fadeIn * fadeOut * endFade

            let shrink = 1.0 - 0.45 * hsfSmoothstep(0.5, 1.0, u)
            debrisPool[i].entity.position = pos
            debrisPool[i].entity.orientation = simd_quatf(angle: age * slot.spinSpeed, axis: slot.spinAxis)
            debrisPool[i].entity.scale = SIMD3(repeating: max(0.005, slot.baseScale * shrink))

            var mat = slot.material
            HeavenSplitterFullMaterials.applyDebrisShard(
                &mat,
                rimIntensity: 1.8 * (1.0 - 0.3 * u),
                opacity: alpha
            )
            debrisPool[i].material = mat
            debrisPool[i].entity.model?.materials = [mat]
            debrisPool[i].entity.isEnabled = alpha > 0.02
        }

        // 3) ResidualMist (rises around closure 1.55s → dissolves smoothly to 0 by 2.50s)
        let scale = totalDuration / 2.50
        let mistStart = 1.52 * scale
        if t >= mistStart, t <= totalDuration {
            let mu = max(0.0, min(1.0, (t - mistStart) / max(0.05, totalDuration - mistStart)))
            let mistIn = hsfSmoothstep(0.0, 0.28, mu)
            let mistOut = 1.0 - hsfSmoothstep(0.42, 1.0, mu)
            let mistAlpha = mistIn * mistOut
            if var mMat = residualMistMaterial {
                HeavenSplitterFullMaterials.applyResidualMist(
                    &mMat,
                    flowPhase: t,
                    dissolve: mu,
                    intensity: cfg.glowIntensity,
                    opacity: mistAlpha
                )
                residualMistMaterial = mMat
                residualMistEntity?.model?.materials = [mMat]
            }
            residualMistEntity?.isEnabled = mistAlpha > 0.012
        } else {
            residualMistEntity?.isEnabled = false
        }
    }

    // MARK: - Reset & Teardown

    func resetToIdle(cfg: HeavenSplitterFullConfig) {
        if let llm = lowLevelMesh {
            clearVerticesCPU(to: llm, count: allocatedParticleCapacity)
        }
        particleEntity?.isEnabled = false

        for i in debrisPool.indices {
            var mat = debrisPool[i].material
            HeavenSplitterFullMaterials.applyDebrisShard(&mat, rimIntensity: 1.6, opacity: 0)
            debrisPool[i].material = mat
            debrisPool[i].entity.model?.materials = [mat]
            debrisPool[i].entity.isEnabled = false
        }

        if var mMat = residualMistMaterial {
            HeavenSplitterFullMaterials.applyResidualMist(
                &mMat,
                flowPhase: 0,
                dissolve: 1,
                intensity: cfg.glowIntensity,
                opacity: 0
            )
            residualMistMaterial = mMat
            residualMistEntity?.model?.materials = [mMat]
        }
        residualMistEntity?.isEnabled = false
    }

    func teardown() {
        particleEntity?.removeFromParent()
        particleEntity = nil
        lowLevelMesh = nil
        particleShaderMaterial = nil
        particleBuffer = nil
        uniformBuffer = nil
        computePipeline = nil
        commandQueue = nil
        device = nil
        metalReady = false
        cpuParticles.removeAll()

        for slot in debrisPool {
            slot.entity.removeFromParent()
        }
        debrisPool.removeAll()

        residualMistEntity?.removeFromParent()
        residualMistEntity = nil
        residualMistMaterial = nil
    }

    // MARK: - Metal & LowLevelMesh Internals

    private func setupMetal(particleCount: Int) -> Bool {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let lib = dev.makeDefaultLibrary(),
              let fn = lib.makeFunction(name: "simulateHeavenSplitterParticles")
        else {
            return false
        }

        guard let pipe = try? dev.makeComputePipelineState(function: fn) else {
            return false
        }

        let pBytes = max(256, MemoryLayout<HSFGPUParticle>.stride * particleCount)
        let uBytes = max(256, MemoryLayout<HSFParticleUniforms>.stride)
        guard let pBuf = dev.makeBuffer(length: pBytes, options: .storageModeShared),
              let uBuf = dev.makeBuffer(length: uBytes, options: .storageModeShared)
        else {
            return false
        }

        device = dev
        commandQueue = queue
        computePipeline = pipe
        particleBuffer = pBuf
        uniformBuffer = uBuf
        return true
    }

    private func tickParticlesMetal(
        dt: Float,
        elapsed: Float,
        masterOpacity: Float,
        riftOpen: Float,
        mesh: LowLevelMesh,
        cfg: HeavenSplitterFullConfig
    ) {
        guard let commandQueue,
              let computePipeline,
              let particleBuffer,
              let uniformBuffer,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder()
        else {
            tickParticlesCPU(dt: dt, elapsed: elapsed, masterOpacity: masterOpacity, mesh: mesh, cfg: cfg)
            return
        }

        var uniforms = HSFParticleUniforms(
            dt: dt,
            elapsed: elapsed,
            masterOpacity: masterOpacity,
            riftOpen: riftOpen,
            particleCount: UInt32(allocatedParticleCapacity),
            activeFlag: masterOpacity > 0.005 ? 1 : 0
        )
        uniformBuffer.contents().copyMemory(
            from: &uniforms,
            byteCount: MemoryLayout<HSFParticleUniforms>.size
        )

        let vertexBuffer = mesh.replace(bufferIndex: 0, using: commandBuffer)
        encoder.setComputePipelineState(computePipeline)
        encoder.setBuffer(particleBuffer, offset: 0, index: 0)
        encoder.setBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setBuffer(vertexBuffer, offset: 0, index: 2)

        let threadsPerGroup = 64
        let groups = (allocatedParticleCapacity + threadsPerGroup - 1) / threadsPerGroup
        encoder.dispatchThreadgroups(
            MTLSize(width: max(1, groups), height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: threadsPerGroup, height: 1, depth: 1)
        )
        encoder.endEncoding()
        commandBuffer.commit()

        updateMeshBounds(on: mesh, count: allocatedParticleCapacity, span: cfg.computedSlashWidth)
    }

    private func tickParticlesCPU(
        dt: Float,
        elapsed: Float,
        masterOpacity: Float,
        mesh: LowLevelMesh,
        cfg: HeavenSplitterFullConfig
    ) {
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let verts = raw.bindMemory(to: HSFParticleVertex.self)
            for i in 0..<allocatedParticleCapacity {
                var p = cpuParticles[i]
                let age = p.posAge.w + dt
                let life = max(0.05, p.velLife.w)
                let base = i * 4

                if age < 0 || age >= life || masterOpacity <= 0.005 {
                    p.posAge.w = age
                    cpuParticles[i] = p
                    for k in 0..<4 { verts[base + k] = HSFParticleVertex() }
                    continue
                }

                var pos = SIMD3<Float>(p.posAge.x, p.posAge.y, p.posAge.z)
                var vel = SIMD3<Float>(p.velLife.x, p.velLife.y, p.velLife.z)
                vel *= max(0, 1.0 - p.params.z * dt)
                pos += vel * dt
                p.posAge = SIMD4(pos.x, pos.y, pos.z, age)
                p.velLife = SIMD4(vel.x, vel.y, vel.z, life)
                cpuParticles[i] = p

                let uAge = min(1.0, age / life)
                let alpha = hsfSmoothstep(0.0, 0.1, uAge) * (1.0 - hsfSmoothstep(0.45, 1.0, uAge)) * masterOpacity
                let h = p.colorSize.w
                let c = packBGRA(SIMD3(p.colorSize.x, p.colorSize.y, p.colorSize.z), alpha: alpha)

                verts[base + 0] = HSFParticleVertex(x: pos.x - h, y: pos.y - h, z: pos.z, u: 0, v: 0, color: c)
                verts[base + 1] = HSFParticleVertex(x: pos.x + h, y: pos.y - h, z: pos.z, u: 1, v: 0, color: c)
                verts[base + 2] = HSFParticleVertex(x: pos.x + h, y: pos.y + h, z: pos.z, u: 1, v: 1, color: c)
                verts[base + 3] = HSFParticleVertex(x: pos.x - h, y: pos.y + h, z: pos.z, u: 0, v: 1, color: c)
            }
        }
        updateMeshBounds(on: mesh, count: allocatedParticleCapacity, span: cfg.computedSlashWidth)
    }

    private func writeQuadIndices(to mesh: LowLevelMesh, count: Int) {
        mesh.withUnsafeMutableIndices { raw in
            let indices = raw.bindMemory(to: UInt32.self)
            for i in 0..<count {
                let v = UInt32(i * 4)
                let b = i * 6
                indices[b + 0] = v + 0
                indices[b + 1] = v + 1
                indices[b + 2] = v + 2
                indices[b + 3] = v + 0
                indices[b + 4] = v + 2
                indices[b + 5] = v + 3
            }
        }
    }

    private func clearVerticesCPU(to mesh: LowLevelMesh, count: Int) {
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let verts = raw.bindMemory(to: HSFParticleVertex.self)
            for i in 0..<(count * 4) {
                verts[i] = HSFParticleVertex()
            }
        }
    }

    private func updateMeshBounds(on mesh: LowLevelMesh, count: Int, span: Float) {
        let halfX = max(16.0, span * 0.75)
        let bounds = BoundingBox(min: [-halfX, -8.0, -6.0], max: [halfX, 8.0, 6.0])
        mesh.parts.replaceAll([
            LowLevelMesh.Part(
                indexCount: count * 6,
                topology: .triangle,
                bounds: bounds
            )
        ])
    }

    private func packBGRA(_ rgb: SIMD3<Float>, alpha: Float) -> UInt32 {
        let b = UInt32(min(255, max(0, Int(rgb.z * 255.0 + 0.5))))
        let g = UInt32(min(255, max(0, Int(rgb.y * 255.0 + 0.5))))
        let r = UInt32(min(255, max(0, Int(rgb.x * 255.0 + 0.5))))
        let a = UInt32(min(255, max(0, Int(alpha * 255.0 + 0.5))))
        return (a << 24) | (r << 16) | (g << 8) | b
    }
}

// MARK: - Lightweight Deterministic RNG (Zero Heap Allocation)

private struct HSFDeterministicRNG {
    private var state: UInt64

    init(seed: UInt32) {
        self.state = UInt64(seed == 0 ? 0xCAFE_BABE : seed)
    }

    mutating func nextUInt32() -> UInt32 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return UInt32(truncatingIfNeeded: z ^ (z >> 31))
    }

    mutating func nextFloat(in range: ClosedRange<Float>) -> Float {
        let unit = Float(nextUInt32() & 0x00FF_FFFF) / Float(0x00FF_FFFF)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }

    mutating func nextBool() -> Bool {
        (nextUInt32() & 1) == 1
    }
}

private func hsfSmoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0.0, min(1.0, (x - e0) / max(0.0001, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
}
