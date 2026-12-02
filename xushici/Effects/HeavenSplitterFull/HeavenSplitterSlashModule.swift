//
//  HeavenSplitterSlashModule.swift
//  xushici
//
//  Module 1–3 (SlashEffect): CoreLine + InnerGlow (5×) + OuterGlow (15×) + dynamic PointLight.
//

import RealityKit
import UIKit
import simd

@MainActor
final class HeavenSplitterSlashModule {

    private var coreEntity: ModelEntity?
    private var innerGlowEntity: ModelEntity?
    private var outerGlowEntity: ModelEntity?
    private var lightEntity: Entity?

    private var coreMaterial: ShaderGraphMaterial?
    private var innerMaterial: ShaderGraphMaterial?
    private var outerMaterial: ShaderGraphMaterial?

    func assemble(
        into stage: Entity,
        cfg: HeavenSplitterFullConfig,
        noiseTexture: TextureResource?
    ) async throws {
        let span = cfg.computedSlashWidth
        let arcWrap = min(1.35, span * 0.045)

        var coreMat = try await HeavenSplitterFullMaterials.makeCoreLine()
        HeavenSplitterFullMaterials.applyCoreLine(
            &coreMat,
            slashSweep: 0,
            widthScale: 1,
            coreIntensity: cfg.coreIntensity,
            timePhase: 0,
            opacity: 0
        )
        coreMaterial = coreMat

        var innerMat = try await HeavenSplitterFullMaterials.makeInnerGlow()
        HeavenSplitterFullMaterials.applyInnerGlow(
            &innerMat,
            slashSweep: 0,
            glowIntensity: cfg.glowIntensity,
            timePhase: 0,
            opacity: 0
        )
        innerMaterial = innerMat

        var outerMat = try await HeavenSplitterFullMaterials.makeOuterGlow(noiseTexture: noiseTexture)
        HeavenSplitterFullMaterials.applyOuterGlow(
            &outerMat,
            slashSweep: 0,
            glowIntensity: cfg.glowIntensity,
            flowPhase: 0,
            opacity: 0
        )
        outerMaterial = outerMat

        // OuterGlow (15× coreWidth, furthest back among the three glow ribbons to minimize overdraw conflict)
        let outerMesh = try HeavenSplitterFullMeshBuilder.makeSlashRibbon(
            width: span * 1.02,
            fullHeight: cfg.outerGlowWidth,
            arcWrapDepth: arcWrap,
            zOffset: -0.008,
            segmentsX: max(64, cfg.lengthSegments / 2),
            segmentsY: 4,
            taperEnds: true,
            name: "HSFOuterGlow"
        )
        let outer = ModelEntity(mesh: outerMesh, materials: [outerMat])
        outer.name = "OuterGlow"
        outer.isEnabled = false
        stage.addChild(outer)
        outerGlowEntity = outer

        // InnerGlow (5× coreWidth)
        let innerMesh = try HeavenSplitterFullMeshBuilder.makeSlashRibbon(
            width: span,
            fullHeight: cfg.innerGlowWidth,
            arcWrapDepth: arcWrap,
            zOffset: 0.032,
            segmentsX: cfg.lengthSegments,
            segmentsY: 4,
            taperEnds: true,
            name: "HSFInnerGlow"
        )
        let inner = ModelEntity(mesh: innerMesh, materials: [innerMat])
        inner.name = "InnerGlow"
        inner.isEnabled = false
        stage.addChild(inner)
        innerGlowEntity = inner

        // CoreLine (~0.08m razor sword beam)
        let coreMesh = try HeavenSplitterFullMeshBuilder.makeSlashRibbon(
            width: span,
            fullHeight: cfg.coreWidth * 1.35,
            arcWrapDepth: arcWrap,
            zOffset: 0.055,
            segmentsX: cfg.lengthSegments,
            segmentsY: 4,
            taperEnds: true,
            name: "HSFCoreLine"
        )
        let core = ModelEntity(mesh: coreMesh, materials: [coreMat])
        core.name = "CoreLine"
        core.isEnabled = false
        stage.addChild(core)
        coreEntity = core

        let lightHost = Entity()
        lightHost.name = "HSFSlashLight"
        lightHost.position = SIMD3(0, 0, 0.45)
        let light = PointLightComponent(
            color: UIColor(red: 0.80, green: 0.90, blue: 1.0, alpha: 1.0),
            intensity: 0,
            attenuationRadius: 32.0
        )
        lightHost.components.set(light)
        stage.addChild(lightHost)
        lightEntity = lightHost
    }

