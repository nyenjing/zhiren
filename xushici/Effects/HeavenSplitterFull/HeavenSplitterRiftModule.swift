//
//  HeavenSplitterRiftModule.swift
//  xushici
//
//  Module 4 (RiftEffect): True 3D stereoscopic Spatial Rift.
//  Combines foreground torn-space energy lips (`RiftFrontLip` at z = +0.02m) with a recessed
//  3D concave abyssal pocket (`RiftAbyssCavity` curving back to z = -1.85m) shaded in opaque
//  deep purple-black cosmic void with UV-distorted flowing filaments.
//

import RealityKit
import simd

@MainActor
final class HeavenSplitterRiftModule {

    private var abyssCavityEntity: ModelEntity?
    private var frontLipEntity: ModelEntity?

    private var abyssMaterial: ShaderGraphMaterial?
    private var frontLipMaterial: ShaderGraphMaterial?

    private(set) var currentOpenAmount: Float = 0

    func assemble(
        into stage: Entity,
        cfg: HeavenSplitterFullConfig,
        noiseTexture: TextureResource?
    ) async throws {
        let span = cfg.computedSlashWidth
        let arcWrap = min(1.35, span * 0.045)

        var abyssMat = try await HeavenSplitterFullMaterials.makeRiftAbyssVoid(noiseTexture: noiseTexture)
        HeavenSplitterFullMaterials.applyRift(
            &abyssMat,
            riftOpen: 0,
            heightScale: 1,
            edgeIntensity: cfg.riftEdgeIntensity,
            flowPhase: 0,
            opacity: 0
        )
        abyssMaterial = abyssMat

        var lipMat = try await HeavenSplitterFullMaterials.makeRiftFrontLip(noiseTexture: noiseTexture)
        HeavenSplitterFullMaterials.applyRift(
            &lipMat,
            riftOpen: 0,
            heightScale: 1,
            edgeIntensity: cfg.riftEdgeIntensity,
            flowPhase: 0,
            opacity: 0
        )
        frontLipMaterial = lipMat

        // 1) Recessed 3D concave abyssal pocket (-Z stereo depth)
        let cavityMesh = try HeavenSplitterFullMeshBuilder.makeRecessedRiftAbyssCavity(
            width: span * 0.96,
            maxHeight: cfg.riftMaxHeight * 1.45,
            arcWrapDepth: arcWrap,
            cavityDepth: cfg.riftDepthMeters,
            segmentsX: cfg.lengthSegments,
            segmentsY: 14
        )
        let cavity = ModelEntity(mesh: cavityMesh, materials: [abyssMat])
        cavity.name = "RiftAbyssCavity"
        cavity.isEnabled = false
        stage.addChild(cavity)
        abyssCavityEntity = cavity

        // 2) Foreground jagged torn energy lips (+Z stereo foreground)
        let lipMesh = try HeavenSplitterFullMeshBuilder.makeSlashRibbon(
            width: span * 0.96,
            fullHeight: cfg.riftMaxHeight * 2.46,
            arcWrapDepth: arcWrap,
            zOffset: 0.02,
            segmentsX: cfg.lengthSegments,
            segmentsY: 12,
            taperEnds: false,
            name: "HSFRiftFrontLip"
        )
        let lip = ModelEntity(mesh: lipMesh, materials: [lipMat])
        lip.name = "RiftFrontLip"
        lip.isEnabled = false
        stage.addChild(lip)
        frontLipEntity = lip
    }

