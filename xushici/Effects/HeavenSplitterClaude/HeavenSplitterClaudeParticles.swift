//
//  HeavenSplitterClaudeParticles.swift
//  xushici
//
//  一剑开天 · Claude 制作 — SlashSparks, RiftParticles (native RealityKit emitters)
//  and pooled 3D space debris (CPU kinematics, fixed pool).
//  Made by Claude.
//

import RealityKit
import UIKit
import simd

@MainActor
final class HSCParticlesEffect {

    private struct Shard {
        let entity: ModelEntity
        var position: SIMD3<Float> = .zero
        var velocity: SIMD3<Float> = .zero
        var spinAxis: SIMD3<Float> = SIMD3(0, 1, 0)
        var spinSpeed: Float = 0
        var angle: Float = 0
        var size: Float = 0.05
        var age: Float = 0
        var life: Float = 1
        var delay: Float = 0
        var alive = false
    }

    private var sparks: Entity?
    private var motes: Entity?
    private var shards: [Shard] = []
    private var rng = HSCRandom(seed: 7)

    func assemble(into stage: Entity, cfg: HeavenSplitterClaudeConfig) async throws {
        let span = cfg.slashSpan

        let sparks = Entity()
        sparks.name = "HSCSlashSparks"
        sparks.position = SIMD3(0, 0, 0.04)
        sparks.components.set(Self.makeSparkEmitter(span: span, count: cfg.sparkCount))
        stage.addChild(sparks)
        self.sparks = sparks

        let motes = Entity()
        motes.name = "HSCRiftMotes"
        motes.position = SIMD3(0, 0, 0.02)
        motes.components.set(Self.makeMoteEmitter(span: span, height: cfg.riftMaxHeight, rate: cfg.riftMoteRate))
        stage.addChild(motes)
        self.motes = motes

        let material = try await HSCMaterials.shard()
        let meshes = try (0..<3).map { try HSCGeometry.makeShard(seed: UInt64(101 + $0 * 37)) }
        shards = (0..<cfg.debrisCount).map { i in
            let e = ModelEntity(mesh: meshes[i % meshes.count], materials: [material])
            e.name = "HSCShard\(i)"
            e.isEnabled = false
            stage.addChild(e)
            return Shard(entity: e)
        }
    }

    // MARK: - Events

    func burstSparks() {
        guard let sparks, var emitter = sparks.components[ParticleEmitterComponent.self] else { return }
        emitter.burst()
        sparks.components.set(emitter)
    }

    func setMotesEmitting(_ on: Bool) {
        guard let motes, var emitter = motes.components[ParticleEmitterComponent.self] else { return }
        emitter.isEmitting = on
        motes.components.set(emitter)
    }

    /// Fires every pooled shard out of the open rift; never allocates.
    func burstDebris(rift: HSCRiftSurface?, height: Float, cfg: HeavenSplitterClaudeConfig) {
        let span = cfg.slashSpan * 0.94
        for i in shards.indices {
            let u = rng.range(0.18, 0.82)
            let fallback = cfg.riftMaxHeight * 0.4
            let lip: (upper: Float, lower: Float) = rift?.lipHeights(atU: u, spread: 1, height: max(height, 0.8))
                ?? (upper: fallback, lower: fallback)
            let y = rng.range(-lip.lower, lip.upper) * 0.6
            let z = HSCGeometry.arcZ(u: u, sag: cfg.arcSag) - rng.range(0.1, 0.5)

            var dir = SIMD3<Float>(rng.signed() * 0.8, rng.signed(), rng.range(0.35, 1.0))
            dir = simd_normalize(dir)
            shards[i].position = SIMD3((u - 0.5) * span, y, z)
            shards[i].velocity = dir * rng.range(1, 3)
            shards[i].spinAxis = simd_normalize(SIMD3(rng.signed(), rng.signed(), rng.signed()) + SIMD3(0, 0.01, 0))
            shards[i].spinSpeed = rng.range(3, 9)
            shards[i].angle = rng.range(0, .pi * 2)
            shards[i].size = rng.range(0.03, 0.12)
            shards[i].life = rng.range(0.8, 1.5)
            shards[i].delay = rng.range(0, 0.12)
            shards[i].age = 0
            shards[i].alive = true
        }
    }

    // MARK: - Per frame

