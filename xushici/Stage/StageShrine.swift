//
//  StageShrine.swift
//  xushici
//
//  The night courtyard the dolls invade: paper screens, a vermilion gate,
//  lanterns, and idle paper watchers. Gameplay never lives in here.
//

import RealityKit
import UIKit

struct StageDrifter {
    var entity: Entity
    var base: SIMD3<Float>
    var phase: Float
}

struct StageWatcher {
    var entity: Entity
    var base: simd_quatf
    var phase: Float
}

struct StageShrineBuild {
    var root: Entity
    var drifters: [StageDrifter]
    var watchers: [StageWatcher]
}

enum StagePrimitive {
    static let box = MeshResource.generateBox(size: 1)
    static let sphere = MeshResource.generateSphere(radius: 1)
    static let cylinder = MeshResource.generateCylinder(height: 1, radius: 1)
}

enum StageShrineBuilder {
    static func build() -> StageShrineBuild {
        let root = Entity()
        root.name = "PaperShrine"

        root.addChild(disc(radius: 8.2, height: 0.08, y: -0.04, color: StagePalette.ground, name: "Ground"))
        root.addChild(disc(radius: 3.4, height: 0.015, y: 0.008, color: StagePalette.groundRim, name: "InnerCourt"))
        root.addChild(disc(radius: 1.15, height: 0.012, y: 0.02, color: StagePalette.ink, name: "InkCircle"))

        let sky = model(StagePrimitive.sphere, StagePalette.night, scale: SIMD3(-16, 16, 16), at: SIMD3(0, 1.2, 0), name: "NightSky")
        root.addChild(sky)

        let moon = model(StagePrimitive.sphere, StagePalette.moon, scale: SIMD3(repeating: 0.55), at: SIMD3(2.4, 6.4, -9.5), name: "Moon")
        root.addChild(moon)
        let moonHalo = model(StagePrimitive.sphere, StagePalette.moon, scale: SIMD3(repeating: 0.9), at: SIMD3(2.4, 6.4, -9.5), name: "MoonHalo")
        moonHalo.components.set(OpacityComponent(opacity: 0.18))
        root.addChild(moonHalo)

        addGate(to: root)
        addScreens(to: root)
        addLanterns(to: root)

        var drifters: [StageDrifter] = []
        var watchers: [StageWatcher] = []
        addScraps(to: root, drifters: &drifters)
        addWatchers(to: root, watchers: &watchers)
        root.addChild(makeAsh())

        return StageShrineBuild(root: root, drifters: drifters, watchers: watchers)
    }

    private static func addGate(to root: Entity) {
        let gate = Entity()
        gate.name = "Gate"
        gate.position = SIMD3(0, 0, -6.7)
        let pillarL = model(StagePrimitive.box, StagePalette.vermilion, scale: SIMD3(0.16, 2.35, 0.16), at: SIMD3(-0.95, 1.18, 0), name: "PillarL")
        let pillarR = model(StagePrimitive.box, StagePalette.vermilion, scale: SIMD3(0.16, 2.35, 0.16), at: SIMD3(0.95, 1.18, 0), name: "PillarR")
        let beam = model(StagePrimitive.box, StagePalette.vermilion, scale: SIMD3(2.3, 0.14, 0.16), at: SIMD3(0, 2.42, 0), name: "Beam")
        let lintel = model(StagePrimitive.box, StagePalette.seal, scale: SIMD3(1.7, 0.08, 0.12), at: SIMD3(0, 2.12, 0), name: "Lintel")
        gate.addChild(pillarL)
        gate.addChild(pillarR)
        gate.addChild(beam)
        gate.addChild(lintel)
        root.addChild(gate)
    }

    private static func addScreens(to root: Entity) {
        for index in 0..<8 {
            let angle = Float(index) / 8 * Float.pi * 2 + 0.2
            let radius: Float = 7.15
            let pivot = Entity()
            pivot.name = "Screen\(index)"
            pivot.position = SIMD3(sin(angle) * radius, 0, cos(angle) * radius)
            let inward = -StageMath.horizontal(pivot.position)
            pivot.orientation = StageMath.lookRotation(inward)
            let board = model(StagePrimitive.box, StagePalette.paper, scale: SIMD3(1.28, 1.72, 0.035), at: SIMD3(0, 0.9, 0), name: "Board")
            let seal = model(StagePrimitive.box, StagePalette.seal, scale: SIMD3(0.16, 0.16, 0.02), at: SIMD3(0, 0.95, 0.03), name: "ScreenSeal")
            let stripe = model(StagePrimitive.box, StagePalette.ink, scale: SIMD3(0.9, 0.015, 0.012), at: SIMD3(0, 0.42, 0.024), name: "Stripe")
            pivot.addChild(board)
            pivot.addChild(seal)
            pivot.addChild(stripe)
            root.addChild(pivot)
        }
    }

