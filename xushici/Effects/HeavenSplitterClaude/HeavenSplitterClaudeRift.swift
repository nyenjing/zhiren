//
//  HeavenSplitterClaudeRift.swift
//  xushici
//
//  一剑开天 · Claude 制作 — 3D spatial rift (opaque trough + glowing torn lips).
//  Made by Claude.
//

import RealityKit

@MainActor
final class HSCRiftEffect {

    private(set) var surface: HSCRiftSurface?
    private var walls: HSCShaded?
    private var lips: HSCShaded?

    private(set) var spread: Float = 0
    private(set) var height: Float = 0

    func assemble(into stage: Entity, cfg: HeavenSplitterClaudeConfig) async throws {
        let surface = try HSCRiftSurface(
            columns: cfg.riftColumns,
            rings: cfg.riftRings,
            span: cfg.slashSpan * 0.94,
            sag: cfg.arcSag,
            maxHeight: cfg.riftMaxHeight,
            depth: cfg.riftDepth
        )
        self.surface = surface

        let walls = HSCShaded(
            mesh: try await MeshResource(from: surface.walls),
            material: try await HSCMaterials.riftWall(),
            name: "HSCRiftWalls"
        )
        let lips = HSCShaded(
            mesh: try await MeshResource(from: surface.lips),
            material: try await HSCMaterials.riftLip(),
            name: "HSCRiftLips"
        )
        stage.addChild(walls.entity)
        stage.addChild(lips.entity)
        self.walls = walls
        self.lips = lips
    }

    func reseed(_ seed: UInt64) {
        surface?.reseed(seed)
    }

    func update(_ f: HSCFrame, elapsed: Float, cfg: HeavenSplitterClaudeConfig) {
        let heightScale: Float = cfg.reducedMotion ? 0.6 : 1
        spread = f.riftSpread
        height = f.riftHeight * heightScale

        let visible = f.riftVisible
        walls?.entity.isEnabled = visible
        lips?.entity.isEnabled = visible
        guard visible else { return }

        surface?.update(spread: spread, height: height)
        let edge = cfg.riftEdgeIntensity * f.riftEdge
        walls?.set(["Edge": edge, "Phase": elapsed])
        lips?.set(["Edge": edge, "Opacity": min(1, f.riftEdge * 1.5), "Phase": elapsed])
    }

    func reset() {
        spread = 0
        height = 0
        surface?.update(spread: 0, height: 0)
        walls?.entity.isEnabled = false
        lips?.entity.isEnabled = false
    }

    func teardown() {
        walls?.entity.removeFromParent()
        lips?.entity.removeFromParent()
        walls = nil
        lips = nil
        surface = nil
    }
}
