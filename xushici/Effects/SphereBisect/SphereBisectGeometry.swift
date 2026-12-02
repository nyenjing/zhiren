//
//  SphereBisectGeometry.swift
//  xushici
//
//  Closed spherical halves. The cut is a plane; each piece is a spherical
//  cap plus a flat disc so the section stays solid after the halves part.
//

import simd

struct SphereBisectHalfMesh: Equatable, Sendable {
    var positions: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    var indices: [UInt32]

    var isEmpty: Bool { indices.count < 3 }
}

struct SphereBisectPair: Equatable, Sendable {
    var positiveShell: SphereBisectHalfMesh
    var negativeShell: SphereBisectHalfMesh
    var positiveCap: SphereBisectHalfMesh
    var negativeCap: SphereBisectHalfMesh
    /// Cut-disc center in the same space as the mesh (sphere centered at origin).
    var capCenter: SIMD3<Float>
    var capRadius: Float
    var normal: SIMD3<Float>
}

enum SphereBisectGeometry {
    static func makePair(
        radius: Float,
        normal: SIMD3<Float>,
        offset: Float,
        rings: Int = 20,
        segments: Int = 40
    ) -> SphereBisectPair {
        let safeRadius = max(radius, 0.001)
        let nLength = simd_length(normal)
        let n = nLength > 1e-4 ? normal / nLength : SIMD3<Float>(0, 1, 0)
        let limit = safeRadius * 0.82
        let d = min(max(offset, -limit), limit)
        let rotation = quaternionAligningY(to: n)

        let phiCut = acos(min(max(d / safeRadius, -1), 1))
        let positiveShell = rotate(
            shell(phi0: 0, phi1: phiCut, rings: rings, segments: segments, radius: safeRadius),
            by: rotation
        )
        let negativeShell = rotate(
            shell(phi0: phiCut, phi1: .pi, rings: rings, segments: segments, radius: safeRadius),
            by: rotation
        )
        let capRadius = sqrt(max(0, safeRadius * safeRadius - d * d))
        let localCenter = SIMD3<Float>(0, d, 0)
        let positiveCap = rotate(
            disc(center: localCenter, radius: capRadius, segments: segments, outward: SIMD3(0, -1, 0)),
            by: rotation
        )
        let negativeCap = rotate(
            disc(center: localCenter, radius: capRadius, segments: segments, outward: SIMD3(0, 1, 0)),
            by: rotation
        )

        return SphereBisectPair(
            positiveShell: positiveShell,
            negativeShell: negativeShell,
            positiveCap: positiveCap,
            negativeCap: negativeCap,
            capCenter: rotation.act(localCenter),
            capRadius: capRadius,
            normal: n
        )
    }

    static func unitDisc(segments: Int = 48) -> SphereBisectHalfMesh {
        disc(center: .zero, radius: 1, segments: segments, outward: SIMD3(0, 1, 0), doubleSided: true)
    }

    // MARK: - Local +Y cut

    private static func shell(
        phi0: Float,
        phi1: Float,
        rings: Int,
        segments: Int,
        radius: Float
    ) -> SphereBisectHalfMesh {
        let ringCount = max(1, rings)
        let segCount = max(3, segments)
        var mesh = SphereBisectHalfMesh(positions: [], normals: [], indices: [])
        let stride = segCount + 1
        mesh.positions.reserveCapacity((ringCount + 1) * stride)
        mesh.normals.reserveCapacity((ringCount + 1) * stride)

        for ring in 0...ringCount {
            let t = Float(ring) / Float(ringCount)
            let phi = phi0 + (phi1 - phi0) * t
            let y = cos(phi) * radius
            let ringRadius = sin(phi) * radius
            for column in 0...segCount {
                let theta = Float(column) / Float(segCount) * 2 * Float.pi
                let position = SIMD3(ringRadius * cos(theta), y, ringRadius * sin(theta))
                mesh.positions.append(position)
                mesh.normals.append(unitOrUp(position))
            }
        }

        for ring in 0..<ringCount {
            for column in 0..<segCount {
                let i0 = UInt32(ring * stride + column)
                let i1 = i0 + 1
                let i2 = i0 + UInt32(stride)
                let i3 = i2 + 1
                // i0 → i1 walks +theta. That order faces outward (away from the origin).
                appendTriangle(i0, i1, i2, into: &mesh)
                appendTriangle(i1, i3, i2, into: &mesh)
            }
        }
        return mesh
    }

    private static func disc(
        center: SIMD3<Float>,
        radius: Float,
        segments: Int,
        outward: SIMD3<Float>,
        doubleSided: Bool = false
    ) -> SphereBisectHalfMesh {
        let segCount = max(3, segments)
        let normal = unitOrUp(outward)
        var mesh = SphereBisectHalfMesh(positions: [], normals: [], indices: [])
        mesh.positions.append(center)
        mesh.normals.append(normal)
        let tangent = tangentAround(normal)
        let bitangent = simd_cross(normal, tangent)
        for column in 0..<segCount {
            let theta = Float(column) / Float(segCount) * 2 * Float.pi
            let position = center + (cos(theta) * tangent + sin(theta) * bitangent) * radius
            mesh.positions.append(position)
            mesh.normals.append(normal)
        }
        for column in 0..<segCount {
            let i0 = UInt32(1 + column)
            let i1 = UInt32(1 + (column + 1) % segCount)
            // (center, i0, i1) faces `normal` because theta walks tangent → bitangent.
            appendTriangle(0, i0, i1, into: &mesh)
            if doubleSided {
                appendTriangle(0, i1, i0, into: &mesh)
            }
        }
        return mesh
    }

    private static func appendTriangle(
        _ a: UInt32,
        _ b: UInt32,
        _ c: UInt32,
        into mesh: inout SphereBisectHalfMesh
    ) {
        let pa = mesh.positions[Int(a)]
        let pb = mesh.positions[Int(b)]
        let pc = mesh.positions[Int(c)]
        if simd_length_squared(simd_cross(pb - pa, pc - pa)) < 1e-12 { return }
        mesh.indices.append(contentsOf: [a, b, c])
    }

    private static func rotate(_ mesh: SphereBisectHalfMesh, by rotation: simd_quatf) -> SphereBisectHalfMesh {
        SphereBisectHalfMesh(
            positions: mesh.positions.map { rotation.act($0) },
            normals: mesh.normals.map { rotation.act($0) },
            indices: mesh.indices
        )
    }

    static func quaternionAligningY(to normal: SIMD3<Float>) -> simd_quatf {
        let from = SIMD3<Float>(0, 1, 0)
        let dot = simd_dot(from, normal)
        if dot > 0.9999 { return simd_quatf(angle: 0, axis: from) }
        if dot < -0.9999 { return simd_quatf(angle: .pi, axis: SIMD3(1, 0, 0)) }
        return simd_quatf(from: from, to: normal)
    }

    private static func unitOrUp(_ value: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(value)
        return length > 1e-5 ? value / length : SIMD3(0, 1, 0)
    }

    private static func tangentAround(_ normal: SIMD3<Float>) -> SIMD3<Float> {
        let hint: SIMD3<Float> = abs(normal.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
        return simd_normalize(simd_cross(hint, normal))
    }
}
