//
//  HeavenSplitterShockwaveModule.swift
//  xushici
//
//  Module 5 (ShockwaveEffect): Rapidly expanding (~0.5s) hollow-center spatial energy wave
//  + tilted 3D plasma shock ring that detonates when the rift bursts open (0.32s ~ 0.85s).
//

import RealityKit
import UIKit
import simd

@MainActor
final class HeavenSplitterShockwaveModule {

    private var waveSheetEntity: ModelEntity?
    private var torusRingEntity: ModelEntity?

    private var waveMaterial: ShaderGraphMaterial?
    private var ringMaterial: UnlitMaterial = UnlitMaterial(color: .white)

    func assemble(
        into stage: Entity,
        cfg: HeavenSplitterFullConfig,
        noiseTexture: TextureResource?
    ) async throws {
        var wMat = try await HeavenSplitterFullMaterials.makeShockwave(noiseTexture: noiseTexture)
        HeavenSplitterFullMaterials.applyShockwave(&wMat, waveProgress: 0, intensity: 1.5, opacity: 0)
        waveMaterial = wMat

        let sheetMesh = try HeavenSplitterFullMeshBuilder.makeShockwaveWaveSheet(aspectX: 2.45)
        let sheet = ModelEntity(mesh: sheetMesh, materials: [wMat])
        sheet.name = "ShockwaveWaveSheet"
        sheet.position = SIMD3(0, 0, 0.08)
        sheet.isEnabled = false
        stage.addChild(sheet)
        waveSheetEntity = sheet

        var rMat = UnlitMaterial(color: UIColor(red: 0.72, green: 0.90, blue: 1.0, alpha: 1.0))
        rMat.blending = .transparent(opacity: .init(floatLiteral: 0.0))
        ringMaterial = rMat

        let torusMesh = HeavenSplitterFullMeshBuilder.makeShockwaveTorusRing(
            aspectX: 2.35,
            majorRadius: 1.0,
            minorRadius: 0.014
        )
        let ring = ModelEntity(mesh: torusMesh, materials: [rMat])
        ring.name = "ShockwaveTorusRing"
        ring.position = SIMD3(0, 0, 0.04)
        ring.orientation = simd_quatf(angle: 0.14, axis: simd_normalize(SIMD3<Float>(1, 0, 0.18)))
        ring.isEnabled = false
        stage.addChild(ring)
        torusRingEntity = ring
    }

    func update(elapsed t: Float, totalDuration: Float, cfg: HeavenSplitterFullConfig) {
        if cfg.reducedMotion {
            resetToIdle()
            return
        }

        let scale = totalDuration / 2.50
        let startT = 0.30 * scale
        let dur = cfg.shockwaveDuration

        guard t >= startT, t <= startT + dur else {
            resetToIdle()
            return
        }

        let local = max(0.0, min(1.0, (t - startT) / max(0.05, dur)))
        let expand = hsfEaseOutExpo(local)

        let fadeIn = hsfSmoothstep(0.0, 0.12, local)
        let fadeOut = 1.0 - hsfSmoothstep(0.35, 1.0, local)
        let alpha = fadeIn * fadeOut

        let radius = 0.85 + (cfg.shockwaveMaxRadius - 0.85) * expand
        waveSheetEntity?.scale = SIMD3(radius, radius * 0.55, 1.0)
        if var wMat = waveMaterial {
            HeavenSplitterFullMaterials.applyShockwave(
                &wMat,
                waveProgress: local,
                intensity: 1.65 * (1.0 - local * 0.35),
                opacity: alpha
            )
            waveMaterial = wMat
            waveSheetEntity?.model?.materials = [wMat]
        }
        waveSheetEntity?.isEnabled = alpha > 0.015

        let ringRadius = 0.65 + (cfg.shockwaveMaxRadius * 0.92 - 0.65) * expand
        torusRingEntity?.scale = SIMD3(repeating: ringRadius)
        let ringAlpha = max(0.0, min(1.0, alpha * 0.72))
        ringMaterial.blending = .transparent(opacity: .init(floatLiteral: ringAlpha))
        torusRingEntity?.model?.materials = [ringMaterial]
        torusRingEntity?.isEnabled = ringAlpha > 0.015
    }

    func resetToIdle() {
        if var wMat = waveMaterial {
            HeavenSplitterFullMaterials.applyShockwave(&wMat, waveProgress: 0, intensity: 1.5, opacity: 0)
            waveMaterial = wMat
            waveSheetEntity?.model?.materials = [wMat]
        }
        ringMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.0))
        torusRingEntity?.model?.materials = [ringMaterial]
        waveSheetEntity?.isEnabled = false
        torusRingEntity?.isEnabled = false
    }

    func teardown() {
        waveSheetEntity?.removeFromParent()
        torusRingEntity?.removeFromParent()
        waveSheetEntity = nil
        torusRingEntity = nil
        waveMaterial = nil
    }
}

private func hsfSmoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0.0, min(1.0, (x - e0) / max(0.0001, e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
}

private func hsfEaseOutExpo(_ t: Float) -> Float {
    if t >= 1.0 { return 1.0 }
    if t <= 0.0 { return 0.0 }
    return 1.0 - pow(2.0, -9.0 * t)
}
