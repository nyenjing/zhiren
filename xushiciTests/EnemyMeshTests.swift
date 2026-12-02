//
//  EnemyMeshTests.swift
//  xushiciTests
//

import Testing
import simd
@testable import xushici

struct EnemyMeshTests {
    @Test func paperCutoutIsAStandingExtrusion() {
        let mesh = PaperCutoutMesh.intact()
        let ys = mesh.positions.map(\.y)
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 0
        #expect(abs(minY) < 0.02)
        #expect(abs(maxY - PaperCutoutMesh.height) < 0.03)
        #expect(mesh.positions.contains { $0.x < -0.30 })
        #expect(mesh.positions.contains { abs($0.z - PaperCutoutMesh.thickness * 0.5) < 0.001 })
        #expect(mesh.positions.contains { abs($0.z + PaperCutoutMesh.thickness * 0.5) < 0.001 })
        #expect(mesh.materials.contains(PaperCutoutMesh.paper))
        #expect(mesh.materials.contains(PaperCutoutMesh.ink))
        #expect(mesh.materials.contains(PaperCutoutMesh.seal))
        #expect(!mesh.materials.contains(PaperCutoutMesh.plaster))
        #expect(mesh.triangleCount > 40)
        #expect(mesh.triangleCount < 400)
        #expect(capsFaceTheViewer(mesh, material: PaperCutoutMesh.paper))
    }

    @Test func missingLeftArmReplacesTheArmWithAPlasterEdge() {
        let hurt = PaperCutoutMesh.missingLeftArm()
        #expect(hurt.positions.allSatisfy { $0.x > -0.26 })
        #expect(hurt.materials.contains(PaperCutoutMesh.plaster))
        let plasterCount = hurt.materials.filter { $0 == PaperCutoutMesh.plaster }.count
        #expect(plasterCount == 2)
        #expect(hurt.normals.enumerated().contains { index, normal in
            hurt.materials[index / 3] == PaperCutoutMesh.plaster && normal.x < -0.5
        })
    }

    @Test func arrowShardPointsAtTheViewerAndTapersBack() {
        let mesh = ArrowShardMesh.make()
        let front = mesh.positions.filter { $0.z > 0.09 && abs($0.x) > 0.08 }
        let back = mesh.positions.filter { $0.z < -0.1 }
        let frontWidth = (front.map(\.x).max() ?? 0) - (front.map(\.x).min() ?? 0)
        let backWidth = (back.map(\.x).max() ?? 0) - (back.map(\.x).min() ?? 0)
        #expect(frontWidth > 0.28)
        #expect(backWidth < frontWidth * 0.75)
        #expect(mesh.materials.contains(ArrowShardMesh.light))
        #expect(mesh.materials.contains(ArrowShardMesh.dark))
        #expect(mesh.materials.contains(ArrowShardMesh.core))
        #expect(mesh.triangleCount < 80)
        let frontLight = zip(mesh.materials, mesh.normals).contains { material, normal in
            material == ArrowShardMesh.light && normal.z > 0.9
        }
        #expect(frontLight)
    }
}

private func capsFaceTheViewer(_ mesh: EnemyMeshData, material: UInt32) -> Bool {
    var sawFront = false
    var sawBack = false
    for triangle in 0..<mesh.triangleCount where mesh.materials[triangle] == material {
        let normal = mesh.normals[triangle * 3]
        let z = mesh.positions[Int(mesh.indices[triangle * 3])].z
        if normal.z > 0.9 && z > 0 { sawFront = true }
        if normal.z < -0.9 && z < 0 { sawBack = true }
    }
    return sawFront && sawBack
}
