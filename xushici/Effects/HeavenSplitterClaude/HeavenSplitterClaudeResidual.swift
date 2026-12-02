//
//  HeavenSplitterClaudeResidual.swift
//  xushici
//
//  一剑开天 · Claude 制作 — lingering black-red mist and slow motes after the rift seals.
//  Made by Claude.
//

import RealityKit
import UIKit

@MainActor
final class HSCResidualEffect {

    private var mist: HSCShaded?
    private var motes: Entity?

    func assemble(into stage: Entity, cfg: HeavenSplitterClaudeConfig) async throws {
        let span = cfg.slashSpan
        let mist = HSCShaded(
            mesh: try HSCGeometry.makeRibbon(span: span * 0.8, height: cfg.riftMaxHeight * 1.8, sag: cfg.arcSag, zOffset: 0, segments: 96, name: "HSCMist"),
            material: try await HSCMaterials.mist(),
            name: "HSCMist"
        )
        stage.addChild(mist.entity)
        self.mist = mist

        let motes = Entity()
        motes.name = "HSCResidualMotes"
        var e = ParticleEmitterComponent()
        e.emitterShape = .box
        e.emitterShapeSize = SIMD3(span * 0.5, 0.2, 0.1)
        e.birthLocation = .volume
        e.birthDirection = .world
        e.emissionDirection = SIMD3(0, 1, 0)
        e.speed = 0.12
        e.speedVariation = 0.08
        e.isEmitting = false
        e.mainEmitter.birthRate = cfg.residualMoteRate
        e.mainEmitter.lifeSpan = 1.0
        e.mainEmitter.lifeSpanVariation = 0.3
        e.mainEmitter.size = 0.018
        e.mainEmitter.sizeVariation = 0.008
        e.mainEmitter.spreadingAngle = 0.8
        e.mainEmitter.acceleration = SIMD3(0, 0.2, 0)
        e.mainEmitter.noiseStrength = 0.2
        e.mainEmitter.opacityCurve = .gradualFadeInOut
        e.mainEmitter.blendMode = .additive
        e.mainEmitter.isLightingEnabled = false
        e.mainEmitter.color = .constant(.single(UIColor(red: 0.72, green: 0.08, blue: 0.03, alpha: 0.85)))
        motes.components.set(e)
        stage.addChild(motes)
        self.motes = motes
    }

    func setMotesEmitting(_ on: Bool) {
        guard let motes, var e = motes.components[ParticleEmitterComponent.self] else { return }
        e.isEmitting = on
        motes.components.set(e)
    }

    func update(_ f: HSCFrame, elapsed: Float) {
        let visible = f.mistOpacity > 0.005
        mist?.entity.isEnabled = visible
        guard visible else { return }
        mist?.set(["Opacity": f.mistOpacity, "Dissolve": f.mistDissolve, "Phase": elapsed])
    }

    func reset() {
        setMotesEmitting(false)
        mist?.entity.isEnabled = false
    }

    func teardown() {
        mist?.entity.removeFromParent()
        motes?.removeFromParent()
        mist = nil
        motes = nil
    }
}
