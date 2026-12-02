//
//  HeavenSplitterClaudeShockwave.swift
//  xushici
//
//  一剑开天 · Claude 制作 — horizontal elliptical shockwave + delayed echo ring.
//  Made by Claude.
//

import RealityKit

@MainActor
final class HSCShockwaveEffect {

    private var main: HSCShaded?
    private var echo: HSCShaded?

    /// Wider than tall so the wave reads as energy thrown sideways along the cut.
    private let aspect: Float = 2.2

    func assemble(into stage: Entity, cfg: HeavenSplitterClaudeConfig) async throws {
        let quad = MeshResource.generatePlane(width: 2, height: 2)
        let main = HSCShaded(mesh: quad, material: try await HSCMaterials.shockwave(), name: "HSCShockwave")
        let echo = HSCShaded(mesh: quad, material: try await HSCMaterials.shockwave(), name: "HSCShockwaveEcho")
        // Behind the slash ribbons so the wave never washes over the core line.
        main.entity.position = SIMD3(0, 0, -0.05)
        echo.entity.position = SIMD3(0, 0, -0.08)
        stage.addChild(main.entity)
        stage.addChild(echo.entity)
        self.main = main
        self.echo = echo
    }

    func update(_ f: HSCFrame, cfg: HeavenSplitterClaudeConfig) {
        guard !cfg.reducedMotion else {
            reset()
            return
        }
        apply(main, progress: f.waveProgress, opacity: f.waveOpacity, radius: cfg.shockwaveMaxRadius)
        apply(echo, progress: f.echoProgress, opacity: f.echoOpacity, radius: cfg.shockwaveMaxRadius * 1.25)
    }

    private func apply(_ ring: HSCShaded?, progress: Float, opacity: Float, radius: Float) {
        guard let ring else { return }
        let visible = opacity > 0.005
        ring.entity.isEnabled = visible
        guard visible else { return }
        let r = radius * (0.25 + 0.75 * progress)
        ring.entity.scale = SIMD3(r * aspect, r, 1)
        ring.set(["Progress": progress, "Opacity": opacity])
    }

    func reset() {
        main?.entity.isEnabled = false
        echo?.entity.isEnabled = false
    }

    func teardown() {
        main?.entity.removeFromParent()
        echo?.entity.removeFromParent()
        main = nil
        echo = nil
    }
}