    func update(elapsed t: Float, totalDuration: Float, cfg: HeavenSplitterFullConfig) {
        if cfg.reducedMotion {
            resetToIdle(cfg: cfg)
            return
        }

        let scale = totalDuration / 2.50
        let tOpenStart = 0.06 * scale
        let tOpenEnd = 0.35 * scale
        let tHoldEnd = 1.80 * scale
        let tCloseEnd = 2.44 * scale

        let riftOpen: Float
        let heightScale: Float
        let opacity: Float
        let edgeBoost: Float

        if t < tOpenStart {
            riftOpen = 0
            heightScale = 0.2
            opacity = 0
            edgeBoost = 1.0
        } else if t <= tOpenEnd {
            // 0.08 ~ 0.35s: Rapid center-outward spatial tear with slight elastic snap
            let u = max(0, min(1, (t - tOpenStart) / max(0.01, tOpenEnd - tOpenStart)))
            let eased = hsfEaseOutCubic(u)
            let snap = eased + 0.06 * sin(u * .pi)
            riftOpen = min(1.0, snap)
            heightScale = 0.35 + 0.65 * eased
            opacity = hsfSmoothstep(0.0, 0.22, u)
            edgeBoost = 1.28 - 0.20 * eased
        } else if t <= tHoldEnd {
            // 0.35 ~ 1.80s: Burst + Hold — stable 3D rift with subtle organic breathing
            let holdT = (t - tOpenEnd) / max(0.01, tHoldEnd - tOpenEnd)
            let breath = 1.0 + 0.045 * sin(holdT * .pi * 2.5)
            riftOpen = 1.0
            heightScale = breath
            opacity = 1.0
            let burstPulse = max(0.0, 1.0 - holdT * 2.8) * 0.22
            edgeBoost = 1.05 + burstPulse + 0.06 * sin(t * 7.5)
        } else if t <= tCloseEnd {
            // 1.80 ~ 2.44s: Smooth vertical squeeze & tip-inward contraction
            let u = max(0, min(1, (t - tHoldEnd) / max(0.01, tCloseEnd - tHoldEnd)))
            let closeCurve = hsfEaseInOutCubic(u)
            riftOpen = max(0.0, 1.0 - closeCurve * 0.92)
            heightScale = max(0.02, 1.0 - hsfEaseInCubic(u))
            opacity = 1.0 - hsfSmoothstep(0.55, 1.0, u)
            edgeBoost = (1.0 - u * 0.35)
        } else {
            riftOpen = 0
            heightScale = 0
            opacity = 0
            edgeBoost = 0
        }

        currentOpenAmount = riftOpen * heightScale

        // Scale cavity Z slightly with opening so it unfolds naturally in 3D space.
        let depthScale = 0.25 + 0.75 * min(1.0, currentOpenAmount * 1.15)
        abyssCavityEntity?.scale = SIMD3(1.0, 1.0, depthScale)

        let active = opacity > 0.015 && riftOpen > 0.005
        if var aMat = abyssMaterial {
            HeavenSplitterFullMaterials.applyRift(
                &aMat,
                riftOpen: riftOpen,
                heightScale: heightScale,
                edgeIntensity: cfg.riftEdgeIntensity * edgeBoost,
                flowPhase: t,
                opacity: opacity
            )
            abyssMaterial = aMat
            abyssCavityEntity?.model?.materials = [aMat]
        }
        abyssCavityEntity?.isEnabled = active

        if var lMat = frontLipMaterial {
            HeavenSplitterFullMaterials.applyRift(
                &lMat,
                riftOpen: riftOpen,
                heightScale: heightScale,
                edgeIntensity: cfg.riftEdgeIntensity * edgeBoost,
                flowPhase: t,
                opacity: opacity
            )
            frontLipMaterial = lMat
            frontLipEntity?.model?.materials = [lMat]
        }
        frontLipEntity?.isEnabled = active
    }

    func resetToIdle(cfg: HeavenSplitterFullConfig) {
        currentOpenAmount = 0
        if var aMat = abyssMaterial {
            HeavenSplitterFullMaterials.applyRift(
                &aMat,
                riftOpen: 0,
                heightScale: 0,
                edgeIntensity: cfg.riftEdgeIntensity,
                flowPhase: 0,
                opacity: 0
            )
            abyssMaterial = aMat
            abyssCavityEntity?.model?.materials = [aMat]
        }
        if var lMat = frontLipMaterial {
            HeavenSplitterFullMaterials.applyRift(
                &lMat,
                riftOpen: 0,
                heightScale: 0,
                edgeIntensity: cfg.riftEdgeIntensity,
                flowPhase: 0,
                opacity: 0
            )
            frontLipMaterial = lMat
            frontLipEntity?.model?.materials = [lMat]
        }
        abyssCavityEntity?.isEnabled = false
        frontLipEntity?.isEnabled = false
    }

    func teardown() {
        abyssCavityEntity?.removeFromParent()
        frontLipEntity?.removeFromParent()
        abyssCavityEntity = nil
        frontLipEntity = nil
        abyssMaterial = nil
        frontLipMaterial = nil
        currentOpenAmount = 0
    }
}

private func hsfSmoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0.0, min(1.0, (x - e0) / max(0.0001, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
}

private func hsfEaseOutCubic(_ t: Float) -> Float {
    let u = 1.0 - max(0.0, min(1.0, t))
    return 1.0 - u * u * u
}

private func hsfEaseInCubic(_ t: Float) -> Float {
    let u = max(0.0, min(1.0, t))
    return u * u * u
}

private func hsfEaseInOutCubic(_ t: Float) -> Float {
    let u = max(0.0, min(1.0, t))
    return u < 0.5 ? 4.0 * u * u * u : 1.0 - pow(-2.0 * u + 2.0, 3.0) * 0.5
}
