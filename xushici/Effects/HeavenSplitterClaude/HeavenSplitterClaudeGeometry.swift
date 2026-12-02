//
//  HeavenSplitterClaudeGeometry.swift
//  xushici
//
//  一剑开天 · Claude 制作 — procedural meshes.
//  Made by Claude.
//
//  Stage space: +X right along the slash, +Y up, +Z back toward the wearer.
//  Every long element follows the same `arcZ(u)` curve so slash, rift and mist stay coplanar.
//

import Metal
import RealityKit
import simd

struct HSCRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func signed() -> Float { range(-1, 1) }
}

enum HSCGeometry {

    static func arcZ(u: Float, sag: Float) -> Float {
        let c = u * 2 - 1
        return c * c * sag
    }

    /// Flat ribbon along the slash curve; `uv.x` runs along the span, `uv.y` = 0.5 on the centreline.
    static func makeRibbon(
        span: Float,
        height: Float,
        sag: Float,
        zOffset: Float,
        segments: Int,
        name: String
    ) throws -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity((segments + 1) * 2)

        for i in 0...segments {
            let u = Float(i) / Float(segments)
            let x = (u - 0.5) * span
            let z = arcZ(u: u, sag: sag) + zOffset
            for row in 0...1 {
                let v = Float(row)
                positions.append(SIMD3(x, (v - 0.5) * height, z))
                normals.append(SIMD3(0, 0, 1))
                uvs.append(SIMD2(u, v))
            }
        }
        for i in 0..<segments {
            let a = UInt32(i * 2), b = a + 1, c = a + 2, d = a + 3
            indices.append(contentsOf: [a, c, d, a, d, b])
        }

        var desc = MeshDescriptor(name: name)
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    /// Flat-shaded irregular octahedron, roughly unit size.
    static func makeShard(seed: UInt64) throws -> MeshResource {
        var rng = HSCRandom(seed: seed)
        let tips: [SIMD3<Float>] = [
            SIMD3(rng.range(0.5, 1.0), rng.signed() * 0.2, rng.signed() * 0.2),
            SIMD3(-rng.range(0.4, 0.9), rng.signed() * 0.2, rng.signed() * 0.2),
            SIMD3(rng.signed() * 0.2, rng.range(0.6, 1.4), rng.signed() * 0.2),
            SIMD3(rng.signed() * 0.2, -rng.range(0.4, 1.1), rng.signed() * 0.2),
            SIMD3(rng.signed() * 0.2, rng.signed() * 0.2, rng.range(0.15, 0.45)),
            SIMD3(rng.signed() * 0.2, rng.signed() * 0.2, -rng.range(0.15, 0.45)),
        ]
        let faces: [(Int, Int, Int)] = [
            (0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4),
            (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5),
        ]
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for (a, b, c) in faces {
            let pa = tips[a], pb = tips[b], pc = tips[c]
            var n = simd_cross(pb - pa, pc - pa)
            n = simd_length_squared(n) > 1e-8 ? simd_normalize(n) : SIMD3(0, 0, 1)
            let base = UInt32(positions.count)
            positions.append(contentsOf: [pa, pb, pc])
            normals.append(contentsOf: [n, n, n])
            indices.append(contentsOf: [base, base + 1, base + 2])
        }
        var desc = MeshDescriptor(name: "HSCShard\(seed)")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }
}

// MARK: - Deformable 3D rift

/// Two `LowLevelMesh`es rewritten on the CPU every frame:
/// - `walls`: a half-elliptic trough that sinks `depth` metres behind the slash plane,
///   so both eyes see real parallax into the tear (not a flat texture).
/// - `lips`: thin glow strips riding the jagged upper and lower edges.
@MainActor
final class HSCRiftSurface {

    private struct Vertex {
        var px: Float, py: Float, pz: Float
        var nx: Float, ny: Float, nz: Float
        var u: Float, v: Float
    }

