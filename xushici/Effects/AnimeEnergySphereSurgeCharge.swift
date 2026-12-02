//
//  AnimeEnergySphereSurgeCharge.swift
//  xushici
//
//  Amber surge charge: cel shell + white core + collapsing ring arcs + orbit beads.
//  Charge meaning = energy pressed inward; peak flash = "蓄满一拍".
//
//  Spec
//  ----
//  Trigger: EffectID.animeEnergySurgeCharge open
//  Owner: AnimeEnergySphereEffect · .surgeCharge
//  Duration: cycleDuration (default 2.0s), auto-loop
//  Meaning: charge-in-progress; peak = charged beat
//  Silhouette: amber shell + white core + 3 collapse arcs + ≤8 beads
//  Color: white core > gold bead > amber shell > soft gold arc
//  Cap: rings≤4, beads≤8, 1 flash entity reused
//  Cleanup: clearSurgeState / teardown idempotent
//  Reduced motion: shell + slow core breath; rings/beads off
//

import RealityKit
import UIKit
import simd

extension AnimeEnergySphereEffect {

    // MARK: - Assemble

    func assembleSurgeCharge(on root: Entity) async throws {
        let cfg = surgeConfig.clamped()
        surgeConfig = cfg

        var mat = try await CelEnergyMaterial.make()
        CelEnergyMaterial.applyParameters(
            &mat,
            baseColor: style.baseColor,
            opacity: style.shellOpacity,
            rimIntensity: 0
        )
        celMaterial = mat

        let shellMesh = MeshResource.generateSphere(radius: Self.shellRadius)
        let shell = ModelEntity(mesh: shellMesh, materials: [mat])
        shell.name = "SurgeCelShell"
        root.addChild(shell)
        celShell = shell

        var outlineMat = UnlitMaterial(color: uiColor(style.outlineColor))
        outlineMat.faceCulling = .front
        let outline = ModelEntity(mesh: shellMesh, materials: [outlineMat])
        outline.scale = SIMD3(repeating: Self.outlineScale)
        root.addChild(outline)
        outlineShell = outline

        let coreRadius = Self.shellRadius * 0.44
        let core = ModelEntity(
            mesh: .generateSphere(radius: coreRadius),
            materials: [UnlitMaterial(color: uiColor(EnergySphereStyle.whiteCore))]
        )
        core.name = "SurgeWhiteCore"
        core.scale = SIMD3(repeating: 1.06)
        root.addChild(core)
        innerCore = core
        attachCoreVolumeGlow(to: core, tint: style.baseColor, coreRadius: coreRadius)

        // Peak flash shell — reused, starts hidden.
        var flashMat = UnlitMaterial(color: UIColor(red: 1.0, green: 0.96, blue: 0.82, alpha: 0.0))
        flashMat.blending = .transparent(opacity: .init(floatLiteral: 0.0))
        let flash = ModelEntity(
            mesh: .generateSphere(radius: Self.shellRadius * 1.08),
            materials: [flashMat]
        )
        flash.name = "SurgePeakFlash"
        flash.isEnabled = false
        root.addChild(flash)
        surgeFlashEntity = flash

        guard !cfg.reducedMotion else { return }

        surgeRingEntities.removeAll(keepingCapacity: true)
        surgeRingMaterials.removeAll(keepingCapacity: true)
        let ringCount = cfg.ringCount
        let ellipses: [SIMD3<Float>] = [
            SIMD3(1.05, 0.92, 1.00),
            SIMD3(0.94, 1.06, 1.00),
            SIMD3(1.08, 0.90, 1.00),
            SIMD3(0.98, 1.03, 1.02)
        ]
        let arcs: [Float] = [0.28, 0.22, 0.30, 0.24]
        for i in 0..<ringCount {
            var waveMat = try await CelEnergyMaterial.makeCelAirwaveBurst()
            CelEnergyMaterial.applyAirwaveBurstParameters(
                &waveMat,
                baseColor: EnergySphereStyle.surgeRingFill,
                edgeColor: EnergySphereStyle.surgeRingEdge,
                opacity: 0,
                arcCoverage: arcs[i % arcs.count],
                softLip: 0.09,
                dissolvePhase: 0
            )
            waveMat.faceCulling = .back
            surgeRingMaterials.append(waveMat)

            let ring = ModelEntity(mesh: shellMesh, materials: [waveMat])
            ring.name = "SurgeRing_\(i)"
            ring.scale = ellipses[i % ellipses.count] * cfg.ringOuterScale
            root.addChild(ring)
            surgeRingEntities.append(ring)
        }

        seedSurgeBeads(config: cfg, parent: root)
    }