    func update(elapsed t: Float, totalDuration: Float, cfg: HeavenSplitterFullConfig) {
        let scale = totalDuration / 2.50
        let tFlashEnd = 0.08 * scale
        let tOpenEnd = 0.35 * scale
        let tBurstEnd = 0.80 * scale
        let tCloseEnd = totalDuration

        // 0 ~ 0.08s: lightning-fast horizontal sweep & razor flash
        let sweep: Float
        if t <= tFlashEnd {
            let u = max(0, min(1, t / max(0.005, tFlashEnd)))
            sweep = 1.0 - pow(1.0 - u, 3.0)
        } else {
            sweep = 1.0
        }

        // CoreLine width & opacity: peaks at 0.08s, narrows into razor energy thread as rift opens,
        // fades out around 0.55s so the dark purple-black rift interior owns the center stage!
        let coreOpacity: Float
        let widthScale: Float
        if t <= tFlashEnd {
            let u = max(0, min(1, t / max(0.005, tFlashEnd)))
            coreOpacity = hsfSmoothstep(0.0, 0.25, u)
            widthScale = 0.45 + 0.75 * u
        } else if t <= tOpenEnd {
            let u = (t - tFlashEnd) / max(0.01, tOpenEnd - tFlashEnd)
            coreOpacity = 1.0 - 0.52 * hsfSmoothstep(0.0, 1.0, u)
            widthScale = 1.20 - 0.72 * hsfSmoothstep(0.0, 1.0, u)
        } else if t <= tBurstEnd {
            let u = (t - tOpenEnd) / max(0.01, tBurstEnd - tOpenEnd)
            coreOpacity = 0.48 * (1.0 - hsfSmoothstep(0.0, 0.85, u))
            widthScale = max(0.18, 0.48 * (1.0 - u * 0.65))
        } else {
            coreOpacity = 0.0
            widthScale = 0.18
        }

        // InnerGlow & OuterGlow sustain gently alongside rift energy, then dissolve cleanly.
        let innerOpacity: Float
        let outerOpacity: Float
        if t <= tFlashEnd {
            let u = max(0, min(1, t / max(0.005, tFlashEnd)))
            innerOpacity = u * 0.95
            outerOpacity = cfg.reducedMotion ? 0 : u * 0.85
        } else if t <= tBurstEnd {
            let u = (t - tFlashEnd) / max(0.01, tBurstEnd - tFlashEnd)
            innerOpacity = 0.95 - 0.58 * hsfSmoothstep(0.0, 1.0, u)
            outerOpacity = cfg.reducedMotion ? 0 : (0.85 - 0.35 * hsfSmoothstep(0.0, 1.0, u))
        } else {
            let u = (t - tBurstEnd) / max(0.01, tCloseEnd - tBurstEnd)
            innerOpacity = 0.37 * (1.0 - hsfSmoothstep(0.35, 0.95, u))
            outerOpacity = cfg.reducedMotion ? 0 : 0.50 * (1.0 - hsfSmoothstep(0.25, 1.0, u))
        }

        if var cMat = coreMaterial {
            HeavenSplitterFullMaterials.applyCoreLine(
                &cMat,
                slashSweep: sweep,
                widthScale: widthScale,
                coreIntensity: cfg.coreIntensity,
                timePhase: t,
                opacity: coreOpacity
            )
            coreMaterial = cMat
            coreEntity?.model?.materials = [cMat]
            coreEntity?.isEnabled = coreOpacity > 0.015
        }

        if var iMat = innerMaterial {
            HeavenSplitterFullMaterials.applyInnerGlow(
                &iMat,
                slashSweep: sweep,
                glowIntensity: cfg.glowIntensity,
                timePhase: t,
                opacity: innerOpacity
            )
            innerMaterial = iMat
            innerGlowEntity?.model?.materials = [iMat]
            innerGlowEntity?.isEnabled = innerOpacity > 0.012
        }

        if var oMat = outerMaterial {
            HeavenSplitterFullMaterials.applyOuterGlow(
                &oMat,
                slashSweep: sweep,
                glowIntensity: cfg.glowIntensity,
                flowPhase: t,
                opacity: outerOpacity
            )
            outerMaterial = oMat
            outerGlowEntity?.model?.materials = [oMat]
            outerGlowEntity?.isEnabled = outerOpacity > 0.012
        }

        if let lightHost = lightEntity,
           var light = lightHost.components[PointLightComponent.self] {
            let span = cfg.computedSlashWidth
            let sweepX = (sweep - 0.5) * span * (t < tFlashEnd ? 0.6 : 0.0)
            lightHost.position = SIMD3(sweepX, 0, 0.45)
            light.intensity = (coreOpacity * 52_000 + outerOpacity * 18_000) * (cfg.coreIntensity / 2.35)
            lightHost.components.set(light)
        }
    }

    func resetToIdle(cfg: HeavenSplitterFullConfig) {
        if var cMat = coreMaterial {
            HeavenSplitterFullMaterials.applyCoreLine(
                &cMat,
                slashSweep: 0,
                widthScale: 1,
                coreIntensity: cfg.coreIntensity,
                timePhase: 0,
                opacity: 0
            )
            coreMaterial = cMat
            coreEntity?.model?.materials = [cMat]
        }
        if var iMat = innerMaterial {
            HeavenSplitterFullMaterials.applyInnerGlow(
                &iMat,
                slashSweep: 0,
                glowIntensity: cfg.glowIntensity,
                timePhase: 0,
                opacity: 0
            )
            innerMaterial = iMat
            innerGlowEntity?.model?.materials = [iMat]
        }
        if var oMat = outerMaterial {
            HeavenSplitterFullMaterials.applyOuterGlow(
                &oMat,
                slashSweep: 0,
                glowIntensity: cfg.glowIntensity,
                flowPhase: 0,
                opacity: 0
            )
            outerMaterial = oMat
            outerGlowEntity?.model?.materials = [oMat]
        }
        coreEntity?.isEnabled = false
        innerGlowEntity?.isEnabled = false
        outerGlowEntity?.isEnabled = false
        if var light = lightEntity?.components[PointLightComponent.self] {
            light.intensity = 0
            lightEntity?.components.set(light)
        }
    }

    func teardown() {
        coreEntity?.removeFromParent()
        innerGlowEntity?.removeFromParent()
        outerGlowEntity?.removeFromParent()
        lightEntity?.removeFromParent()
        coreEntity = nil
        innerGlowEntity = nil
        outerGlowEntity = nil
        lightEntity = nil
        coreMaterial = nil
        innerMaterial = nil
        outerMaterial = nil
    }
}

private func hsfSmoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0.0, min(1.0, (x - e0) / max(0.0001, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
}
