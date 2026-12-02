//
//  OrbitSoftRepulsionField.swift
//  xushici
//

import Metal
import RealityKit
import SwiftUI
import UIKit
import simd

/// Simulation backend. Metal is default; CPU kept for fallback / A-B testing.
enum ParticleSimBackend: String, CaseIterable, Sendable {
    case metal
    case cpu
}

/// WWDC24-style LowLevelMesh particle cloud with Metal compute (default) or CPU path.
@MainActor
final class OrbitSoftRepulsionField {
    /// Higher density for Metal path.
    static let particleCount = 6000
    static let maxRepulsionSamples = 32

    /// Switch anytime: `.metal` (default) or `.cpu`.
    var backend: ParticleSimBackend = .metal

    private var root: Entity?
    private var lowLevelMesh: LowLevelMesh?
    private var meshResource: MeshResource?

    // CPU buffers (also used to seed GPU).
    private var localRest: [SIMD3<Float>] = []
    private var localPos: [SIMD3<Float>] = []
    private var localVel: [SIMD3<Float>] = []

    // Metal
    private var device: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLComputePipelineState?
    private var particleBuffer: MTLBuffer?
    private var sampleBuffer: MTLBuffer?
    private var uniformBuffer: MTLBuffer?
    private var metalReady = false

    private var isBuilt = false

    private enum Constants {
        static let cloudRadius: Float = 0.12
        static let particleHalfExtent: Float = 0.0005
        static let worldCenter = SIMD3<Float>(0, 1.3, -0.7)
        static let repulsionStrength: Float = 7.5
        static let spring: Float = 3.2
        static let damping: Float = 3.5
        static let vertexColor: UInt32 = 0xFFFF_C859
        static let cullPadding: Float = 0.55
        static let threadsPerGroup = 256
    }

    // MARK: - GPU struct mirrors (must match ParticleSim.metal)

    private struct GPUParticle {
        var position: SIMD4<Float>
        var velocity: SIMD4<Float>
        var rest: SIMD4<Float>
    }

    private struct GPURepulsionSample {
        var positionRadius: SIMD4<Float>
    }

    private struct SimUniforms {
        var dt: Float
        var spring: Float
        var damping: Float
        var repulsionStrength: Float
        var halfExtent: Float
        var particleCount: UInt32
        var sampleCount: UInt32
        var colorBGRA: UInt32
    }

    /// Matches Metal `ParticleVertex` (packed_float3 + uint = 16 bytes).
    private struct ParticleVertex {
        var x: Float = 0
        var y: Float = 0
        var z: Float = 0
        var color: UInt32 = 0

        init(position: SIMD3<Float>, color: UInt32) {
            x = position.x
            y = position.y
            z = position.z
            self.color = color
        }

        static var vertexAttributes: [LowLevelMesh.Attribute] = [
            .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
            .init(semantic: .color, format: .uchar4Normalized_bgra, layoutIndex: 0,
                  offset: MemoryLayout<Self>.offset(of: \.color)!)
        ]

        static var vertexLayouts: [LowLevelMesh.Layout] = [
            .init(bufferIndex: 0, bufferStride: MemoryLayout<Self>.stride)
        ]

        static func makeDescriptor(vertexCapacity: Int, indexCapacity: Int) -> LowLevelMesh.Descriptor {
            var desc = LowLevelMesh.Descriptor()
            desc.vertexCapacity = vertexCapacity
            desc.indexCapacity = indexCapacity
            desc.vertexAttributes = vertexAttributes
            desc.vertexLayouts = vertexLayouts
            desc.indexType = .uint32
            return desc
        }
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        seedParticles()
        metalReady = setupMetalIfNeeded()

        do {
            let mesh = try makeMesh()
            // Indices once; first vertex fill via CPU so mesh is valid before first GPU tick.
            writeIndicesOnly(to: mesh)
            writeVerticesCPU(to: mesh)
            updatePartsBounds(on: mesh)

            let resource = try MeshResource(from: mesh)
            var material = UnlitMaterial(color: .white)
            material.blending = .transparent(opacity: .init(scale: 1.0))

            let entity = Entity()
            entity.name = "OrbitSoftRepulsionField"
            entity.position = Constants.worldCenter
            entity.components.set(ModelComponent(mesh: resource, materials: [material]))

            content.add(entity)
            root = entity
            lowLevelMesh = mesh
            meshResource = resource
            isBuilt = true

            if metalReady {
                uploadParticlesToGPU()
            }
        } catch {
            print("OrbitSoftRepulsionField: LowLevelMesh build failed — \(error)")
            isBuilt = false
        }
    }

    func teardown() {
        root?.removeFromParent()
        root = nil
        lowLevelMesh = nil
        meshResource = nil
        particleBuffer = nil
        sampleBuffer = nil
        uniformBuffer = nil
        pipeline = nil
        commandQueue = nil
        device = nil
        metalReady = false
        localRest.removeAll(keepingCapacity: false)
        localPos.removeAll(keepingCapacity: false)
        localVel.removeAll(keepingCapacity: false)
        isBuilt = false
    }

