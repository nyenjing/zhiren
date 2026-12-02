//
//  ForceShockwaveBloomEffect.swift
//  xushici
//
//  3D force shockwave: telegraph crush → fullscreen B/W flash → expanding rings
//  + soft bloom (glow shells + PointLight spike). Auto-loops while immersive.
//
//  Spec
//  ----
//  Trigger: EffectID.forceShockwaveBloom open
//  Owner: ForceShockwaveBloomEffect
//  Duration: burstDuration (default 2.6s) + cycleGap
//  Meaning: AOE contact / knockback pulse
//  Silhouette: head flash + white core + ≤3 rings + soft bloom shells
//  Color: white flash > cold bloom > silver ring > black crush
//  Cap: rings≤3, debris≤20, flash×1, glow×2, light×1 (pooled/reused)
//  Cleanup: resetBurst / teardown idempotent
//  Reduced motion: white flash + single ring fade
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class ForceShockwaveBloomEffect {
    static let impactWorld = SIMD3<Float>(0, 1.25, -0.85)

    var config: ForceShockwaveBloomConfig

    private var root: Entity?
    private var impactRoot: Entity?
    private var flashRoot: Entity?
    private var isBuilt = false

    private var coreEntity: ModelEntity?
    private var coreMat: UnlitMaterial = UnlitMaterial(color: .white)
    private var glowInner: ModelEntity?
    private var glowOuter: ModelEntity?
    private var glowInnerMat: UnlitMaterial = UnlitMaterial(color: .white)
    private var glowOuterMat: UnlitMaterial = UnlitMaterial(color: .white)
    private var bloomLightEntity: Entity?

    private var ringEntities: [ModelEntity] = []
    private var ringMats: [UnlitMaterial] = []
    private var ringTilts: [simd_quatf] = []

    private var debrisEntities: [ModelEntity] = []
    private var debrisMats: [UnlitMaterial] = []
    private var debrisDirs: [SIMD3<Float>] = []
    private var debrisSpeeds: [Float] = []

    private var flashEntity: ModelEntity?
    private var flashMat: UnlitMaterial = UnlitMaterial(color: .white)

    private var phaseElapsed: Float = 0
    private var inGap = false
    private var gapElapsed: Float = 0

    init(config: ForceShockwaveBloomConfig = .default) {
        self.config = config
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "ForceShockwaveBloomRoot"

        let impact = Entity()
        impact.name = "ShockImpact"
        impact.position = Self.impactWorld
        root.addChild(impact)
        impactRoot = impact

        assembleImpact(on: impact, cfg: cfg)
        assembleFlash(into: root, cfg: cfg)

        content.add(root)
        self.root = root
        isBuilt = true
        resetBurst(startInGap: false)
    }

    func teardown() {
        flashRoot?.removeFromParent()
        root?.removeFromParent()
        root = nil
        impactRoot = nil
        flashRoot = nil
        coreEntity = nil
        glowInner = nil
        glowOuter = nil
        bloomLightEntity = nil
        flashEntity = nil
        ringEntities.removeAll(keepingCapacity: true)
        ringMats.removeAll(keepingCapacity: true)
        ringTilts.removeAll(keepingCapacity: true)
        debrisEntities.removeAll(keepingCapacity: true)
        debrisMats.removeAll(keepingCapacity: true)
        debrisDirs.removeAll(keepingCapacity: true)
        debrisSpeeds.removeAll(keepingCapacity: true)
        phaseElapsed = 0
        gapElapsed = 0
        inGap = false
        isBuilt = false
    }

    func tick(deltaTime: Float) {
        guard isBuilt else { return }
        let dt = max(0, min(deltaTime, 0.05))
        let cfg = config.clamped()
        config = cfg

        if inGap {
            gapElapsed += dt
            applyIdlePose(cfg: cfg)
            if gapElapsed >= cfg.cycleGap {
                resetBurst(startInGap: false)
            }
            return
        }

        phaseElapsed += dt
        let t = min(1, phaseElapsed / max(0.001, cfg.burstDuration))
        applyBurst(t: t, cfg: cfg)

        if t >= 1 {
            inGap = true
            gapElapsed = 0
            applyIdlePose(cfg: cfg)
        }
    }

    // MARK: - Assemble

    private func assembleImpact(on parent: Entity, cfg: ForceShockwaveBloomConfig) {
        // White impact core.
        coreMat = makeUnlit(.white, opacity: 0)
        let core = ModelEntity(
            mesh: .generateSphere(radius: 0.045),
            materials: [coreMat]
        )
        core.name = "ShockCore"
        core.isEnabled = false
        parent.addChild(core)
        coreEntity = core

        // Soft bloom shells (fake bloom readable at distance).
        glowInnerMat = makeUnlit(UIColor(white: 1.0, alpha: 1), opacity: 0)
        let gIn = ModelEntity(
            mesh: .generateSphere(radius: 0.11),
            materials: [glowInnerMat]
        )
        gIn.name = "BloomInner"
        gIn.isEnabled = false
        parent.addChild(gIn)
        glowInner = gIn

        glowOuterMat = makeUnlit(UIColor(red: 0.82, green: 0.88, blue: 1.0, alpha: 1), opacity: 0)
        let gOut = ModelEntity(
            mesh: .generateSphere(radius: 0.22),
            materials: [glowOuterMat]
        )
        gOut.name = "BloomOuter"
        gOut.isEnabled = false
        parent.addChild(gOut)
        glowOuter = gOut

        let lightHost = Entity()
        lightHost.name = "BloomLight"
        let light = PointLightComponent(
            color: .white,
            intensity: cfg.bloomIdleIntensity,
            attenuationRadius: cfg.bloomAttenuation
        )
        lightHost.components.set(light)
        parent.addChild(lightHost)
        bloomLightEntity = lightHost

        // Expanding rings — thin torus tubes, reused each burst.
        ringEntities.removeAll(keepingCapacity: true)
        ringMats.removeAll(keepingCapacity: true)
        ringTilts.removeAll(keepingCapacity: true)
        let tilts: [simd_quatf] = [
            simd_quatf(angle: 0, axis: SIMD3(1, 0, 0)),
            simd_quatf(angle: 0.38, axis: SIMD3(1, 0, 0.35)),
            simd_quatf(angle: -0.32, axis: SIMD3(0.2, 0, 1))
        ]
        let ringMesh = Self.makeRingMesh(majorRadius: 1.0, minorRadius: 0.018)
        for i in 0..<cfg.ringCount {
            let mat = makeUnlit(UIColor(white: 0.92, alpha: 1), opacity: 0)
            let ring = ModelEntity(mesh: ringMesh, materials: [mat])
            ring.name = "ShockRing_\(i)"
            ring.isEnabled = false
            ring.orientation = tilts[i % tilts.count]
            parent.addChild(ring)
            ringEntities.append(ring)
            ringMats.append(mat)
            ringTilts.append(tilts[i % tilts.count])
        }

        guard !cfg.reducedMotion else { return }

        // Debris sparks — pooled, reseeded each burst.
        debrisEntities.removeAll(keepingCapacity: true)
        debrisMats.removeAll(keepingCapacity: true)
        debrisDirs.removeAll(keepingCapacity: true)
        debrisSpeeds.removeAll(keepingCapacity: true)
        seedDebrisDirections(count: cfg.debrisCount)
        for i in 0..<cfg.debrisCount {
            let mat = makeUnlit(.white, opacity: 0)
            let speck = ModelEntity(
                mesh: .generateSphere(radius: 0.008),
                materials: [mat]
            )
            speck.name = "Debris_\(i)"
            speck.isEnabled = false
            parent.addChild(speck)
            debrisEntities.append(speck)
            debrisMats.append(mat)
        }
    }

    private func assembleFlash(into root: Entity, cfg: ForceShockwaveBloomConfig) {
        let flashAnchor = Entity()
        flashAnchor.name = "ShockFlashHead"
        flashAnchor.components.set(AnchoringComponent(.head))

        flashMat = makeUnlit(.white, opacity: 0)
        let plane = ModelEntity(
            mesh: .generatePlane(width: cfg.flashPlaneWidth, height: cfg.flashPlaneHeight),
            materials: [flashMat]
        )
        plane.name = "FullscreenFlash"
        plane.position = SIMD3(0, 0, -cfg.flashDistance)
        // Face the wearer (plane default faces +Z; flip toward head).
        plane.orientation = simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0))
        plane.isEnabled = false
        flashAnchor.addChild(plane)

        root.addChild(flashAnchor)
        flashRoot = flashAnchor
        flashEntity = plane
    }

    // MARK: - Burst drive

    private func resetBurst(startInGap: Bool) {
        phaseElapsed = 0
        gapElapsed = 0
        inGap = startInGap
        if !config.reducedMotion {
            seedDebrisDirections(count: config.clamped().debrisCount)
        }
    }

    private func applyIdlePose(cfg: ForceShockwaveBloomConfig) {
        setOpacity(&coreMat, on: coreEntity, 0)
        setOpacity(&glowInnerMat, on: glowInner, 0)
        setOpacity(&glowOuterMat, on: glowOuter, 0)
        setOpacity(&flashMat, on: flashEntity, 0)
        coreEntity?.isEnabled = false
        glowInner?.isEnabled = false
        glowOuter?.isEnabled = false
        flashEntity?.isEnabled = false
        for i in ringEntities.indices {
            setOpacity(&ringMats[i], on: ringEntities[i], 0)
            ringEntities[i].isEnabled = false
        }
        for i in debrisEntities.indices {
            setOpacity(&debrisMats[i], on: debrisEntities[i], 0)
            debrisEntities[i].isEnabled = false
        }
        if var light = bloomLightEntity?.components[PointLightComponent.self] {
            light.intensity = cfg.bloomIdleIntensity
            bloomLightEntity?.components.set(light)
        }
    }

    private func applyBurst(t: Float, cfg: ForceShockwaveBloomConfig) {
        if cfg.reducedMotion {
            applyReduced(t: t, cfg: cfg)
            return
        }

        // Timeline (normalized):
        // 0.00–0.14 telegraph black crush + core compress
        // 0.14–0.22 white punch + bloom peak + ring birth
        // 0.22–0.78 expand (force ease-out)
        // 0.78–1.00 linger fade
        let black = telegraphBlack(t)
        let white = contactWhite(t)
        let bloom = bloomEnvelope(t)
        let expandU = expandPhase(t)

        // Fullscreen flash: black then white (mutually weighted).
        let flashAlpha = max(black * 0.72, white * 0.95)
        let flashColor: UIColor = white >= black * 0.85
            ? UIColor(white: 1.0, alpha: 1)
            : UIColor(white: 0.0, alpha: 1)
        flashMat = makeUnlit(flashColor, opacity: flashAlpha)
        flashEntity?.model?.materials = [flashMat]
        flashEntity?.isEnabled = flashAlpha > 0.01

        // Core punch.
        let coreAlpha = max(white * 1.0, smoothstep(0.08, 0.18, t) * (1 - smoothstep(0.45, 0.85, t)) * 0.55)
        let coreScale: Float = t < 0.14
            ? mix(1.15, 0.55, t / 0.14)
            : mix(0.55, 1.85, min(1, (t - 0.14) / 0.12)) * (1 - 0.35 * smoothstep(0.35, 0.9, t))
        setOpacity(&coreMat, on: coreEntity, coreAlpha)
        coreEntity?.scale = SIMD3(repeating: max(0.05, coreScale))
        coreEntity?.isEnabled = coreAlpha > 0.02

        // Soft bloom shells.
        setOpacity(&glowInnerMat, on: glowInner, bloom * 0.55)
        setOpacity(&glowOuterMat, on: glowOuter, bloom * 0.28)
        glowInner?.scale = SIMD3(repeating: 1.0 + bloom * 1.4)
        glowOuter?.scale = SIMD3(repeating: 1.0 + bloom * 2.1)
        glowInner?.isEnabled = bloom > 0.02
        glowOuter?.isEnabled = bloom > 0.02

        if var light = bloomLightEntity?.components[PointLightComponent.self] {
            light.intensity = mix(cfg.bloomIdleIntensity, cfg.bloomPeakIntensity, bloom)
            light.color = UIColor(white: 1.0, alpha: 1)
            bloomLightEntity?.components.set(light)
        }

        // Rings — staggered, ease-out expand for weight.
        let force = easeOutExpo(expandU)
        for i in ringEntities.indices {
            let delay = Float(i) * 0.07
            let local = max(0, min(1, (expandU - delay) / max(0.001, 1 - delay)))
            let u = easeOutExpo(local)
            let radius = mix(cfg.ringStartRadius, cfg.ringEndRadius, u)
            // Keep tube thickness readable as ring grows (scale major only via uniform scale on unit ring).
            ringEntities[i].scale = SIMD3(radius, radius, radius)
            ringEntities[i].orientation = ringTilts[i]

            let fadeIn = smoothstep(0.0, 0.12, local)
            let fadeOut = 1 - smoothstep(0.55, 1.0, local)
            let edgeBoost: Float = i == 0 ? 0.95 : (i == 1 ? 0.7 : 0.5)
            let alpha = fadeIn * fadeOut * edgeBoost * (0.55 + 0.45 * (1 - u))
            let gray = 0.75 + 0.25 * (1 - Float(i) * 0.18)
            ringMats[i] = makeUnlit(UIColor(white: CGFloat(gray), alpha: 1), opacity: alpha)
            ringEntities[i].model?.materials = [ringMats[i]]
            ringEntities[i].isEnabled = alpha > 0.02
        }

        // Debris — ballistic outward after contact.
        let debrisLive = smoothstep(0.14, 0.22, t) * (1 - smoothstep(0.55, 0.95, t))
        let flight = max(0, t - 0.14)
        for i in debrisEntities.indices {
            guard i < debrisDirs.count, i < debrisSpeeds.count else { continue }
            let p = debrisDirs[i] * (debrisSpeeds[i] * flight)
            debrisEntities[i].position = p
            let a = debrisLive * (i % 2 == 0 ? 0.95 : 0.65)
            setOpacity(&debrisMats[i], on: debrisEntities[i], a)
            let s = 0.6 + 0.8 * (1 - flight)
            debrisEntities[i].scale = SIMD3(repeating: s)
            debrisEntities[i].isEnabled = a > 0.02
        }

        _ = force // reserved for future camera shake hook
    }

    private func applyReduced(t: Float, cfg: ForceShockwaveBloomConfig) {
        let flash = pulse(t, peakAt: 0.2, width: 0.18) * 0.85
        flashMat = makeUnlit(.white, opacity: flash)
        flashEntity?.model?.materials = [flashMat]
        flashEntity?.isEnabled = flash > 0.02

        setOpacity(&coreMat, on: coreEntity, flash * 0.7)
        coreEntity?.scale = SIMD3(repeating: 1.0)
        coreEntity?.isEnabled = flash > 0.02

        if let ring = ringEntities.first {
            let mid = mix(cfg.ringStartRadius, cfg.ringEndRadius, 0.45)
            ring.scale = SIMD3(mid, mid, mid)
            let a = pulse(t, peakAt: 0.35, width: 0.45) * 0.55
            ringMats[0] = makeUnlit(UIColor(white: 0.9, alpha: 1), opacity: a)
            ring.model?.materials = [ringMats[0]]
            ring.isEnabled = a > 0.02
        }
        for i in 1..<ringEntities.count {
            ringEntities[i].isEnabled = false
        }
        for d in debrisEntities { d.isEnabled = false }
        glowInner?.isEnabled = false
        glowOuter?.isEnabled = false
        if var light = bloomLightEntity?.components[PointLightComponent.self] {
            light.intensity = cfg.bloomIdleIntensity
            bloomLightEntity?.components.set(light)
        }
    }

    // MARK: - Envelopes

    private func telegraphBlack(_ t: Float) -> Float {
        // Rises into contact, then dies as white takes over.
        let up = smoothstep(0.0, 0.12, t)
        let down = 1 - smoothstep(0.12, 0.26, t)
        return up * down
    }

    private func contactWhite(_ t: Float) -> Float {
        pulse(t, peakAt: 0.17, width: 0.14) * 1.0
            + pulse(t, peakAt: 0.22, width: 0.08) * 0.35
    }

    private func bloomEnvelope(_ t: Float) -> Float {
        // Peaks just after white punch, hangs briefly.
        let attack = smoothstep(0.14, 0.22, t)
        let sustain = 1 - smoothstep(0.35, 0.75, t)
        return attack * sustain
    }

    private func expandPhase(_ t: Float) -> Float {
        smoothstep(0.14, 0.92, t)
    }

    // MARK: - Mesh / helpers

    private func seedDebrisDirections(count: Int) {
        debrisDirs.removeAll(keepingCapacity: true)
        debrisSpeeds.removeAll(keepingCapacity: true)
        guard count > 0 else { return }
        // Deterministic golden-spiral directions (no per-frame alloc / RNG).
        let golden: Float = 2.399_963
        for i in 0..<count {
            let y = 1 - (Float(i) / Float(max(count - 1, 1))) * 2
            let r = sqrt(max(0, 1 - y * y))
            let theta = golden * Float(i)
            let dir = simd_normalize(SIMD3(cos(theta) * r, y * 0.85, sin(theta) * r))
            debrisDirs.append(dir)
            debrisSpeeds.append(1.1 + 0.55 * Float(i % 5) / 4)
        }
    }

    /// Unit-major-radius torus; scale entity to set expand radius.
    private static func makeRingMesh(majorRadius: Float, minorRadius: Float) -> MeshResource {
        let majorSeg = 48
        let minorSeg = 8
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(majorSeg * minorSeg)
        normals.reserveCapacity(majorSeg * minorSeg)

        for i in 0..<majorSeg {
            let u = Float(i) / Float(majorSeg) * 2 * .pi
            let cu = cos(u), su = sin(u)
            let center = SIMD3(cu * majorRadius, 0, su * majorRadius)
            for j in 0..<minorSeg {
                let v = Float(j) / Float(minorSeg) * 2 * .pi
                let cv = cos(v), sv = sin(v)
                let normal = SIMD3(cu * cv, sv, su * cv)
                let pos = center + normal * minorRadius
                positions.append(pos)
                normals.append(normal)
            }
        }

        for i in 0..<majorSeg {
            let i0 = i * minorSeg
            let i1 = ((i + 1) % majorSeg) * minorSeg
            for j in 0..<minorSeg {
                let j1 = (j + 1) % minorSeg
                let a = UInt32(i0 + j)
                let b = UInt32(i1 + j)
                let c = UInt32(i1 + j1)
                let d = UInt32(i0 + j1)
                indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }

        var desc = MeshDescriptor(name: "ShockRing")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [desc]))
            ?? MeshResource.generateSphere(radius: majorRadius)
    }

    private func makeUnlit(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var mat = UnlitMaterial(color: color)
        mat.blending = .transparent(opacity: .init(floatLiteral: max(0, min(1, opacity))))
        return mat
    }

    private func setOpacity(_ mat: inout UnlitMaterial, on entity: ModelEntity?, _ opacity: Float) {
        guard let entity else { return }
        mat.blending = .transparent(opacity: .init(floatLiteral: max(0, min(1, opacity))))
        entity.model?.materials = [mat]
    }
}

// MARK: - Math

private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    a + (b - a) * t
}

private func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - e0) / max(0.0001, e1 - e0)))
    return t * t * (3 - 2 * t)
}

private func easeOutExpo(_ t: Float) -> Float {
    if t >= 1 { return 1 }
    if t <= 0 { return 0 }
    return 1 - pow(2, -10 * t)
}

private func pulse(_ t: Float, peakAt: Float, width: Float) -> Float {
    let half = max(0.001, width * 0.5)
    let d = abs(t - peakAt) / half
    return max(0, 1 - d * d)
}