    private static let attributes: [LowLevelMesh.Attribute] = [
        .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
        .init(semantic: .normal, format: .float3, layoutIndex: 0, offset: 12),
        .init(semantic: .uv0, format: .float2, layoutIndex: 0, offset: 24),
    ]
    private static let layouts: [LowLevelMesh.Layout] = [
        .init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride),
    ]

    let walls: LowLevelMesh
    let lips: LowLevelMesh

    private let columns: Int
    private let rings: Int
    private let span: Float
    private let sag: Float
    private let maxHeight: Float
    private let depth: Float

    private var upperJag: [Float]
    private var lowerJag: [Float]

    init(columns: Int, rings: Int, span: Float, sag: Float, maxHeight: Float, depth: Float) throws {
        self.columns = columns
        self.rings = rings
        self.span = span
        self.sag = sag
        self.maxHeight = maxHeight
        self.depth = depth
        upperJag = Array(repeating: 0, count: columns + 1)
        lowerJag = Array(repeating: 0, count: columns + 1)

        let wallVerts = (columns + 1) * (rings + 1)
        let wallIndices = columns * rings * 6
        walls = try Self.makeMesh(vertexCount: wallVerts, indexCount: wallIndices)

        let lipVerts = 2 * (columns + 1) * 2
        let lipIndices = 2 * columns * 6
        lips = try Self.makeMesh(vertexCount: lipVerts, indexCount: lipIndices)

        let bounds = BoundingBox(
            min: [-span * 0.5 - 0.5, -maxHeight - 0.5, -depth - 0.5],
            max: [span * 0.5 + 0.5, maxHeight + 0.5, sag + 0.5]
        )
        writeWallIndices()
        writeLipIndices()
        walls.parts.replaceAll([LowLevelMesh.Part(indexCount: wallIndices, topology: .triangle, bounds: bounds)])
        lips.parts.replaceAll([LowLevelMesh.Part(indexCount: lipIndices, topology: .triangle, bounds: bounds)])
        reseed(1)
        update(spread: 0, height: 0)
    }

    /// New jagged edge profile per trigger so no two cuts look identical.
    func reseed(_ seed: UInt64) {
        var rng = HSCRandom(seed: seed)
        upperJag = Self.jaggedProfile(count: columns + 1, rng: &rng)
        lowerJag = Self.jaggedProfile(count: columns + 1, rng: &rng)
    }

    func update(spread: Float, height: Float) {
        let halfH = maxHeight * 0.5
        let lipHalfWidth = maxHeight * 0.075
        let front = spread * 1.15

        walls.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let wallVerts = raw.bindMemory(to: Vertex.self)
            lips.withUnsafeMutableBytes(bufferIndex: 0) { lipRaw in
                let lipVerts = lipRaw.bindMemory(to: Vertex.self)

                for i in 0...columns {
                    let u = Float(i) / Float(columns)
                    let x = (u - 0.5) * span
                    let zArc = HSCGeometry.arcZ(u: u, sag: sag)
                    let d = abs(u * 2 - 1)
                    let lens = pow(max(0, 1 - d * d), 0.55)
                    let reach = 1 - HSCTimeline.smooth(HSCTimeline.ramp(d, front - 0.2, front))
                    let open = lens * reach * height

                    let hU = open * halfH * (1 + 0.45 * upperJag[i])
                    let hL = open * halfH * (1 + 0.45 * lowerJag[i])
                    let sink = depth * min(1, open * 1.25)

                    for j in 0...rings {
                        let s = Float(j) / Float(rings)
                        let theta = s * .pi
                        let h = s <= 0.5 ? hU : hL
                        let c = cos(theta), sn = sin(theta)
                        var n = SIMD3<Float>(0, -c / max(h, 0.01), sn / max(sink, 0.01))
                        n = simd_length_squared(n) > 1e-8 ? simd_normalize(n) : SIMD3(0, 0, 1)
                        wallVerts[i * (rings + 1) + j] = Vertex(
                            px: x, py: h * c, pz: zArc - sink * sn,
                            nx: n.x, ny: n.y, nz: n.z,
                            u: u, v: s
                        )
                    }

                    let w = open > 0.002 ? lipHalfWidth * (0.35 + 0.65 * min(1, open * 1.5)) : 0
                    let zLip = zArc + 0.006
                    let upperBase = i * 2
                    let lowerBase = (columns + 1) * 2 + i * 2
                    lipVerts[upperBase] = Vertex(px: x, py: hU - w, pz: zLip, nx: 0, ny: 0, nz: 1, u: u, v: 0)
                    lipVerts[upperBase + 1] = Vertex(px: x, py: hU + w, pz: zLip, nx: 0, ny: 0, nz: 1, u: u, v: 1)
                    lipVerts[lowerBase] = Vertex(px: x, py: -hL - w, pz: zLip, nx: 0, ny: 0, nz: 1, u: u, v: 0)
                    lipVerts[lowerBase + 1] = Vertex(px: x, py: -hL + w, pz: zLip, nx: 0, ny: 0, nz: 1, u: u, v: 1)
                }
            }
        }
    }

    /// Local opening at a span fraction — lets particles spawn on the actual lip.
    func lipHeights(atU u: Float, spread: Float, height: Float) -> (upper: Float, lower: Float) {
        let i = max(0, min(columns, Int((u * Float(columns)).rounded())))
        let d = abs(u * 2 - 1)
        let lens = pow(max(0, 1 - d * d), 0.55)
        let front = spread * 1.15
        let reach = 1 - HSCTimeline.smooth(HSCTimeline.ramp(d, front - 0.2, front))
        let open = lens * reach * height * maxHeight * 0.5
        return (open * (1 + 0.45 * upperJag[i]), open * (1 + 0.45 * lowerJag[i]))
    }

    // MARK: - Private

    private static func makeMesh(vertexCount: Int, indexCount: Int) throws -> LowLevelMesh {
        var desc = LowLevelMesh.Descriptor()
        desc.vertexCapacity = vertexCount
        desc.indexCapacity = indexCount
        desc.vertexAttributes = attributes
        desc.vertexLayouts = layouts
        desc.indexType = .uint32
        return try LowLevelMesh(descriptor: desc)
    }

    private func writeWallIndices() {
        let stride = rings + 1
        walls.withUnsafeMutableIndices { raw in
            let idx = raw.bindMemory(to: UInt32.self)
            var k = 0
            for i in 0..<columns {
                for j in 0..<rings {
                    let a = UInt32(i * stride + j)
                    let b = UInt32((i + 1) * stride + j)
                    let c = b + 1
                    let d = a + 1
                    idx[k] = a; idx[k + 1] = d; idx[k + 2] = c
                    idx[k + 3] = a; idx[k + 4] = c; idx[k + 5] = b
                    k += 6
                }
            }
        }
    }

    private func writeLipIndices() {
        lips.withUnsafeMutableIndices { raw in
            let idx = raw.bindMemory(to: UInt32.self)
            var k = 0
            for strip in 0..<2 {
                let base = strip * (columns + 1) * 2
                for i in 0..<columns {
                    let a = UInt32(base + i * 2)
                    let b = a + 1, c = a + 2, d = a + 3
                    idx[k] = a; idx[k + 1] = c; idx[k + 2] = d
                    idx[k + 3] = a; idx[k + 4] = d; idx[k + 5] = b
                    k += 6
                }
            }
        }
    }

    /// Smoothed value noise in [-1, 1] with a few sharp notches for a torn look.
    private static func jaggedProfile(count: Int, rng: inout HSCRandom) -> [Float] {
        let knots = 24
        let coarse = (0...knots).map { _ in rng.signed() }
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let p = Float(i) / Float(max(1, count - 1)) * Float(knots)
            let k = min(knots - 1, Int(p))
            let f = HSCTimeline.smooth(p - Float(k))
            out[i] = coarse[k] + (coarse[k + 1] - coarse[k]) * f
        }
        for _ in 0..<(count / 10) {
            let i = Int(rng.unit() * Float(count - 1))
            let amp = rng.range(0.4, 0.9) * (rng.unit() > 0.5 ? 1 : -1)
            for o in -1...1 where (0..<count).contains(i + o) {
                out[i + o] += amp * (o == 0 ? 1 : 0.45)
            }
        }
        return out.map { max(-1, min(1.4, $0)) }
    }
}