    /// - Parameter samplesWorld: full-hand soft-repulsion samples in world space.
    func tick(deltaTime: Float, samplesWorld: [HandRepulsionSample] = []) {
        guard isBuilt, let root, let lowLevelMesh else { return }
        let dt = max(0.0005, min(deltaTime, 1.0 / 30.0))

        let useMetal = backend == .metal && metalReady
        if useMetal {
            tickMetal(deltaTime: dt, samplesWorld: samplesWorld, root: root, mesh: lowLevelMesh)
        } else {
            tickCPU(deltaTime: dt, samplesWorld: samplesWorld, root: root, mesh: lowLevelMesh)
        }
    }

    // MARK: - Metal path

    private func setupMetalIfNeeded() -> Bool {
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("OrbitSoftRepulsionField: no Metal device — CPU fallback")
            return false
        }
        guard let queue = device.makeCommandQueue() else { return false }
        guard let library = device.makeDefaultLibrary() else {
            print("OrbitSoftRepulsionField: default Metal library missing — CPU fallback")
            return false
        }
        guard let function = library.makeFunction(name: "simulateAndPopulateParticles") else {
            print("OrbitSoftRepulsionField: kernel not found — CPU fallback")
            return false
        }

        do {
            pipeline = try device.makeComputePipelineState(function: function)
        } catch {
            print("OrbitSoftRepulsionField: pipeline error — \(error)")
            return false
        }

        let particleBytes = MemoryLayout<GPUParticle>.stride * Self.particleCount
        let sampleBytes = MemoryLayout<GPURepulsionSample>.stride * Self.maxRepulsionSamples
        let uniformBytes = MemoryLayout<SimUniforms>.stride

        guard
            let pBuf = device.makeBuffer(length: particleBytes, options: .storageModeShared),
            let sBuf = device.makeBuffer(length: sampleBytes, options: .storageModeShared),
            let uBuf = device.makeBuffer(length: max(uniformBytes, 256), options: .storageModeShared)
        else {
            return false
        }

