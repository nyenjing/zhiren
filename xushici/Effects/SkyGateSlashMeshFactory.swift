//
//  SkyGateSlashMeshFactory.swift
//  xushici
//
//  Procedural far-field slash arc ribbon + sky-gate frame.
//

import RealityKit
import UIKit
import simd

enum SkyGateSlashMeshFactory {
    // MARK: - Slash arc

    /// Circular arc centered on the wearer: equidistant ~radius meters (comfortable far field).
    /// U along arc (0→1), V across ribbon (0→1). Single-sided strip (pair with faceCulling=.none).
    static func makeSlashArc(
        radius: Float,
        arcDegrees: Float,
        halfWidth: Float,
        camberFraction: Float,
        segments: Int,
        stageHeight: Float
    ) throws -> MeshResource {
        let n = max(48, segments)
        let halfAngle = arcDegrees * (.pi / 180) * 0.5
        let camber = radius * camberFraction

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        positions.reserveCapacity((n + 1) * 2)
        normals.reserveCapacity((n + 1) * 2)
        uvs.reserveCapacity((n + 1) * 2)

        var centers: [SIMD3<Float>] = []
        var tangents: [SIMD3<Float>] = []
        centers.reserveCapacity(n + 1)
        tangents.reserveCapacity(n + 1)

        for i in 0...n {
            let t = Float(i) / Float(n)
            let a = -halfAngle + t * (2 * halfAngle)
            // Equidistant arc on horizontal circle; slight upward camber at mid.
            let x = sin(a) * radius
            let z = -cos(a) * radius
            let y = stageHeight + sin(t * .pi) * camber
            centers.append(SIMD3(x, y, z))
        }
        for i in 0...n {
            let prev = centers[max(0, i - 1)]
            let next = centers[min(n, i + 1)]
            let t = next - prev
            let len = simd_length(t)
            tangents.append(len > 1e-6 ? t / len : SIMD3(1, 0, 0))
        }

        // Parallel-transport a side vector (prefer world up cross tangent).
        var sides: [SIMD3<Float>] = []
        sides.reserveCapacity(n + 1)
        var prevSide: SIMD3<Float>?
        for i in 0...n {
            var side = simd_cross(tangents[i], SIMD3(0, 1, 0))
            if simd_length_squared(side) < 1e-8 {
                side = simd_cross(tangents[i], SIMD3(0, 0, 1))
            }
            side = simd_normalize(side)
            if let prev = prevSide, simd_dot(side, prev) < 0 {
                side = -side
            }
            sides.append(side)
            prevSide = side
        }

        for i in 0...n {
            let t = Float(i) / Float(n)
            let c = centers[i]
            let side = sides[i]
            let faceN = simd_normalize(simd_cross(side, tangents[i]))
            let left = c - side * halfWidth
            let right = c + side * halfWidth
            positions.append(left)
            positions.append(right)
            normals.append(faceN)
            normals.append(faceN)
            uvs.append(SIMD2(t, 0))
            uvs.append(SIMD2(t, 1))
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(n * 6)
        for i in 0..<n {
            let b = UInt32(i * 2)
            // One strip only — back faces via material faceCulling=.none (avoids ghost double ribbon).
            indices.append(contentsOf: [b, b + 1, b + 3, b, b + 3, b + 2])
        }

        var desc = MeshDescriptor(name: "SkyGateSlashArc")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    // MARK: - Sky gate

    /// Assembles left/right pillars + lintel + portal plane under `parent`.
    /// Local origin at gate base center; caller's transform places it in the world.
    @MainActor
    static func makeSkyGate(
        width: Float,
        height: Float,
        portalMaterial: RealityKit.Material,
        structureColor: UIColor = UIColor(white: 0.92, alpha: 1)
    ) -> (root: Entity, portal: ModelEntity) {
        let root = Entity()
        root.name = "SkyGate"

        var stone = UnlitMaterial(color: structureColor)
        stone.blending = .transparent(opacity: .init(floatLiteral: 0.92))

        let pillarW = width * 0.11
        let pillarD = width * 0.09
        let lintelH = height * 0.1
        let innerW = width - pillarW * 2.2
        let innerH = height - lintelH * 1.6

        let pillarMesh = MeshResource.generateBox(size: SIMD3(pillarW, height, pillarD), cornerRadius: pillarW * 0.08)
        let left = ModelEntity(mesh: pillarMesh, materials: [stone])
        left.name = "GatePillarL"
        left.position = SIMD3(-(width * 0.5 - pillarW * 0.5), height * 0.5, 0)
        root.addChild(left)

        let right = ModelEntity(mesh: pillarMesh, materials: [stone])
        right.name = "GatePillarR"
        right.position = SIMD3(width * 0.5 - pillarW * 0.5, height * 0.5, 0)
        root.addChild(right)

        let lintelMesh = MeshResource.generateBox(
            size: SIMD3(width, lintelH, pillarD * 1.15),
            cornerRadius: lintelH * 0.15
        )
        let lintel = ModelEntity(mesh: lintelMesh, materials: [stone])
        lintel.name = "GateLintel"
        lintel.position = SIMD3(0, height - lintelH * 0.5, 0)
        root.addChild(lintel)

        // Soft threshold / foot stone.
        let baseMesh = MeshResource.generateBox(
            size: SIMD3(width * 1.05, lintelH * 0.55, pillarD * 1.4),
            cornerRadius: lintelH * 0.1
        )
        let base = ModelEntity(mesh: baseMesh, materials: [stone])
        base.name = "GateBase"
        base.position = SIMD3(0, lintelH * 0.25, 0)
        root.addChild(base)

        let portalMesh = MeshResource.generatePlane(width: innerW, height: innerH)
        let portal = ModelEntity(mesh: portalMesh, materials: [portalMaterial])
        portal.name = "GatePortal"
        portal.position = SIMD3(0, height * 0.48, pillarD * 0.15)
        // Plane faces +Z by default; gate faces wearer (+Z toward user when gate at -Z).
        root.addChild(portal)

        return (root, portal)
    }
}
