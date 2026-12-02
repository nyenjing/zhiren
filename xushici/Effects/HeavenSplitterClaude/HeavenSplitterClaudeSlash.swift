//
//  HeavenSplitterClaudeSlash.swift
//  xushici
//
//  一剑开天 · Claude 制作 — CoreLine + InnerGlow + OuterGlow.
//  Made by Claude.
//

import RealityKit

@MainActor
final class HSCSlashEffect {

    private var core: HSCShaded?
    private var inner: HSCShaded?
    private var outer: HSCShaded?
    private var holder: Entity?

    func assemble(into stage: Entity, cfg: HeavenSplitterClaudeConfig) async throws {
        let span = cfg.slashSpan
        let segments = 160
        let holder = Entity()
        holder.name = "HSCSlash"
        stage.addChild(holder)
        self.holder = holder

        // Outer → inner → core, each nudged toward the wearer to keep transparent sorting stable.
        let outer = HSCShaded(
            mesh: try HSCGeometry.makeRibbon(span: span, height: cfg.outerGlowWidth, sag: cfg.arcSag, zOffset: 0.01, segments: segments, name: "HSCOuterGlow"),
            material: try await HSCMaterials.outerGlow(),
            name: "HSCOuterGlow"
        )
        let inner = HSCShaded(
            mesh: try HSCGeometry.makeRibbon(span: span, height: cfg.innerGlowWidth, sag: cfg.arcSag, zOffset: 0.02, segments: segments, name: "HSCInnerGlow"),
            material: try await HSCMaterials.innerGlow(),
            name: "HSCInnerGlow"
        )
        // Ribbon is 3× the core width so the shader has room for the crimson rim.
        let core = HSCShaded(
            mesh: try HSCGeometry.makeRibbon(span: span, height: cfg.coreWidth * 3, sag: cfg.arcSag, zOffset: 0.03, segments: segments, name: "HSCCoreLine"),
            material: try await HSCMaterials.coreLine(),
            name: "HSCCoreLine"
        )
        for layer in [outer, inner, core] {
            holder.addChild(layer.entity)
        }
        self.outer = outer
        self.inner = inner
        self.core = core
    }

    /// `direction` -1 mirrors the sweep so consecutive cuts alternate left/right.
    func setDirection(_ direction: Float) {
        holder?.scale = SIMD3(direction < 0 ? -1 : 1, 1, 1)
    }

    func update(_ f: HSCFrame, elapsed: Float, cfg: HeavenSplitterClaudeConfig) {
        let intensity = cfg.reducedMotion ? cfg.coreIntensity * 0.6 : cfg.coreIntensity
        let glow = cfg.reducedMotion ? cfg.glowIntensity * 0.6 : cfg.glowIntensity

        core?.entity.isEnabled = f.coreOpacity > 0.005
        core?.set(["Sweep": f.sweep, "Width": f.coreWidth, "Intensity": intensity, "Opacity": f.coreOpacity, "Phase": elapsed])

        inner?.entity.isEnabled = f.innerOpacity > 0.005
        inner?.set(["Sweep": f.sweep, "Intensity": glow, "Opacity": f.innerOpacity, "Phase": elapsed])

        outer?.entity.isEnabled = f.outerOpacity > 0.005
        outer?.set(["Sweep": f.sweep, "Intensity": glow, "Opacity": f.outerOpacity, "Phase": elapsed])
    }

    func reset() {
        for layer in [core, inner, outer] {
            layer?.set(["Opacity": 0])
            layer?.entity.isEnabled = false
        }
    }

    func teardown() {
        holder?.removeFromParent()
        holder = nil
        core = nil
        inner = nil
        outer = nil
    }
}