    func clearSurgeState() {
        for ring in surgeRingEntities {
            ring.removeFromParent()
        }
        surgeRingEntities.removeAll()
        surgeRingMaterials.removeAll()
        for bead in surgeBeadEntities {
            bead.removeFromParent()
        }
        surgeBeadEntities.removeAll()
        surgeBeadPhases.removeAll()
        surgeBeadTilts.removeAll()
        surgeFlashEntity?.removeFromParent()
        surgeFlashEntity = nil
        surgeCycleElapsed = 0
    }

    func seedSurgeBeads(config: SurgeChargeConfig, parent: Entity) {
        for bead in surgeBeadEntities {
            bead.removeFromParent()
        }
        surgeBeadEntities.removeAll(keepingCapacity: true)
        surgeBeadPhases.removeAll(keepingCapacity: true)
        surgeBeadTilts.removeAll(keepingCapacity: true)

        let n = max(1, config.beadCount)
        for i in 0..<n {
            let phase = Float(i) / Float(n)
            let tilt = 0.35 + Float(i % 3) * 0.28
            let color = UIColor(
                red: 1.0,
                green: 0.82 + CGFloat(i % 2) * 0.08,
                blue: 0.42,
                alpha: 0.95
            )
            let bead = ModelEntity(
                mesh: .generateSphere(radius: 0.0055),
                materials: [UnlitMaterial(color: color)]
            )
            bead.name = "SurgeBead_\(i)"
            parent.addChild(bead)
            surgeBeadEntities.append(bead)
            surgeBeadPhases.append(phase)
            surgeBeadTilts.append(tilt)
        }
    }

    // MARK: - Tick

    func tickSurgeCharge(dt: Float, t: Float) {
        let cfg = surgeConfig.clamped()
        surgeConfig = cfg

        surgeCycleElapsed += dt
        let period = max(0.8, cfg.cycleDuration)
        if surgeCycleElapsed >= period {
            surgeCycleElapsed = 0
        }
        let life = surgeCycleElapsed / period

        // Charge curve: ease-in collapse, sharp peak, soft reset.
        let charge = Self.surgeChargeCurve(life)
        let peakFlash = Self.surgePeakFlash(life)

        // —— Core: grows + spins faster as charge builds ——
        if let core = innerCore {
            let breath = 0.02 * sin(t * 3.2)
            let scale = 1.06 + (cfg.peakCoreScale - 1.06) * charge + breath
            core.scale = SIMD3(repeating: scale)
            let spin = Self.coreSpinSpeed * (0.35 + 0.9 * charge)
            core.orientation = simd_quatf(
                angle: t * spin,
                axis: normalize(SIMD3<Float>(0.22, 1.0, 0.38))
            )
        }

        // —— Shell rim brightens with charge (generic tick applies style next) ——
        style.rimIntensity = 0.15 + 1.35 * charge
        style.shellOpacity = min(0.95, 0.76 + 0.08 * charge)

        // Peak flash — brief, reused entity.
        tickSurgeFlash(peakFlash: peakFlash)

        if cfg.reducedMotion {
            hideSurgeMotionLayers()
            return
        }

        tickSurgeRings(life: life, charge: charge, t: t, config: cfg)
        tickSurgeBeads(charge: charge, t: t, config: cfg)
    }

    /// 0→1 charge progress with ease-in and soft release after peak.
    static func surgeChargeCurve(_ life: Float) -> Float {
        if life < 0.78 {
            let u = life / 0.78
            return u * u * (3 - 2 * u) // smoothstep into peak
        }
        if life < 0.88 {
            return 1
        }
        let u = (life - 0.88) / 0.12
        return max(0, 1 - u * u)
    }

    /// Narrow flash window near climax.
    static func surgePeakFlash(_ life: Float) -> Float {
        if life < 0.76 || life > 0.90 { return 0 }
        let mid: Float = 0.82
        let d = abs(life - mid) / 0.06
        return max(0, 1 - d * d)
    }

    private func hideSurgeMotionLayers() {
        for ring in surgeRingEntities { ring.isEnabled = false }
        for bead in surgeBeadEntities { bead.isEnabled = false }
        surgeFlashEntity?.isEnabled = false
    }

