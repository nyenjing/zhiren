//
//  HeavenSplitterMeshFactory.swift
//  xushici
//
//  Procedural horizontal slash ribbons + rift band + shockwave ring.
//

import RealityKit
import simd

enum HeavenSplitterMeshFactory {
    // MARK: - Horizontal ribbon

    /// Flat horizontal ribbon in the XY plane (face +Z toward wearer when stage at -Z).
    /// U along length (0→1 left→right), V across height (0→1 bottom→top). Double-sided.
    static func makeHorizontalRibbon(
        width: Float,
        halfHeight: Float,
        segments: Int,
        name: String
    ) throws -> MeshResource {
        let n = max(48, segments)
        let halfW = width * 0.5

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        positions.reserveCapacity((n + 1) * 2)
        normals.reserveCapacity((n + 1) * 2)
        uvs.reserveCapacity((n + 1) * 2)

        let faceN = SIMD3<Float>(0, 0, 1)
        for i in 0...n {
            let t = Float(i) / Float(n)
            let x = -halfW + t * width
            // Slight end taper in mesh so tips read thinner even before shader.
            let endFade = tipScale(t)
            let hy = halfHeight * endFade
            positions.append(SIMD3(x, hy, 0))
            positions.append(SIMD3(x, -hy, 0))
            normals.append(faceN)
            normals.append(faceN)
            uvs.append(SIMD2(t, 0))
            uvs.append(SIMD2(t, 1))
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(n * 12)
        for i in 0..<n {
            let b = UInt32(i * 2)
            // Front (+Z)
            indices.append(contentsOf: [b, b + 1, b + 3, b, b + 3, b + 2])
            // Back (−Z)
            indices.append(contentsOf: [b, b + 3, b + 1, b, b + 2, b + 3])
        }

        var desc = MeshDescriptor(name: name)
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    /// Rift band: same layout as ribbon but uses full half-height (open amount is shader-driven).
    static func makeRiftBand(
        width: Float,
        maxHeight: Float,
        segments: Int
    ) throws -> MeshResource {
        try makeHorizontalRibbon(
            width: width,
            halfHeight: maxHeight * 0.5,
            segments: segments,
            name: "HeavenSplitterRift"
        )
    }

    // MARK: - Shockwave ring

    /// Unit-major-radius torus; scale entity to expand.
    static func makeRingMesh(majorRadius: Float = 1.0, minorRadius: Float = 0.022) -> MeshResource {
        let majorSeg = 48
        let minorSeg = 8
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(majorSeg * minorSeg)
        normals.reserveCapacity(majorSeg * minorSeg)

        for i in 0..<majorSeg {
            let u = Float(i) / Float(majorSeg) * 2 * .pi
            let cu = cos(u), su = sin(u)
            let center = SIMD3(cu * majorRadius, 0, su * majorRadius)
            for j in 0..<minorSeg {
                let v = Float(j) / Float(minorSeg) * 2 * .pi
                let cv = cos(v), sv = sin(v)
                let normal = SIMD3(cu * cv, sv, su * cv)
                positions.append(center + normal * minorRadius)
                normals.append(normal)
            }
        }

        for i in 0..<majorSeg {
            let i0 = i * minorSeg
            let i1 = ((i + 1) % majorSeg) * minorSeg
            for j in 0..<minorSeg {
                let j1 = (j + 1) % minorSeg
                let a = UInt32(i0 + j)
                let b = UInt32(i1 + j)
                let c = UInt32(i1 + j1)
                let d = UInt32(i0 + j1)
                indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }

        var desc = MeshDescriptor(name: "HeavenSplitterRing")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [desc]))
            ?? MeshResource.generateSphere(radius: majorRadius)
    }

    // MARK: - Helpers

    /// Soft tip scale: full in the middle, tapered toward ends.
    private static func tipScale(_ t: Float) -> Float {
        let edge = min(t, 1 - t) * 2
        // Keep most of the length full-width; only outer ~18% tapers.
        let u = max(0, min(1, (edge - 0.0) / 0.18))
        return 0.15 + 0.85 * (u * u * (3 - 2 * u))
    }
}
