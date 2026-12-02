//
//  EnemyMeshPreviewEffect.swift
//  xushici
//
//  Stands the thick paper cutout (intact and missing its left arm)
//  and three arrow shards in front of the player.
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class EnemyMeshPreviewEffect {
    private var root: Entity?

    func build(into content: RealityViewContent) {
        teardown()
        let root = Entity()
        root.name = "EnemyMeshPreview"

        let paper = Self.unlit(0.906, 0.863, 0.784)
        let edge = Self.unlit(0.796, 0.749, 0.651)
        let ink = Self.unlit(0.141, 0.157, 0.200)
        let seal = Self.unlit(0.761, 0.231, 0.196)
        let plaster = Self.unlit(0.953, 0.918, 0.831)
        let cutoutMaterials: [UnlitMaterial] = [paper, edge, ink, seal, plaster]

        let intact = model(PaperCutoutMesh.intact(), materials: cutoutMaterials, name: "PaperCutoutIntact")
        intact.position = SIMD3(-0.48, 0, -1.9)
        root.addChild(intact)

        let hurt = model(PaperCutoutMesh.missingLeftArm(), materials: cutoutMaterials, name: "PaperCutoutHurt")
        hurt.position = SIMD3(0.48, 0, -1.9)
        root.addChild(hurt)

        let light = Self.unlit(0.773, 0.843, 0.894)
        let dark = Self.unlit(0.498, 0.592, 0.659)
        let core = Self.unlit(0.969, 0.984, 1)
        let shardMaterials: [UnlitMaterial] = [light, dark, core]

        let center = model(ArrowShardMesh.make(), materials: shardMaterials, name: "ArrowShardFront")
        center.position = SIMD3(0, 1.05, -1.25)
        root.addChild(center)

        let left = model(ArrowShardMesh.make(), materials: shardMaterials, name: "ArrowShardLeft")
        left.position = SIMD3(-0.95, 1.02, -1.55)
        left.orientation = simd_quatf(angle: 0.7, axis: [0, 1, 0])
        root.addChild(left)

        let right = model(ArrowShardMesh.make(), materials: shardMaterials, name: "ArrowShardSide")
        right.position = SIMD3(0.95, 1.02, -1.55)
        right.orientation = simd_quatf(angle: -1.15, axis: [0, 1, 0])
        root.addChild(right)

        content.add(root)
        self.root = root
    }

    func teardown() {
        root?.removeFromParent()
        root = nil
    }

    private func model(_ data: EnemyMeshData, materials: [UnlitMaterial], name: String) -> Entity {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffer(data.positions)
        descriptor.normals = MeshBuffer(data.normals)
        descriptor.primitives = .triangles(data.indices)
        descriptor.materials = .perFace(data.materials)
        let resource = (try? MeshResource.generate(from: [descriptor])) ?? MeshResource.generateBox(size: 0.05)
        let entity = ModelEntity(mesh: resource, materials: materials)
        entity.name = name
        return entity
    }

    private static func unlit(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> UnlitMaterial {
        UnlitMaterial(color: UIColor(red: red, green: green, blue: blue, alpha: 1))
    }
}
