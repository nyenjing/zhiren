//
//  HeavenSplitterFullMeshBuilder.swift
//  xushici
//
//  Procedural 3D meshes for Heaven Splitter (一剑开天):
//  - SlashMeshBuilder: curved horizontal ribbons for CoreLine, InnerGlow, OuterGlow, ResidualMist
//  - RiftMeshBuilder: front torn-lip plane + 3D recessed concave abyssal pocket (stereo depth)
//  - ShockwaveMeshBuilder: radial energy wave disc + 3D torus shock ring
//  - DebrisMeshBuilder: faceted asymmetric 3D spatial crystal shards
//

import RealityKit
import simd

enum HeavenSplitterFullMeshBuilder {

    // MARK: - Shared Horizontal Arc Wrap

    /// Gentle forward arc wrap at the outer tips so a ~25m wide slash at 8m distance
    /// frames peripheral stereo vision cleanly while still reading as a razor-straight horizon cut.
    private static func horizontalArcOffsetZ(u: Float, width: Float, arcWrapDepth: Float) -> Float {
        let centered = (u - 0.5) * 2.0 // -1 ... +1
        return centered * centered * arcWrapDepth
    }

    private static func longitudinalTipTaper(_ u: Float, minEndScale: Float = 0.08) -> Float {
        let edge = min(u, 1.0 - u) * 2.0 // 0 at tips, 1 at center
        let t = max(0.0, min(1.0, edge / 0.22))
        let smooth = t * t * (3.0 - 2.0 * t)
        return minEndScale + (1.0 - minEndScale) * smooth
    }

    // MARK: - 1. Slash & Glow Ribbon Mesh