        self.device = device
        commandQueue = queue
        particleBuffer = pBuf
        sampleBuffer = sBuf
        uniformBuffer = uBuf
        return true
    }

    private func uploadParticlesToGPU() {
        guard let particleBuffer else { return }
        let ptr = particleBuffer.contents().bindMemory(to: GPUParticle.self, capacity: Self.particleCount)
        for i in 0..<Self.particleCount {
            let pos = localPos[i]
            let vel = localVel[i]
            let rest = localRest[i] * Constants.cloudRadius
            ptr[i] = GPUParticle(
                position: SIMD4(pos.x, pos.y, pos.z, 0),
                velocity: SIMD4(vel.x, vel.y, vel.z, 0),
                rest: SIMD4(rest.x, rest.y, rest.z, 0)
            )
        }
    }

    private func tickMetal(
        deltaTime: Float,
        samplesWorld: [HandRepulsionSample],
        root: Entity,
        mesh: LowLevelMesh
    ) {
        guard
            let commandQueue,
            let pipeline,
            let particleBuffer,
            let sampleBuffer,
            let uniformBuffer
        else {
            tickCPU(deltaTime: deltaTime, samplesWorld: samplesWorld, root: root, mesh: mesh)
            return
        }

        let center = root.position
        let count = min(samplesWorld.count, Self.maxRepulsionSamples)
        let samplePtr = sampleBuffer.contents().bindMemory(
            to: GPURepulsionSample.self,
            capacity: Self.maxRepulsionSamples
        )
        for i in 0..<Self.maxRepulsionSamples {
            if i < count {
                let s = samplesWorld[i]
                let local = s.position - center
                samplePtr[i] = GPURepulsionSample(
                    positionRadius: SIMD4(local.x, local.y, local.z, s.radius)
                )
            } else {
                samplePtr[i] = GPURepulsionSample(positionRadius: .zero)
            }
        }

        var uniforms = SimUniforms(
            dt: deltaTime,
            spring: Constants.spring,
            damping: Constants.damping,
            repulsionStrength: Constants.repulsionStrength,
            halfExtent: Constants.particleHalfExtent,
            particleCount: UInt32(Self.particleCount),
            sampleCount: UInt32(count),
            colorBGRA: Constants.vertexColor
        )
        uniformBuffer.contents().copyMemory(
            from: &uniforms,
            byteCount: MemoryLayout<SimUniforms>.size
        )

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder()
        else {
            return
        }

        // WWDC24: replace returns a Metal buffer RealityKit will use after commit.
        let vertexBuffer = mesh.replace(bufferIndex: 0, using: commandBuffer)

        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(particleBuffer, offset: 0, index: 0)
        encoder.setBuffer(sampleBuffer, offset: 0, index: 1)
        encoder.setBuffer(uniformBuffer, offset: 0, index: 2)
        encoder.setBuffer(vertexBuffer, offset: 0, index: 3)

        let threadsPerGroup = Constants.threadsPerGroup
        let groups = (Self.particleCount + threadsPerGroup - 1) / threadsPerGroup
        encoder.dispatchThreadgroups(
            MTLSize(width: groups, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: threadsPerGroup, height: 1, depth: 1)
        )
        encoder.endEncoding()
        commandBuffer.commit()

        // Bounds are static-ish; refresh occasionally is enough — keep simple every tick.
        updatePartsBounds(on: mesh)
    }

    // MARK: - CPU path (retained)

    private func tickCPU(
        deltaTime: Float,
        samplesWorld: [HandRepulsionSample],
        root: Entity,
        mesh: LowLevelMesh
    ) {
        let dt = deltaTime
        let center = root.position
        let samplesLocal: [(SIMD3<Float>, Float)] = samplesWorld.map {
            ($0.position - center, $0.radius)
        }

        for i in 0..<Self.particleCount {
            let restPos = localRest[i] * Constants.cloudRadius

            var force = SIMD3<Float>.zero
            for (samplePos, radius) in samplesLocal {
                let delta = localPos[i] - samplePos
                let dist = simd_length(delta)
                if dist < radius, dist > 1e-5 {
                    let t = 1 - dist / radius
                    force += (delta / dist) * (Constants.repulsionStrength * t * t * t)
                }
            }

            let toRest = restPos - localPos[i]
            localVel[i] += toRest * (Constants.spring * dt) + force * dt
            localVel[i] *= max(0, 1 - Constants.damping * dt)
            localPos[i] += localVel[i] * dt
        }

        writeVerticesCPU(to: mesh)
        updatePartsBounds(on: mesh)
    }

    // MARK: - Mesh helpers

    private func makeMesh() throws -> LowLevelMesh {
        let desc = ParticleVertex.makeDescriptor(
            vertexCapacity: Self.particleCount * 4,
            indexCapacity: Self.particleCount * 6
        )
        return try LowLevelMesh(descriptor: desc)
    }

    private func writeIndicesOnly(to mesh: LowLevelMesh) {
        mesh.withUnsafeMutableIndices { raw in
            let indices = raw.bindMemory(to: UInt32.self)
            for i in 0..<Self.particleCount {
                let v = UInt32(i * 4)
                let base = i * 6
                indices[base + 0] = v
                indices[base + 1] = v + 1
                indices[base + 2] = v + 2
                indices[base + 3] = v
                indices[base + 4] = v + 2
                indices[base + 5] = v + 3
            }
        }
    }

    private func writeVerticesCPU(to mesh: LowLevelMesh) {
        let half = Constants.particleHalfExtent
        let color = Constants.vertexColor
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: ParticleVertex.self)
            for i in 0..<Self.particleCount {
                let p = localPos[i]
                let base = i * 4
                vertices[base + 0] = ParticleVertex(position: p + SIMD3(-half, -half, 0), color: color)
                vertices[base + 1] = ParticleVertex(position: p + SIMD3( half, -half, 0), color: color)
                vertices[base + 2] = ParticleVertex(position: p + SIMD3( half,  half, 0), color: color)
                vertices[base + 3] = ParticleVertex(position: p + SIMD3(-half,  half, 0), color: color)
            }
        }
    }

    private func updatePartsBounds(on mesh: LowLevelMesh) {
        let pad = Constants.cullPadding
        let bounds = BoundingBox(min: [-pad, -pad, -pad], max: [pad, pad, pad])
        mesh.parts.replaceAll([
            LowLevelMesh.Part(
                indexCount: Self.particleCount * 6,
                topology: .triangle,
                bounds: bounds
            )
        ])
    }

    private func seedParticles() {
        localRest.removeAll(keepingCapacity: true)
        localPos.removeAll(keepingCapacity: true)
        localVel.removeAll(keepingCapacity: true)
        localRest.reserveCapacity(Self.particleCount)
        localPos.reserveCapacity(Self.particleCount)
        localVel.reserveCapacity(Self.particleCount)

        for _ in 0..<Self.particleCount {
            let u = Float.random(in: 0...1)
            let v = Float.random(in: 0...1)
            let theta = u * 2 * Float.pi
            let phi = acos(2 * v - 1)
            let shell = Float.random(in: 0.12...1.0)
            let sinPhi = sin(phi)
            let dir = SIMD3(
                sinPhi * cos(theta),
                cos(phi),
                sinPhi * sin(theta)
            )
            let rest = dir * shell
            localRest.append(rest)
            localPos.append(rest * Constants.cloudRadius)
            localVel.append(.zero)
        }
    }
}