    private static func addLanterns(to root: Entity) {
        for index in 0..<4 {
            let angle = Float(index) / 4 * Float.pi * 2 + 0.4
            let radius: Float = 2.55
            let pivot = Entity()
            pivot.position = SIMD3(sin(angle) * radius, 0, cos(angle) * radius)
            let cord = model(StagePrimitive.box, StagePalette.ink, scale: SIMD3(0.012, 0.7, 0.012), at: SIMD3(0, 2.55, 0), name: "Cord")
            let lamp = model(StagePrimitive.sphere, StagePalette.lantern, scale: SIMD3(repeating: 0.16), at: SIMD3(0, 2.08, 0), name: "Lamp")
            let glow = model(StagePrimitive.sphere, StagePalette.lantern, scale: SIMD3(repeating: 0.28), at: SIMD3(0, 2.08, 0), name: "Glow")
            glow.components.set(OpacityComponent(opacity: 0.28))
            let cap = model(StagePrimitive.box, StagePalette.vermilion, scale: SIMD3(0.1, 0.04, 0.1), at: SIMD3(0, 2.24, 0), name: "Cap")
            pivot.addChild(cord)
            pivot.addChild(lamp)
            pivot.addChild(glow)
            pivot.addChild(cap)
            root.addChild(pivot)
        }
    }

    private static func addScraps(to root: Entity, drifters: inout [StageDrifter]) {
        let spots: [SIMD3<Float>] = [
            SIMD3(-1.4, 1.3, -2.2), SIMD3(1.6, 1.55, -1.4), SIMD3(-2.2, 1.1, 0.4),
            SIMD3(2.4, 1.7, 0.8), SIMD3(0.4, 1.9, -3.1), SIMD3(-0.8, 1.25, 1.6),
            SIMD3(3.1, 1.4, -2.6), SIMD3(-3.2, 1.6, -1.1), SIMD3(0.2, 2.1, 2.2),
            SIMD3(-1.8, 1.8, -3.4), SIMD3(1.1, 1.15, 2.8), SIMD3(-2.6, 2.0, 2.1)
        ]
        for (index, spot) in spots.enumerated() {
            let scrap = model(
                StagePrimitive.box,
                index.isMultiple(of: 3) ? StagePalette.seal : StagePalette.paper,
                scale: SIMD3(0.11, 0.16, 0.006),
                at: spot,
                name: "Scrap\(index)"
            )
            root.addChild(scrap)
            drifters.append(StageDrifter(entity: scrap, base: spot, phase: Float(index) * 0.7))
        }
    }

    private static func addWatchers(to root: Entity, watchers: inout [StageWatcher]) {
        let angles: [Float] = [-0.4, 0.55, 1.7, 2.6, 4.2]
        for (index, angle) in angles.enumerated() {
            let radius: Float = 7.7
            let watcher = model(
                StagePrimitive.box,
                StagePalette.ink,
                scale: SIMD3(0.42, 1.15, 0.02),
                at: SIMD3(sin(angle) * radius, 0.7, cos(angle) * radius),
                name: "Watcher\(index)"
            )
            watcher.orientation = StageMath.lookRotation(-StageMath.horizontal(watcher.position))
            watcher.components.set(OpacityComponent(opacity: 0.55))
            root.addChild(watcher)
            watchers.append(StageWatcher(entity: watcher, base: watcher.orientation, phase: Float(index)))
        }
    }

    private static func makeAsh() -> Entity {
        let entity = Entity()
        entity.name = "PaperAsh"
        entity.position = SIMD3(0, 1.5, 0)
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .box
        emitter.emitterShapeSize = SIMD3(7.5, 1.8, 7.5)
        emitter.birthLocation = .volume
        emitter.speed = 0.035
        emitter.speedVariation = 0.02
        emitter.mainEmitter.birthRate = 7
        emitter.mainEmitter.lifeSpan = 7
        emitter.mainEmitter.lifeSpanVariation = 1.5
        emitter.mainEmitter.size = 0.016
        emitter.mainEmitter.sizeVariation = 0.008
        emitter.mainEmitter.spreadingAngle = .pi
        emitter.mainEmitter.color = .constant(.single(StagePalette.paper))
        emitter.isEmitting = true
        entity.components.set(emitter)
        return entity
    }

    private static func disc(radius: Float, height: Float, y: Float, color: UIColor, name: String) -> ModelEntity {
        model(StagePrimitive.cylinder, color, scale: SIMD3(radius, height, radius), at: SIMD3(0, y, 0), name: name)
    }

    @discardableResult
    private static func model(
        _ mesh: MeshResource,
        _ color: UIColor,
        scale: SIMD3<Float>,
        at position: SIMD3<Float>,
        name: String
    ) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
        entity.scale = scale
        entity.position = position
        entity.name = name
        return entity
    }
}

enum StageDollFactory {
    static func makeTemplate(hurt: Bool) -> Entity {
        let data = hurt ? PaperCutoutMesh.missingLeftArm() : PaperCutoutMesh.intact()
        var descriptor = MeshDescriptor(name: hurt ? "PaperDollHurt" : "PaperDoll")
        descriptor.positions = MeshBuffer(data.positions)
        descriptor.normals = MeshBuffer(data.normals)
        descriptor.primitives = .triangles(data.indices)
        descriptor.materials = .perFace(data.materials)
        let resource = (try? MeshResource.generate(from: [descriptor])) ?? .generateBox(size: 0.2)
        let model = ModelEntity(mesh: resource, materials: materials)
        model.name = hurt ? "PaperDollHurt" : "PaperDoll"
        return model
    }

    static var materials: [any Material] {
        [
            unlit(0.906, 0.863, 0.784),
            unlit(0.796, 0.749, 0.651),
            unlit(0.141, 0.157, 0.200),
            unlit(0.761, 0.231, 0.196),
            unlit(0.953, 0.918, 0.831)
        ]
    }

    private static func unlit(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> UnlitMaterial {
        UnlitMaterial(color: UIColor(red: red, green: green, blue: blue, alpha: 1))
    }
}