    /// Builds a double-sided subdivided ribbon in stage XY (+ subtle Z wrap).
    /// `UV.x` ∈ [0, 1] left→right, `UV.y` ∈ [0, 1] bottom→top (`0.5` = centerline).
    static func makeSlashRibbon(
        width: Float,
        fullHeight: Float,
        arcWrapDepth: Float,
        zOffset: Float,
        segmentsX: Int,
        segmentsY: Int = 6,
        taperEnds: Bool = true,
        name: String
    ) throws -> MeshResource {
        let nx = max(48, segmentsX)
        let ny = max(2, segmentsY)
        let halfW = width * 0.5
        let halfH = fullHeight * 0.5

        let rowStride = ny + 1
        let singleSideVertCount = (nx + 1) * rowStride

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        positions.reserveCapacity(singleSideVertCount * 2)
        normals.reserveCapacity(singleSideVertCount * 2)
        uvs.reserveCapacity(singleSideVertCount * 2)

        // Front side (+Z facing wearer)
        for ix in 0...nx {
            let u = Float(ix) / Float(nx)
            let x = -halfW + u * width
            let taper = taperEnds ? longitudinalTipTaper(u) : 1.0
            let localHalfH = halfH * taper
            let z = horizontalArcOffsetZ(u: u, width: width, arcWrapDepth: arcWrapDepth) + zOffset

            // Subtle tangent-aware normal
            let dzdx = (8.0 * (u - 0.5) * arcWrapDepth) / max(width, 0.1)
            let frontNormal = simd_normalize(SIMD3<Float>(-dzdx, 0.0, 1.0))

            for iy in 0...ny {
                let v = Float(iy) / Float(ny)
                let y = (v - 0.5) * 2.0 * localHalfH
                positions.append(SIMD3(x, y, z))
                normals.append(frontNormal)
                uvs.append(SIMD2(u, v))
            }
        }

        // Back side (-Z facing far space, for head-turn / oblique stereo viewing)
        for k in 0..<singleSideVertCount {
            positions.append(positions[k])
            normals.append(-normals[k])
            uvs.append(uvs[k])
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(nx * ny * 12)

        for ix in 0..<nx {
            for iy in 0..<ny {
                let a = UInt32(ix * rowStride + iy)
                let b = UInt32((ix + 1) * rowStride + iy)
                let c = UInt32((ix + 1) * rowStride + (iy + 1))
                let d = UInt32(ix * rowStride + (iy + 1))
                // Front (+Z) counter-clockwise
                indices.append(contentsOf: [a, b, c, a, c, d])

                let backOff = UInt32(singleSideVertCount)
                let ab = a + backOff
                let bb = b + backOff
                let cb = c + backOff
                let db = d + backOff
                // Back (-Z) reversed winding
                indices.append(contentsOf: [ab, cb, bb, ab, db, cb])
            }
        }

        var desc = MeshDescriptor(name: name)
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    // MARK: - 2. 3D Recessed Spatial Rift Cavity Mesh

    /// Builds a concave 3D vaulted trench recessed in `-Z` behind the rift aperture.
    /// Its top/bottom edges (`V = 0` / `V = 1`) weld to the front tear plane while its centerline
    /// (`V = 0.5`) plunges `-cavityDepth` into deep space, creating genuine binocular stereo parallax
    /// on Apple Vision Pro when the user turns or moves their head.
    static func makeRecessedRiftAbyssCavity(
        width: Float,
        maxHeight: Float,
        arcWrapDepth: Float,
        cavityDepth: Float,
        segmentsX: Int,
        segmentsY: Int = 14
    ) throws -> MeshResource {
        let nx = max(64, segmentsX)
        let ny = max(8, segmentsY)
        let halfW = width * 0.5
        // Slightly taller UV canvas so jagged edges & outer corona never clip against quad bounds.
        let canvasHalfH = maxHeight * 0.85
        let rowStride = ny + 1
        let singleCount = (nx + 1) * rowStride

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        positions.reserveCapacity(singleCount * 2)
        normals.reserveCapacity(singleCount * 2)
        uvs.reserveCapacity(singleCount * 2)

        for ix in 0...nx {
            let u = Float(ix) / Float(nx)
            let x = -halfW + u * width
            let baseZ = horizontalArcOffsetZ(u: u, width: width, arcWrapDepth: arcWrapDepth) - 0.02
            let spanEnvelope = pow(max(0.0, sin(u * .pi)), 0.55)

            for iy in 0...ny {
                let v = Float(iy) / Float(ny)
                let y = (v - 0.5) * 2.0 * canvasHalfH
                // Concave vault: 0 at outer edges, 1 at center V = 0.5.
                let vSin = max(0.0, sin(v * .pi))
                let depthVault = vSin * vSin * cavityDepth * spanEnvelope
                let z = baseZ - depthVault

                // Inward-facing vault normal so Fresnel darkens/shifts realistically with head motion.
                let dv = (v - 0.5) * 2.0
                let inwardNormal = simd_normalize(SIMD3<Float>(0.0, -dv * 0.65, 1.0))

                positions.append(SIMD3(x, y, z))
                normals.append(inwardNormal)
                uvs.append(SIMD2(u, v))
            }
        }

        for k in 0..<singleCount {
            positions.append(positions[k])
            normals.append(-normals[k])
            uvs.append(uvs[k])
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(nx * ny * 12)
        for ix in 0..<nx {
            for iy in 0..<ny {
                let a = UInt32(ix * rowStride + iy)
                let b = UInt32((ix + 1) * rowStride + iy)
                let c = UInt32((ix + 1) * rowStride + (iy + 1))
                let d = UInt32(ix * rowStride + (iy + 1))
                indices.append(contentsOf: [a, b, c, a, c, d])

                let backOff = UInt32(singleCount)
                indices.append(contentsOf: [
                    a + backOff, c + backOff, b + backOff,
                    a + backOff, d + backOff, c + backOff
                ])
            }
        }

        var desc = MeshDescriptor(name: "HSFRiftAbyssCavity")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    // MARK: - 3. Shockwave Disc & 3D Torus Ring

    /// Elliptical annular energy wave sheet (`UV` in `[0,1]×[0,1]`, center at `(0.5, 0.5)`).
    static func makeShockwaveWaveSheet(
        aspectX: Float = 2.35,
        segmentsRadial: Int = 56,
        segmentsRings: Int = 8
    ) throws -> MeshResource {
        let nr = max(32, segmentsRadial)
        let nRing = max(3, segmentsRings)
        let stride = nRing + 1
        let vertCount = (nr + 1) * stride

        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        positions.reserveCapacity(vertCount * 2)
        normals.reserveCapacity(vertCount * 2)
        uvs.reserveCapacity(vertCount * 2)

        let nFront = SIMD3<Float>(0, 0, 1)
        let innerFrac: Float = 0.14 // Hollow center so it never blocks CoreLine center

        for ia in 0...nr {
            let theta = Float(ia) / Float(nr) * (2.0 * .pi)
            let ct = cos(theta)
            let st = sin(theta)

            for ir in 0...nRing {
                let frac = Float(ir) / Float(nRing)
                let rad = innerFrac + (1.0 - innerFrac) * frac
                let x = ct * rad * aspectX
                let y = st * rad
                // Slight forward dome curve for 3D shockwave silhouette
                let z = sin(frac * .pi) * 0.14
                positions.append(SIMD3(x, y, z))
                normals.append(nFront)
                uvs.append(SIMD2(0.5 + ct * rad * 0.5, 0.5 + st * rad * 0.5))
            }
        }

        for k in 0..<vertCount {
            positions.append(positions[k])
            normals.append(-normals[k])
            uvs.append(uvs[k])
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(nr * nRing * 12)
        for ia in 0..<nr {
            for ir in 0..<nRing {
                let a = UInt32(ia * stride + ir)
                let b = UInt32((ia + 1) * stride + ir)
                let c = UInt32((ia + 1) * stride + (ir + 1))
                let d = UInt32(ia * stride + (ir + 1))
                indices.append(contentsOf: [a, b, c, a, c, d])

                let off = UInt32(vertCount)
                indices.append(contentsOf: [a + off, c + off, b + off, a + off, d + off, c + off])
            }
        }

        var desc = MeshDescriptor(name: "HSFShockwaveSheet")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }

    /// 3D horizontally-stretched torus ring for crisp 3D shockwave rim.
    static func makeShockwaveTorusRing(
        aspectX: Float = 2.35,
        majorRadius: Float = 1.0,
        minorRadius: Float = 0.018
    ) -> MeshResource {
        let majorSeg = 64
        let minorSeg = 8
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        for i in 0...majorSeg {
            let uFrac = Float(i) / Float(majorSeg)
            let u = uFrac * 2.0 * .pi
            let cu = cos(u)
            let su = sin(u)
            let center = SIMD3<Float>(cu * majorRadius * aspectX, su * majorRadius * 0.42, su * majorRadius * 0.88)

            for j in 0...minorSeg {
                let vFrac = Float(j) / Float(minorSeg)
                let v = vFrac * 2.0 * .pi
                let cv = cos(v)
                let sv = sin(v)
                let normal = simd_normalize(SIMD3<Float>(cu * cv, sv, su * cv))
                positions.append(center + normal * minorRadius)
                normals.append(normal)
                uvs.append(SIMD2(uFrac, vFrac))
            }
        }

        let stride = minorSeg + 1
        for i in 0..<majorSeg {
            for j in 0..<minorSeg {
                let a = UInt32(i * stride + j)
                let b = UInt32((i + 1) * stride + j)
                let c = UInt32((i + 1) * stride + (j + 1))
                let d = UInt32(i * stride + (j + 1))
                indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }

        var desc = MeshDescriptor(name: "HSFShockwaveTorus")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [desc]))
            ?? MeshResource.generateSphere(radius: majorRadius)
    }

    // MARK: - 4. 3D Faceted Space Debris Shard Mesh

    /// Builds a unit-scale (~1.0 radius) sharp faceted polyhedral space shard.
    /// Scale the entity to `0.03...0.12 m` per shard instance.
    static func makeDebrisShardMesh(variant: Int) -> MeshResource {
        let skewX: Float = variant % 3 == 0 ? 1.45 : (variant % 3 == 1 ? 0.85 : 1.15)
        let skewY: Float = variant % 3 == 0 ? 0.62 : (variant % 3 == 1 ? 1.35 : 0.78)
        let skewZ: Float = variant % 3 == 0 ? 0.42 : (variant % 3 == 1 ? 0.52 : 0.36)
        let twist: Float = Float(variant % 5) * 0.14

        let rawCorners: [SIMD3<Float>] = [
            SIMD3( 0.00 + twist,  1.00 * skewY,  0.05 * skewZ), // 0 top apex
            SIMD3(-0.08,         -0.95 * skewY, -0.04 * skewZ), // 1 bottom apex
            SIMD3( 0.92 * skewX,  0.14 * skewY,  0.18 * skewZ), // 2 +X
            SIMD3( 0.18 * skewX, -0.10 * skewY,  0.88 * skewZ), // 3 +Z
            SIMD3(-0.88 * skewX, -0.12 * skewY,  0.12 * skewZ), // 4 -X
            SIMD3(-0.15 * skewX,  0.16 * skewY, -0.90 * skewZ)  // 5 -Z
        ]

        let faces: [(Int, Int, Int)] = [
            (0, 3, 2), (0, 4, 3), (0, 5, 4), (0, 2, 5),
            (1, 2, 3), (1, 3, 4), (1, 4, 5), (1, 5, 2)
        ]

        // Flat-shaded per-face normals so crystal facets catch Fresnel light sharply!
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(faces.count * 3)
        normals.reserveCapacity(faces.count * 3)
        uvs.reserveCapacity(faces.count * 3)
        indices.reserveCapacity(faces.count * 3)

        for (fi, f) in faces.enumerated() {
            let p0 = rawCorners[f.0]
            let p1 = rawCorners[f.1]
            let p2 = rawCorners[f.2]
            let fn = simd_normalize(simd_cross(p1 - p0, p2 - p0))
            let base = UInt32(fi * 3)
            positions.append(contentsOf: [p0, p1, p2])
            normals.append(contentsOf: [fn, fn, fn])
            uvs.append(contentsOf: [SIMD2(0.5, 1.0), SIMD2(0.0, 0.0), SIMD2(1.0, 0.0)])
            indices.append(contentsOf: [base, base + 1, base + 2])
        }

        var desc = MeshDescriptor(name: "HSFDebrisShard_\(variant)")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [desc]))
            ?? MeshResource.generateBox(size: 0.5)
    }
}
