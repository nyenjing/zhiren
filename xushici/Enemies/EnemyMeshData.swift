//
//  EnemyMeshData.swift
//  xushici
//
//  Flat-shaded triangle soup shared by the enemy meshes.
//  One material index per triangle. RealityKit reads that as per-face materials.
//

import simd

struct EnemyMeshData: Equatable, Sendable {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []
    var materials: [UInt32] = []

    var triangleCount: Int { materials.count }

    mutating func addTriangle(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        material: UInt32
    ) {
        let cross = simd_cross(b - a, c - a)
        let length = simd_length(cross)
        guard length > 1e-8 else { return }
        let normal = cross / length
        let base = UInt32(positions.count)
        positions.append(contentsOf: [a, b, c])
        normals.append(contentsOf: [normal, normal, normal])
        indices.append(contentsOf: [base, base + 1, base + 2])
        materials.append(material)
    }
}

enum Polygon2D {
    /// Ear-clips a simple CCW polygon. Returns index triples into `polygon`.
    static func triangulate(_ polygon: [SIMD2<Float>]) -> [SIMD3<Int>] {
        guard polygon.count >= 3 else { return [] }
        var remaining = Array(polygon.indices)
        var triangles: [SIMD3<Int>] = []
        var guardCount = polygon.count * polygon.count

        while remaining.count > 3 && guardCount > 0 {
            guardCount -= 1
            var clipped = false
            for index in 0..<remaining.count {
                let previous = remaining[(index + remaining.count - 1) % remaining.count]
                let current = remaining[index]
                let next = remaining[(index + 1) % remaining.count]
                let a = polygon[previous]
                let b = polygon[current]
                let c = polygon[next]
                let turn = cross(b - a, c - b)
                if turn <= 1e-6 { continue }
                let blocks = remaining.contains { candidate in
                    candidate != previous && candidate != current && candidate != next
                        && contains(polygon[candidate], a, b, c)
                }
                if blocks { continue }
                triangles.append(SIMD3(previous, current, next))
                remaining.remove(at: index)
                clipped = true
                break
            }
            if !clipped { break }
        }

        if remaining.count == 3 {
            triangles.append(SIMD3(remaining[0], remaining[1], remaining[2]))
        }
        return triangles
    }

    private static func contains(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool {
        let ab = cross(b - a, p - a)
        let bc = cross(c - b, p - b)
        let ca = cross(a - c, p - c)
        let eps: Float = 1e-5
        return ab > eps && bc > eps && ca > eps
    }

    private static func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float {
        u.x * v.y - u.y * v.x
    }
}
