//
//  StylizedFlowerFactory.swift
//  xushici
//
//  Placeholder low-poly flower ring. Final silhouette to be locked via HTML preview.
//

import RealityKit
import UIKit

enum StylizedFlowerFactory {
    static let flowerCount = 300
    /// Fixed world-space ring (not parented to scaling ground).
    static let ringRadius: Float = 3.0
    static let ringRadiusJitter: Float = 0.25
    static let petalCount = 5
    /// Stylized pure-white small bloom (~1.8 cm across).
    static let flowerRadius: Float = 0.018
    static let bloomHeight: Float = 0.01
    static let stemHeight: Float = 0.055
    static let stemRadius: Float = 0.0022

    @MainActor
    static func makeFlowerRing(parentedTo parent: Entity) -> Entity {
        let mesh = makeFlowerMesh()
        let petal = UnlitMaterial(color: .white)
        let center = UnlitMaterial(color: UIColor(white: 0.96, alpha: 1))
        let stem = UnlitMaterial(color: UIColor(white: 0.88, alpha: 1))
        let root = UnlitMaterial(color: UIColor(white: 0.78, alpha: 1))

        let entity = ModelEntity(mesh: mesh, materials: [petal, center, stem, root])
        entity.name = "StylizedFlowerRing"

        if let instances = try? makeInstanceData(count: flowerCount) {
            let modelID = mesh.contents.models.first?.id
            if let component = try? MeshInstancesComponent(
                mesh: mesh,
                modelID: modelID,
                instances: instances
            ) {
                entity.components.set(component)
            }
        }

        entity.position = SIMD3(0, 0.012, 0)
        parent.addChild(entity)
        return entity
    }

