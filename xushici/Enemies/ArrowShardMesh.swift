//
//  ArrowShardMesh.swift
//  xushici
//
//  One wedge. The broad face points toward +Z (the player), and the
//  volume tapers away from the player so the side reads as a spike.
//  The white core is a thin diamond raised off that face.
//

import simd

enum ArrowShardMesh {
    static let light: UInt32 = 0
    static let dark: UInt32 = 1
    static let core: UInt32 = 2

    static func make() -> EnemyMeshData {
        let front: [SIMD3<Float>] = [
            SIMD3(0, -0.16, 0.10),
            SIMD3(0.15, -0.02, 0.10),
            SIMD3(0.09, 0.18, 0.10),
            SIMD3(-0.09, 0.18, 0.10),
            SIMD3(-0.15, -0.02, 0.10)
        ]
        let back = front.map { point -> SIMD3<Float> in
            let center = SIMD2<Float>(0, 0.02)
            let scaled = center + (SIMD2(point.x, point.y) - center) * 0.62
            return SIMD3(scaled.x, scaled.y, -0.12)
        }

        var mesh = EnemyMeshData()
        addFan(front, material: light, into: &mesh)
        addFan(back.reversed(), material: dark, into: &mesh)

        let lightEdges: Set<Int> = [1, 2, 3]
        for index in 0..<front.count {
            let next = (index + 1) % front.count
            let material = lightEdges.contains(index) ? light : dark
            mesh.addTriangle(front[index], back[index], back[next], material: material)
            mesh.addTriangle(front[index], back[next], front[next], material: material)
        }

        addCore(into: &mesh)
        return mesh
    }

    private static func addFan(_ ring: [SIMD3<Float>], material: UInt32, into mesh: inout EnemyMeshData) {
        guard ring.count >= 3 else { return }
        for index in 1..<(ring.count - 1) {
            mesh.addTriangle(ring[0], ring[index], ring[index + 1], material: material)
        }
    }

    private static func addCore(into mesh: inout EnemyMeshData) {
        let front: [SIMD3<Float>] = [
            SIMD3(0, 0.07, 0.118),
            SIMD3(0.055, 0, 0.118),
            SIMD3(0, -0.07, 0.118),
            SIMD3(-0.055, 0, 0.118)
        ]
        let back = front.map { SIMD3($0.x, $0.y, 0.108) }
        addFan(front, material: core, into: &mesh)
        addFan(back.reversed(), material: core, into: &mesh)
        for index in 0..<front.count {
            let next = (index + 1) % front.count
            mesh.addTriangle(front[index], back[index], back[next], material: core)
            mesh.addTriangle(front[index], back[next], front[next], material: core)
        }
    }
}