    func update(dt: Float) {
        for i in shards.indices where shards[i].alive {
            var s = shards[i]
            if s.delay > 0 {
                s.delay -= dt
                shards[i] = s
                continue
            }
            s.age += dt
            if s.age >= s.life {
                s.alive = false
                s.entity.isEnabled = false
                shards[i] = s
                continue
            }
            s.velocity *= max(0, 1 - 1.2 * dt)
            s.velocity.y -= 0.6 * dt
            s.position += s.velocity * dt
            s.angle += s.spinSpeed * dt

            let n = s.age / s.life
            let grow = HSCTimeline.smooth(HSCTimeline.ramp(n, 0, 0.12))
            let shrink = 1 - HSCTimeline.smooth(HSCTimeline.ramp(n, 0.6, 1))
            s.entity.isEnabled = true
            s.entity.position = s.position
            s.entity.orientation = simd_quatf(angle: s.angle, axis: s.spinAxis)
            s.entity.scale = SIMD3(repeating: max(0.0001, s.size * grow * shrink))
            shards[i] = s
        }
    }

    func reset() {
        setMotesEmitting(false)
        for i in shards.indices {
            shards[i].alive = false
            shards[i].entity.isEnabled = false
        }
    }

    func teardown() {
        sparks?.removeFromParent()
        motes?.removeFromParent()
        for s in shards { s.entity.removeFromParent() }
        sparks = nil
        motes = nil
        shards = []
    }

    // MARK: - Emitters

    private static func makeSparkEmitter(span: Float, count: Int) -> ParticleEmitterComponent {
        var e = ParticleEmitterComponent()
        e.emitterShape = .box
        e.emitterShapeSize = SIMD3(span * 0.9, 0.04, 0.04)
        e.birthLocation = .surface
        e.birthDirection = .normal
        e.speed = 5.5
        e.speedVariation = 2.5
        e.burstCount = count
        e.burstCountVariation = count / 8
        // birthRate 0 keeps the stream silent; `burst()` still needs an emitting component.
        e.isEmitting = true
        e.mainEmitter.birthRate = 0
        e.mainEmitter.lifeSpan = 0.6
        e.mainEmitter.lifeSpanVariation = 0.2
        e.mainEmitter.size = 0.025
        e.mainEmitter.sizeVariation = 0.015
        e.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.3
        e.mainEmitter.spreadingAngle = 0.7
        e.mainEmitter.dampingFactor = 2.0
        e.mainEmitter.acceleration = SIMD3(0, -1.5, 0)
        e.mainEmitter.stretchFactor = 6
        e.mainEmitter.opacityCurve = .linearFadeOut
        e.mainEmitter.blendMode = .additive
        e.mainEmitter.isLightingEnabled = false
        e.mainEmitter.color = .evolving(
            start: .single(UIColor(red: 1, green: 0.78, blue: 0.62, alpha: 1)),
            end: .single(UIColor(red: 0.85, green: 0.06, blue: 0.02, alpha: 0.9))
        )
        return e
    }

    private static func makeMoteEmitter(span: Float, height: Float, rate: Float) -> ParticleEmitterComponent {
        var e = ParticleEmitterComponent()
        e.emitterShape = .box
        e.emitterShapeSize = SIMD3(span * 0.7, height * 0.9, 0.15)
        e.birthLocation = .volume
        e.birthDirection = .world
        e.emissionDirection = SIMD3(0, 1, 0)
        e.speed = 0.2
        e.speedVariation = 0.15
        e.isEmitting = false
        e.mainEmitter.birthRate = rate
        e.mainEmitter.lifeSpan = 1.15
        e.mainEmitter.lifeSpanVariation = 0.35
        e.mainEmitter.size = 0.022
        e.mainEmitter.sizeVariation = 0.01
        e.mainEmitter.spreadingAngle = .pi
        e.mainEmitter.noiseStrength = 0.35
        e.mainEmitter.noiseScale = 1.5
        e.mainEmitter.noiseAnimationSpeed = 0.6
        e.mainEmitter.opacityCurve = .gradualFadeInOut
        e.mainEmitter.blendMode = .additive
        e.mainEmitter.isLightingEnabled = false
        e.mainEmitter.color = .evolving(
            start: .random(
                a: UIColor(red: 0.85, green: 0.08, blue: 0.03, alpha: 1),
                b: UIColor(red: 1, green: 0.32, blue: 0.08, alpha: 1)
            ),
            end: .single(UIColor(red: 0.28, green: 0.02, blue: 0.01, alpha: 0.6))
        )
        return e
    }
}