    private func tickSurgeFlash(peakFlash: Float) {
        guard let flash = surgeFlashEntity else { return }
        if peakFlash <= 0.001 {
            flash.isEnabled = false
            return
        }
        flash.isEnabled = true
        let alpha = min(0.72, peakFlash * 0.72)
        var mat = UnlitMaterial(color: UIColor(red: 1.0, green: 0.96, blue: 0.82, alpha: CGFloat(alpha)))
        mat.blending = .transparent(opacity: .init(floatLiteral: alpha))
        if var model = flash.components[ModelComponent.self] {
            model.materials = [mat]
            flash.components.set(model)
        }
        let s = 1.0 + 0.18 * peakFlash
        flash.scale = SIMD3(repeating: s)
    }

    private func tickSurgeRings(life: Float, charge: Float, t: Float, config: SurgeChargeConfig) {
        guard surgeRingEntities.count == surgeRingMaterials.count,
              !surgeRingEntities.isEmpty else { return }

        let ellipses: [SIMD3<Float>] = [
            SIMD3(1.05, 0.92, 1.00),
            SIMD3(0.94, 1.06, 1.00),
            SIMD3(1.08, 0.90, 1.00),
            SIMD3(0.98, 1.03, 1.02)
        ]
        let arcs: [Float] = [0.28, 0.22, 0.30, 0.24]
        let yawSpeeds: [Float] = [0.55, -0.42, 0.38, -0.50]
        let phaseOff: [Float] = [0.0, 0.22, 0.44, 0.66]

        for i in 0..<surgeRingEntities.count {
            // Stagger so rings don't stack into one band.
            let localCharge = Self.surgeChargeCurve(Self.frac(life + phaseOff[i % phaseOff.count] * 0.12))
            let scale = config.ringOuterScale
                + (config.ringInnerScale - config.ringOuterScale) * localCharge
            let fadeIn = Self.smoothstep(0.0, 0.12, life)
            let fadeOut = 1 - Self.smoothstep(0.90, 1.0, life)
            let opacity = 0.55 * fadeIn * fadeOut * (0.45 + 0.55 * charge)

            var mat = surgeRingMaterials[i]
            CelEnergyMaterial.applyAirwaveBurstParameters(
                &mat,
                baseColor: EnergySphereStyle.surgeRingFill,
                edgeColor: EnergySphereStyle.surgeRingEdge,
                opacity: max(0, opacity),
                arcCoverage: arcs[i % arcs.count],
                softLip: 0.09,
                dissolvePhase: Self.frac(t * 0.12 + phaseOff[i % phaseOff.count])
            )
            surgeRingMaterials[i] = mat

            let ring = surgeRingEntities[i]
            ring.isEnabled = true
            if var model = ring.components[ModelComponent.self] {
                model.materials = [mat]
                ring.components.set(model)
            }
            ring.scale = ellipses[i % ellipses.count] * scale
            ring.orientation = simd_quatf(
                angle: t * yawSpeeds[i % yawSpeeds.count],
                axis: normalize(SIMD3<Float>(0.12, 1, 0.1))
            )
        }
    }

    private func tickSurgeBeads(charge: Float, t: Float, config: SurgeChargeConfig) {
        guard !surgeBeadEntities.isEmpty else { return }
        let radius = config.beadOuterRadius
            + (config.beadInnerRadius - config.beadOuterRadius) * charge
        // Angular speed ramps hard near peak → energy feel.
        let turnRate = config.beadTurns * (0.55 + 1.6 * charge * charge)
        let angleBase = t * turnRate * (2 * Float.pi) / max(0.8, config.cycleDuration)

        for i in 0..<surgeBeadEntities.count {
            let bead = surgeBeadEntities[i]
            bead.isEnabled = true
            let phase = surgeBeadPhases[i]
            let tilt = surgeBeadTilts[i]
            let az = angleBase + phase * 2 * Float.pi
            let x = cos(az) * radius
            let y = sin(az * 0.55 + phase * 3.1) * radius * 0.22
            let z = sin(az) * radius
            // Tilt orbital plane around X (same language as helix gather).
            let ct = cos(tilt), st = sin(tilt)
            bead.position = SIMD3(x, y * ct - z * st, y * st + z * ct)
            let beadScale = 0.85 + 0.55 * charge
            bead.scale = SIMD3(repeating: beadScale)
        }
    }
}
