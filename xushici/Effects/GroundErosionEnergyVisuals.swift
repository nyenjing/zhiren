//
//  GroundErosionEnergyVisuals.swift
//  xushici
//
//  Procedural blue-white erosion meshes: refined irregular edges, wall/ceiling wash.
//  Driven by unified progress. Not true mesh-topology propagation.
//

import RealityKit
import UIKit

enum GroundErosionEnergyVisuals {
    static let phase1End: Float = 1.5 / 8.0
    static let phase2End: Float = 4.0 / 8.0
    static let phase3End: Float = 6.0 / 8.0
    static let phase4End: Float = 7.0 / 8.0

    // MARK: - Ground fill + refined edge stack

    @MainActor
    static func makeGroundBloom() -> ModelEntity {
        let mesh = makeIrregularDiskMesh(
            radius: 1,
            y: 0.008,
            segments: 96,
            noise: .init(amp1: 0.10, freq1: 3, amp2: 0.06, freq2: 7, amp3: 0.03, freq3: 13, phase: 0.35)
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.38, green: 0.72, blue: 1.0, alpha: 0.4))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.4))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionGroundBloom"
        entity.scale = .zero
        return entity
    }

    /// Bright core lip just inside the frontier.
    @MainActor
    static func makeEdgeCore() -> ModelEntity {
        let mesh = makeRefinedEdgeRibbon(
            innerRadius: 0.88,
            outerRadius: 0.96,
            y: 0.016,
            segments: 128,
            noise: .init(amp1: 0.07, freq1: 2.5, amp2: 0.05, freq2: 6.0, amp3: 0.025, freq3: 14, phase: 0.2),
            widthNoise: 0.35
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.92, green: 0.98, blue: 1.0, alpha: 0.85))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.85))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionEdgeCore"
        entity.scale = .zero
        return entity
    }

    /// Mid cyan band — main irregular frontier.
    @MainActor
    static func makeEdgeMid() -> ModelEntity {
        let mesh = makeRefinedEdgeRibbon(
            innerRadius: 0.94,
            outerRadius: 1.04,
            y: 0.018,
            segments: 144,
            noise: .init(amp1: 0.11, freq1: 3.2, amp2: 0.07, freq2: 7.5, amp3: 0.04, freq3: 17, phase: 0.55),
            widthNoise: 0.55
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.55, green: 0.86, blue: 1.0, alpha: 0.7))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.7))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionEdgeMid"
        entity.scale = .zero
        return entity
    }

    /// Soft outer fray — thin, broken feel.
    @MainActor
    static func makeEdgeFray() -> ModelEntity {
        let mesh = makeRefinedEdgeRibbon(
            innerRadius: 1.00,
            outerRadius: 1.14,
            y: 0.021,
            segments: 160,
            noise: .init(amp1: 0.14, freq1: 4.0, amp2: 0.09, freq2: 9.0, amp3: 0.055, freq3: 21, phase: 1.1),
            widthNoise: 0.85
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.72, green: 0.92, blue: 1.0, alpha: 0.4))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.4))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionEdgeFray"
        entity.scale = .zero
        return entity
    }

    @MainActor
    static func makeWallCrawl() -> ModelEntity {
        let mesh = MeshResource.generateCylinder(height: 1, radius: 1)
        var mat = UnlitMaterial(color: UIColor(red: 0.5, green: 0.82, blue: 1.0, alpha: 0.22))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.22))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionWallCrawl"
        entity.scale = .zero
        entity.position = SIMD3(0, 0.5, 0)
        return entity
    }

    @MainActor
    static func makeCeilingWash() -> ModelEntity {
        let mesh = makeIrregularDiskMesh(
            radius: 1,
            y: 0,
            segments: 72,
            noise: .init(amp1: 0.08, freq1: 2.8, amp2: 0.05, freq2: 6.5, amp3: 0.025, freq3: 12, phase: 0.8)
        )
        var mat = UnlitMaterial(color: UIColor(red: 0.55, green: 0.85, blue: 1.0, alpha: 0.28))
        mat.blending = .transparent(opacity: .init(floatLiteral: 0.28))
        let entity = ModelEntity(mesh: mesh, materials: [mat])
        entity.name = "GroundErosionCeilingWash"
        entity.scale = .zero
        entity.position = SIMD3(0, 2.4, 0)
        return entity
    }

    /// Soft aesthetic shell (transparent). Occlusion uses a separate opaque shell.
    @MainActor
    static func makeStormShell(opacity: Float, scale: Float) -> ModelEntity {
        var mat = UnlitMaterial(color: UIColor(red: 0.6, green: 0.88, blue: 1.0, alpha: CGFloat(opacity)))
        mat.blending = .transparent(opacity: .init(floatLiteral: opacity))
        let entity = ModelEntity(mesh: .generateSphere(radius: 1), materials: [mat])
        entity.name = "GroundErosionStormShell"
        entity.scale = SIMD3(-scale, scale, scale)
        entity.isEnabled = false
        return entity
    }

    /// Opaque cover — in mixed mode opaque content fully hides passthrough where drawn.
    @MainActor
    static func makeOcclusionShell() -> ModelEntity {
        // Fully opaque unlit — no transparent blending.
        let mat = UnlitMaterial(color: UIColor(red: 0.62, green: 0.88, blue: 1.0, alpha: 1.0))
        let entity = ModelEntity(mesh: .generateSphere(radius: 1), materials: [mat])
        entity.name = "GroundErosionOcclusionShell"
        entity.scale = SIMD3(-10, 10, 10)
        entity.isEnabled = false
        // Start fully transparent via OpacityComponent so we can ramp without blend sorting holes.
        entity.components.set(OpacityComponent(opacity: 0))
        return entity
    }

    @MainActor
    static func setUnlitAlpha(_ entity: ModelEntity?, color: UIColor, alpha: Float) {
        guard let entity else { return }
        let a = max(0, min(1, alpha))
        var mat = UnlitMaterial(color: color.withAlphaComponent(CGFloat(a)))
        mat.blending = .transparent(opacity: .init(floatLiteral: a))
        entity.model?.materials = [mat]
        entity.isEnabled = a > 0.02
    }

    @MainActor
    static func setOcclusionOpacity(_ entity: ModelEntity?, opacity: Float) {
        guard let entity else { return }
        let a = max(0, min(1, opacity))
        entity.isEnabled = a > 0.01
        entity.components.set(OpacityComponent(opacity: a))
    }

    // MARK: - Noise

    struct EdgeNoise: Sendable {
        var amp1: Float
        var freq1: Float
        var amp2: Float
        var freq2: Float
        var amp3: Float
        var freq3: Float
        var phase: Float

        func radiusScale(angle: Float) -> Float {
            let n1 = sin(angle * freq1 + phase)
            let n2 = sin(angle * freq2 + phase * 1.7)
            let n3 = cos(angle * freq3 - phase * 0.9)
            // Soft lobes + sharper fray; keep > ~0.7 so the disk never collapses.
            return max(0.72, 1 + amp1 * n1 + amp2 * n2 + amp3 * n3)
        }

        func widthScale(angle: Float) -> Float {
            let w = 0.55 + 0.45 * sin(angle * (freq2 + 1.5) + phase * 2.1)
            return max(0.25, w)
        }
    }

    // MARK: - Meshes

    static func makeIrregularDiskMesh(
        radius: Float,
        y: Float,
        segments: Int,
        noise: EdgeNoise
    ) -> MeshResource {
        var positions: [SIMD3<Float>] = [SIMD3(0, y, 0)]
        var normals: [SIMD3<Float>] = [SIMD3(0, 1, 0)]
        var uvs: [SIMD2<Float>] = [SIMD2(0.5, 0.5)]
        var indices: [UInt32] = []

        for i in 0...segments {
            let t = Float(i) / Float(segments)
            let angle = t * 2 * .pi
            let r = radius * noise.radiusScale(angle: angle)
            let c = cos(angle)
            let s = sin(angle)
            positions.append(SIMD3(c * r, y, s * r))
            normals.append(SIMD3(0, 1, 0))
            uvs.append(SIMD2(c * 0.5 + 0.5, s * 0.5 + 0.5))
        }

        for i in 0..<segments {
            indices.append(contentsOf: [0, UInt32(i + 1), UInt32(i + 2)])
        }

        var descriptor = MeshDescriptor(name: "GroundErosionIrregularDisk")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        return try! MeshResource.generate(from: [descriptor])
    }

    /// Annulus whose outer (and optionally inner) radius and width vary by multi-octave noise.
    static func makeRefinedEdgeRibbon(
        innerRadius: Float,
        outerRadius: Float,
        y: Float,
        segments: Int,
        noise: EdgeNoise,
        widthNoise: Float
    ) -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        let up = SIMD3<Float>(0, 1, 0)
        let baseWidth = max(0.01, outerRadius - innerRadius)
        let mid = 0.5 * (innerRadius + outerRadius)

        for i in 0...segments {
            let t = Float(i) / Float(segments)
            let angle = t * 2 * .pi
            let c = cos(angle)
            let s = sin(angle)
            let rScale = noise.radiusScale(angle: angle)
            let wScale = 1 + widthNoise * (noise.widthScale(angle: angle) - 0.55)
            let half = 0.5 * baseWidth * max(0.2, wScale)
            let centerR = mid * rScale
            let outer = centerR + half
            let inner = max(0.05, centerR - half)

            positions.append(SIMD3(c * outer, y, s * outer))
            normals.append(up)
            uvs.append(SIMD2(t, 1))
            positions.append(SIMD3(c * inner, y, s * inner))
            normals.append(up)
            uvs.append(SIMD2(t, 0))
        }

        for i in 0..<segments {
            let base = UInt32(i * 2)
            indices.append(contentsOf: [base, base + 1, base + 3, base, base + 3, base + 2])
        }

        var descriptor = MeshDescriptor(name: "GroundErosionEdgeRibbon")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        return try! MeshResource.generate(from: [descriptor])
    }

    static func makeAnnulusMesh(
        innerRadius: Float,
        outerRadius: Float,
        y: Float,
        segments: Int,
        outerNoise: Float = 0
    ) -> MeshResource {
        let noise = EdgeNoise(
            amp1: outerNoise,
            freq1: 4,
            amp2: outerNoise * 0.55,
            freq2: 9,
            amp3: outerNoise * 0.3,
            freq3: 17,
            phase: 0.7
        )
        return makeRefinedEdgeRibbon(
            innerRadius: innerRadius,
            outerRadius: outerRadius,
            y: y,
            segments: segments,
            noise: noise,
            widthNoise: outerNoise > 0 ? 0.4 : 0
        )
    }
}
