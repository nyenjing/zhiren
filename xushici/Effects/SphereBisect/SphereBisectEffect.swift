//
//  SphereBisectEffect.swift
//  xushici
//
//  Solid sphere sliced into two closed pieces. The cut plane cycles through
//  horizontal, vertical, depth, diagonal, and offset angles.
//
//  Spec
//  ----
//  Trigger: EffectID.sphereBisect open (auto cycle)
//  Owner: SphereBisectEffect
//  Duration: one cut cycle, then the next plane
//  Meaning: an object, not a slash — the sphere becomes two solid parts
//  Stages: Telegraph = seam ring; Contact = halves part; Lingering = open hold
//  Silhouette: one sphere, then two chunks with a light cut face
//  Color: glazed body > plaster section > brief white seam
//  Cap: 2 halves + 1 seam disc; meshes reused across frames
//  Cleanup: teardown removes the root; a second teardown is a no-op
//  Reduced motion: no hinge, short travel, same two-part read
//

import os
import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class SphereBisectEffect {
    private struct BakedCut {
        var title: String
        var normal: SIMD3<Float>
        var capCenter: SIMD3<Float>
        var capRadius: Float
        var positiveShell: MeshResource
        var negativeShell: MeshResource
        var positiveCap: MeshResource
        var negativeCap: MeshResource
    }

    private static let log = Logger(subsystem: "match.xushici", category: "SphereBisect")

    private var config: SphereBisectConfig
    private var root: Entity?
    private var positivePivot: Entity?
    private var negativePivot: Entity?
    private var positiveRoot: Entity?
    private var negativeRoot: Entity?
    private var positiveShell: ModelEntity?
    private var negativeShell: ModelEntity?
    private var positiveCap: ModelEntity?
    private var negativeCap: ModelEntity?
    private var seam: ModelEntity?
    private var cuts: [BakedCut] = []

    private var isBuilt = false
    private var elapsed: Float = 0
    private var cutIndex = 0
    private var appliedCut = -1

    init(config: SphereBisectConfig) {
        var cfg = config.clamped()
        if UIAccessibility.isReduceMotionEnabled {
            cfg.reducedMotion = true
            cfg = cfg.clamped()
        }
        self.config = cfg
    }

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config
        guard let baked = bake(cfg), !baked.isEmpty else {
            Self.log.error("Sphere bisect mesh bake failed")
            return
        }
        cuts = baked

        let root = Entity()
        root.name = "SphereBisectRoot"
        root.position = cfg.worldPosition

        let key = Entity()
        key.name = "SphereBisectKeyLight"
        key.position = SIMD3(0.22, 0.28, 0.36)
        var keyLight = PointLightComponent()
        keyLight.color = UIColor(red: 1.0, green: 0.96, blue: 0.90, alpha: 1)
        keyLight.intensity = 2800
        keyLight.attenuationRadius = 2.4
        key.components.set(keyLight)

        let fill = Entity()
        fill.name = "SphereBisectFillLight"
        fill.position = SIMD3(-0.28, 0.05, 0.22)
        var fillLight = PointLightComponent()
        fillLight.color = UIColor(red: 0.72, green: 0.84, blue: 1.0, alpha: 1)
        fillLight.intensity = 900
        fillLight.attenuationRadius = 2.2
        fill.components.set(fillLight)

        let positiveRoot = Entity()
        positiveRoot.name = "SphereBisectPositive"
        let negativeRoot = Entity()
        negativeRoot.name = "SphereBisectNegative"
        let positivePivot = Entity()
        positivePivot.name = "SphereBisectPositivePivot"
        let negativePivot = Entity()
        negativePivot.name = "SphereBisectNegativePivot"

        let shellMaterial = Self.shellMaterial()
        let capMaterial = Self.capMaterial()
        let positiveShell = ModelEntity(mesh: baked[0].positiveShell, materials: [shellMaterial])
        let negativeShell = ModelEntity(mesh: baked[0].negativeShell, materials: [shellMaterial])
        let positiveCap = ModelEntity(mesh: baked[0].positiveCap, materials: [capMaterial])
        let negativeCap = ModelEntity(mesh: baked[0].negativeCap, materials: [capMaterial])
        positiveShell.name = "SphereBisectPositiveShell"
        negativeShell.name = "SphereBisectNegativeShell"
        positiveCap.name = "SphereBisectPositiveCap"
        negativeCap.name = "SphereBisectNegativeCap"

        let seam = ModelEntity(mesh: Self.meshResource(SphereBisectGeometry.unitDisc()), materials: [Self.seamMaterial()])
        seam.name = "SphereBisectSeam"
        seam.components.set(OpacityComponent(opacity: 0))

        positivePivot.addChild(positiveShell)
        positivePivot.addChild(positiveCap)
        negativePivot.addChild(negativeShell)
        negativePivot.addChild(negativeCap)
        positiveRoot.addChild(positivePivot)
        negativeRoot.addChild(negativePivot)
        root.addChild(positiveRoot)
        root.addChild(negativeRoot)
        root.addChild(seam)
        root.addChild(key)
        root.addChild(fill)
        content.add(root)

        self.root = root
        self.positiveRoot = positiveRoot
        self.negativeRoot = negativeRoot
        self.positivePivot = positivePivot
        self.negativePivot = negativePivot
        self.positiveShell = positiveShell
        self.negativeShell = negativeShell
        self.positiveCap = positiveCap
        self.negativeCap = negativeCap
        self.seam = seam
        isBuilt = true
        elapsed = 0
        cutIndex = 0
        appliedCut = -1
        applyCut(0)
        apply(pose: SphereBisectMath.pose(localTime: 0, durations: cfg.durations))
    }

    func teardown() {
        root?.removeFromParent()
        root = nil
        positiveRoot = nil
        negativeRoot = nil
        positivePivot = nil
        negativePivot = nil
        positiveShell = nil
        negativeShell = nil
        positiveCap = nil
        negativeCap = nil
        seam = nil
        cuts = []
        isBuilt = false
        elapsed = 0
        cutIndex = 0
        appliedCut = -1
    }

    func tick(deltaTime: Float) {
        guard isBuilt, !cuts.isEmpty else { return }
        let dt = min(max(deltaTime, 0), 0.05)
        let durations = config.durations
        let cycle = max(durations.cycle, 0.001)
        elapsed += dt
        if elapsed >= cycle {
            let steps = Int(elapsed / cycle)
            elapsed -= Float(steps) * cycle
            cutIndex = (cutIndex + steps) % cuts.count
        }
        if cutIndex != appliedCut {
            applyCut(cutIndex)
        }
        let pose = SphereBisectMath.pose(localTime: elapsed, durations: durations)
        apply(pose: pose)
    }

    // MARK: - Pose

    private func applyCut(_ index: Int) {
        guard cuts.indices.contains(index) else { return }
        let cut = cuts[index]
        assign(cut.positiveShell, to: positiveShell)
        assign(cut.negativeShell, to: negativeShell)
        assign(cut.positiveCap, to: positiveCap)
        assign(cut.negativeCap, to: negativeCap)
        positivePivot?.position = cut.capCenter
        negativePivot?.position = cut.capCenter
        positiveShell?.position = -cut.capCenter
        negativeShell?.position = -cut.capCenter
        positiveCap?.position = -cut.capCenter
        negativeCap?.position = -cut.capCenter
        seam?.position = cut.capCenter
        seam?.orientation = SphereBisectGeometry.quaternionAligningY(to: cut.normal)
        seam?.scale = SIMD3(repeating: max(cut.capRadius * 1.035, 0.001))
        appliedCut = index
    }

    private func assign(_ mesh: MeshResource, to entity: ModelEntity?) {
        guard var model = entity?.model else { return }
        model.mesh = mesh
        entity?.model = model
    }

    private func apply(pose: SphereBisectPose) {
        guard cuts.indices.contains(cutIndex),
              let positiveRoot, let negativeRoot,
              let positivePivot, let negativePivot else { return }
        let cut = cuts[cutIndex]
        let layout = SphereBisectMath.layout(
            pose: pose,
            normal: cut.normal,
            separationDistance: config.separationDistance,
            maxOpenAngle: config.maxOpenAngle
        )
        positiveRoot.position = layout.positivePosition
        negativeRoot.position = layout.negativePosition
        let hinge = layout.hingeAxis
        positivePivot.orientation = simd_quatf(angle: layout.positiveAngle, axis: hinge)
        negativePivot.orientation = simd_quatf(angle: layout.negativeAngle, axis: hinge)
        positiveCap?.isEnabled = layout.capsVisible
        negativeCap?.isEnabled = layout.capsVisible
        seam?.components.set(OpacityComponent(opacity: layout.seamOpacity))
    }

    // MARK: - Resources

    private func bake(_ config: SphereBisectConfig) -> [BakedCut]? {
        var baked: [BakedCut] = []
        baked.reserveCapacity(config.cuts.count)
        for cut in config.cuts {
            let pair = SphereBisectGeometry.makePair(
                radius: config.radius,
                normal: cut.normal,
                offset: cut.offset
            )
            guard !pair.positiveShell.isEmpty, !pair.negativeShell.isEmpty else { return nil }
            baked.append(BakedCut(
                title: cut.title,
                normal: pair.normal,
                capCenter: pair.capCenter,
                capRadius: pair.capRadius,
                positiveShell: Self.meshResource(pair.positiveShell),
                negativeShell: Self.meshResource(pair.negativeShell),
                positiveCap: Self.meshResource(pair.positiveCap),
                negativeCap: Self.meshResource(pair.negativeCap)
            ))
        }
        return baked
    }

    private static func meshResource(_ mesh: SphereBisectHalfMesh) -> MeshResource {
        var descriptor = MeshDescriptor(name: "SphereBisect")
        descriptor.positions = MeshBuffers.Positions(mesh.positions)
        descriptor.normals = MeshBuffers.Normals(mesh.normals)
        descriptor.primitives = .triangles(mesh.indices)
        if let resource = try? MeshResource.generate(from: [descriptor]) {
            return resource
        }
        return .generateSphere(radius: 0.01)
    }

    private static func shellMaterial() -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(red: 0.08, green: 0.55, blue: 0.62, alpha: 1))
        material.roughness = .init(floatLiteral: 0.38)
        material.metallic = .init(floatLiteral: 0.04)
        material.specular = .init(floatLiteral: 0.35)
        return material
    }

    private static func capMaterial() -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(red: 0.96, green: 0.91, blue: 0.78, alpha: 1))
        material.roughness = .init(floatLiteral: 0.55)
        material.metallic = .init(floatLiteral: 0)
        return material
    }

    private static func seamMaterial() -> UnlitMaterial {
        var material = UnlitMaterial(color: UIColor(white: 1, alpha: 1))
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        return material
    }
}