    @MainActor
    private static func makeInstanceData(count: Int) throws -> LowLevelInstanceData {
        let data = try LowLevelInstanceData(instanceCount: count)
        data.withMutableTransforms { transforms in
            for i in 0..<count {
                let u0 = hash01(i, salt: 1)
                let u1 = hash01(i, salt: 2)
                let u2 = hash01(i, salt: 3)
                let t = Float(i) / Float(count)
                let angle = Float(i) * 2.399963 + u0 * 0.15
                let radial = ringRadius
                    + (t - 0.5) * ringRadiusJitter * 0.35
                    + (u1 - 0.5) * 2 * ringRadiusJitter
                let yaw = u2 * Float.pi * 2
                let scale = 0.85 + hash01(i, salt: 4) * 0.3
                let transform = Transform(
                    scale: SIMD3(repeating: scale),
                    rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]),
                    translation: SIMD3(sin(angle) * radial, 0, cos(angle) * radial)
                )
                transforms[i] = transform.matrix
            }
        }
        return data
    }

    /// Materials: 0 petals, 1 center, 2 stem, 3 roots.
    @MainActor
    static func makeFlowerMesh() -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        var materialIndices: [UInt32] = []

        let up = SIMD3<Float>(0, 1, 0)
        let stemTop = stemHeight
        let bloomY = stemTop
        let r = flowerRadius
        let petalInner = r * 0.28
        let petalOuter = r

        appendPrism(
            positions: &positions, normals: &normals, indices: &indices,
            materialIndices: &materialIndices, material: 2,
            bottomY: 0, topY: stemTop, radius: stemRadius, sides: 4
        )

        for k in 0..<3 {
            let a = Float(k) / 3 * Float.pi * 2 + 0.4
            let baseL = SIMD3(sin(a - 0.35) * stemRadius * 1.2, 0.001, cos(a - 0.35) * stemRadius * 1.2)
            let baseR = SIMD3(sin(a + 0.35) * stemRadius * 1.2, 0.001, cos(a + 0.35) * stemRadius * 1.2)
            let tip = SIMD3(sin(a) * 0.016, -0.009, cos(a) * 0.016)
            let mid = SIMD3(sin(a) * 0.009, -0.004, cos(a) * 0.009)
            let base = UInt32(positions.count)
            let n = simd_normalize(SIMD3(sin(a), 0.35, cos(a)))
            positions.append(contentsOf: [baseL, baseR, tip, mid])
            normals.append(contentsOf: [n, n, n, n])
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
            materialIndices.append(contentsOf: [3, 3])
        }

        for p in 0..<petalCount {
            let a0 = Float(p) / Float(petalCount) * Float.pi * 2
            let a1 = Float(p + 1) / Float(petalCount) * Float.pi * 2
            let mid = (a0 + a1) * 0.5
            let half = (a1 - a0) * 0.42
            let baseL = SIMD3(sin(mid - half) * petalInner, bloomY + bloomHeight * 0.15, cos(mid - half) * petalInner)
            let baseR = SIMD3(sin(mid + half) * petalInner, bloomY + bloomHeight * 0.15, cos(mid + half) * petalInner)
            let tip = SIMD3(sin(mid) * petalOuter, bloomY + bloomHeight * 0.55, cos(mid) * petalOuter)
            let cup = SIMD3(
                sin(mid) * (petalInner + petalOuter) * 0.5,
                bloomY + bloomHeight * 0.72,
                cos(mid) * (petalInner + petalOuter) * 0.5
            )
            let base = UInt32(positions.count)
            positions.append(contentsOf: [baseL, baseR, tip, cup])
            normals.append(contentsOf: [up, up, up, up])
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
            materialIndices.append(contentsOf: [0, 0])
        }

        let centerR = petalInner * 1.05
        let centerY = bloomY + bloomHeight * 0.2
        let hub = UInt32(positions.count)
        positions.append(SIMD3(0, centerY + 0.004, 0))
        normals.append(up)
        for i in 0..<6 {
            let a = Float(i) / 6 * Float.pi * 2
            positions.append(SIMD3(sin(a) * centerR, centerY, cos(a) * centerR))
            normals.append(up)
        }
        for i in 0..<6 {
            indices.append(contentsOf: [hub, hub + 1 + UInt32(i), hub + 1 + UInt32((i + 1) % 6)])
            materialIndices.append(1)
        }

        var descriptor = MeshDescriptor(name: "StylizedFlower")
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .perFace(materialIndices)
        return try! MeshResource.generate(from: [descriptor])
    }

    private static func appendPrism(
        positions: inout [SIMD3<Float>],
        normals: inout [SIMD3<Float>],
        indices: inout [UInt32],
        materialIndices: inout [UInt32],
        material: UInt32,
        bottomY: Float,
        topY: Float,
        radius: Float,
        sides: Int
    ) {
        let base = UInt32(positions.count)
        for i in 0..<sides {
            let a0 = Float(i) / Float(sides) * Float.pi * 2
            let a1 = Float(i + 1) / Float(sides) * Float.pi * 2
            let mid = (a0 + a1) * 0.5
            let n = SIMD3(sin(mid), 0, cos(mid))
            let b0 = SIMD3(sin(a0) * radius, bottomY, cos(a0) * radius)
            let b1 = SIMD3(sin(a1) * radius, bottomY, cos(a1) * radius)
            let t0 = SIMD3(sin(a0) * radius, topY, cos(a0) * radius)
            let t1 = SIMD3(sin(a1) * radius, topY, cos(a1) * radius)
            let vi = base + UInt32(i * 4)
            positions.append(contentsOf: [b0, b1, t1, t0])
            normals.append(contentsOf: [n, n, n, n])
            indices.append(contentsOf: [vi, vi + 1, vi + 2, vi, vi + 2, vi + 3])
            materialIndices.append(contentsOf: [material, material])
        }
    }

    private static func hash01(_ i: Int, salt: Int) -> Float {
        var x = UInt32(truncatingIfNeeded: i &* 747_796_405 &+ salt &* 289_133_645_3)
        x = (x ^ (x >> 16)) &* 0x7FEB_352D
        x = (x ^ (x >> 15)) &* 0x846C_A68B
        x = x ^ (x >> 16)
        return Float(x >> 8) / Float(1 << 24)
    }
}
