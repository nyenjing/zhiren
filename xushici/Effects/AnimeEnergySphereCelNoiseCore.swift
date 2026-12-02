//
//  AnimeEnergySphereCelNoiseCore.swift
//  xushici
//
//  Core only: B&W noise sphere (Unlit texture + optional ShaderGraph UV flow).
//  No outer cel shell / rim / bloom layers.
//

import RealityKit
import UIKit
import simd

extension AnimeEnergySphereEffect {

    func assembleCelNoiseCore(on root: Entity) async throws {
        let cfg = noiseCoreConfig.clamped()
        noiseCoreConfig = cfg

        // Explicitly no outer layers.
        celShell = nil
        outlineShell = nil
        celMaterial = nil
        coreGlowRoot = nil
        noiseCoreRimEntity = nil
        noiseCoreRimMaterial = nil
        noiseCoreMaterial = nil

        // Former shell radius becomes the visible core size (nothing wraps it).
        let coreRadius = Self.shellRadius * cfg.coreRadiusScale

        let coreMesh: MeshResource
        if let custom = try? CelNoiseCoreTexture.makeUVSphereMesh(radius: coreRadius, segments: 32) {
            coreMesh = custom
        } else {
            coreMesh = .generateSphere(radius: coreRadius)
        }

        let bright = CGFloat(cfg.emissiveBrightness)
        let tint = UIColor(white: bright, alpha: 1)
        var unlit = UnlitMaterial(color: tint)
        if let noiseTex = CelNoiseCoreTexture.makeBWNoiseTexture(
            size: 128,
            threshold: cfg.noiseThreshold
        ) {
            unlit.color = .init(tint: tint, texture: .init(noiseTex))
            print("AnimeEnergySphereCelNoiseCore: B&W noise texture OK")
        } else {
            print("AnimeEnergySphereCelNoiseCore: texture nil — dim unlit core")
        }

        let core = ModelEntity(mesh: coreMesh, materials: [unlit])
        core.name = "CelNoiseFlowCore"
        core.scale = SIMD3(repeating: 1.0)
        root.addChild(core)
        innerCore = core
        print("AnimeEnergySphereCelNoiseCore: core-only assemble complete")

        Task { @MainActor [weak self] in
            guard let self, self.root === root, self.persona.isCelNoiseCore else { return }
            await self.upgradeNoiseCoreShaderIfPossible(core: core, config: cfg)
        }
    }

    /// Best-effort UV scroll/warp. Failures leave Unlit core as-is.
    private func upgradeNoiseCoreShaderIfPossible(core: ModelEntity, config: CelNoiseCoreConfig) async {
        guard let noiseTex = CelNoiseCoreTexture.makeBWNoiseTexture(
            size: 128,
            threshold: config.noiseThreshold
        ) else { return }

        do {
            var coreMat = try await CelEnergyMaterial.makeCelNoiseFlowCore(noiseTexture: noiseTex)
            applyNoiseCoreMaterial(&coreMat, config: config, flowPhase: 0)
            noiseCoreMaterial = coreMat
            if var model = core.components[ModelComponent.self] {
                model.materials = [coreMat]
                core.components.set(model)
            }
            print("AnimeEnergySphereCelNoiseCore: ShaderGraph upgrade OK")
        } catch {
            print("AnimeEnergySphereCelNoiseCore: ShaderGraph upgrade skipped — \(error)")
            noiseCoreMaterial = nil
        }
    }

    func clearCelNoiseCoreState() {
        noiseCoreMaterial = nil
        noiseCoreRimMaterial = nil
        noiseCoreRimEntity = nil
    }

    func tickCelNoiseCore(dt: Float, t: Float) {
        let cfg = noiseCoreConfig.clamped()
        noiseCoreConfig = cfg

        if let core = innerCore {
            let spin = cfg.reducedMotion ? 0 : max(cfg.spinSpeed, 0.55)
            core.scale = SIMD3(repeating: 1.0 + 0.03 * sin(t * 2.4))
            if spin > 0 {
                core.orientation = simd_quatf(
                    angle: t * spin,
                    axis: normalize(SIMD3<Float>(0.15, 1.0, 0.28))
                )
            }
        }

        let phase = cfg.reducedMotion ? 0 : t * cfg.flowSpeed
        if var mat = noiseCoreMaterial,
           var model = innerCore?.components[ModelComponent.self] {
            applyNoiseCoreMaterial(&mat, config: cfg, flowPhase: phase)
            noiseCoreMaterial = mat
            model.materials = [mat]
            innerCore?.components.set(model)
        }
    }

    private func applyNoiseCoreMaterial(
        _ material: inout ShaderGraphMaterial,
        config: CelNoiseCoreConfig,
        flowPhase: Float
    ) {
        let distort = config.reducedMotion ? 0 : config.distortAmp
        CelEnergyMaterial.applyCelNoiseFlowCoreParameters(
            &material,
            rimColor: SIMD3(0.85, 0.95, 1.0),
            opacity: config.opacity,
            flowPhase: flowPhase,
            noiseScale: max(1.5, config.noiseScale * 0.55),
            distortAmp: min(0.2, distort * 0.45),
            swirlSpeed: config.swirlSpeed,
            rimIntensity: config.rimIntensity,
            rimPower: config.rimPower,
            brightness: config.emissiveBrightness
        )
    }
}
