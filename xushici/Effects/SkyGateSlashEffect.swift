//
//  SkyGateSlashEffect.swift
//  xushici
//
//  挥手一剑开天门 — far-field white slash → rift → sky gate front→back → fade.
//  Hand tracking is external; call `triggerSlash(swingDirection:speed:)`.
//
//  Spec
//  ----
//  Trigger: EffectID.skyGateSlash + triggerSlash / mock auto
//  Owner: SkyGateSlashEffect (SkyGateSlashController)
//  Duration: flash ~0.07s + open ~0.65s + fade ~0.55s
//  Meaning: cinematic far slash that opens a sky gate
//  Silhouette: long ~168° equidistant arc + gate pushes front→back + dim dome
//  Color: HDR white slash > ice rift lips > pale gate > environment dim
//  Cap: 1 slash mesh, 1 gate, 1 dimmer, 1 portal (reused)
//  Cleanup: teardown / idle reset idempotent; re-trigger blocked while playing
//  Reduced motion: brief white arc only
//

import RealityKit
import SwiftUI
import UIKit
import simd

@MainActor
final class SkyGateSlashEffect {
    var config: SkyGateSlashConfig

    private var root: Entity?
    private var stageRoot: Entity?
    private var slashEntity: ModelEntity?
    private var slashMaterial: ShaderGraphMaterial?
    private var gateRoot: Entity?
    private var portalEntity: ModelEntity?
    private var portalMaterial: ShaderGraphMaterial?
    private var dimmerEntity: ModelEntity?
    private var dimmerMat: UnlitMaterial = UnlitMaterial(color: .black)
    private var bloomLight: Entity?

    private var isBuilt = false
    private var isPlaying = false
    private var phase: Phase = .idle
    private var phaseElapsed: Float = 0
    private var flashDur: Float = 0.07
    private var idleElapsed: Float = 0
    private var mockIndex: Int = 0

    private var activeProgress: Float = 0
    private var activeSplit: Float = 0
    private var activeOpacity: Float = 0
    private var activeEmissive: Float = 0
    private var dimOpacity: Float = 0
    private var gateReveal: Float = 0

    private enum Phase {
        case idle
        case flash
        case open
        case fade
    }

    init(config: SkyGateSlashConfig = .default) {
        self.config = config
    }

    // MARK: - Lifecycle

    func build(into content: RealityViewContent) {
        teardown()
        let cfg = config.clamped()
        config = cfg

        let root = Entity()
        root.name = "SkyGateSlashRoot"
        content.add(root)
        self.root = root

        Task { @MainActor in
            await assemble(on: root, cfg: cfg)
        }
    }

    func teardown() {
        root?.removeFromParent()
        root = nil
        stageRoot = nil
        slashEntity = nil
        slashMaterial = nil
        gateRoot = nil
        portalEntity = nil
        portalMaterial = nil
        dimmerEntity = nil
        bloomLight = nil
        isBuilt = false
        isPlaying = false
        phase = .idle
        phaseElapsed = 0
        idleElapsed = 0
        resetVisualsToIdle()
    }

    func tick(deltaTime: Float) {
        guard isBuilt else { return }
        let dt = max(0, min(deltaTime, 0.05))
        let cfg = config.clamped()
        config = cfg

        switch phase {
        case .idle:
            idleElapsed += dt
            applyIdlePose(cfg: cfg)
            if cfg.mockAutoTrigger, idleElapsed >= cfg.mockCycleGap {
                let dir = mockSwingDirection(index: mockIndex)
                mockIndex &+= 1
                _ = triggerSlash(swingDirection: dir, speed: 1.2 + Float(mockIndex % 3) * 0.35)
            }

        case .flash:
            phaseElapsed += dt
            let u = min(1, phaseElapsed / max(0.001, flashDur))
            // Snap progress across the arc.
            activeProgress = easeOutCubic(u)
            activeSplit = 0
            activeOpacity = 1
            activeEmissive = cfg.emissivePeak * (0.85 + 0.15 * u)
            dimOpacity = cfg.reducedMotion ? 0 : cfg.dimPeakOpacity * smoothstep(0, 0.55, u) * 0.55
            gateReveal = 0
            pushMaterials(cfg: cfg)
            if u >= 1 {
                if cfg.reducedMotion {
                    enterFade()
                } else {
                    phase = .open
                    phaseElapsed = 0
                }
            }

        case .open:
            phaseElapsed += dt
            let u = min(1, phaseElapsed / max(0.001, cfg.openDuration))
            let e = easeOutCubic(u)
            activeProgress = 1
            activeSplit = e
            activeOpacity = 1
            activeEmissive = cfg.emissivePeak * (1.0 - 0.25 * e)
            dimOpacity = cfg.dimPeakOpacity * (0.55 + 0.45 * e)
            gateReveal = e
            updateGatePose(reveal: gateReveal, cfg: cfg)
            pushMaterials(cfg: cfg)
            if u >= 1 {
                enterFade()
            }

        case .fade:
            phaseElapsed += dt
            let u = min(1, phaseElapsed / max(0.001, cfg.fadeDuration))
            let e = easeInCubic(u)
            activeProgress = 1
            activeSplit = max(0, 1 - e * 0.35)
            activeOpacity = 1 - e
            activeEmissive = cfg.emissivePeak * (1 - e) * 0.6
            dimOpacity = cfg.dimPeakOpacity * (1 - e)
            gateReveal = max(0, 1 - e)
            updateGatePose(reveal: gateReveal, cfg: cfg)
            pushMaterials(cfg: cfg)
            if u >= 1 {
                phase = .idle
                isPlaying = false
                phaseElapsed = 0
                idleElapsed = 0
                resetVisualsToIdle()
                applyIdlePose(cfg: cfg)
            }
        }
    }

    // MARK: - External trigger (hand module)

    /// Start one slash cycle. Returns `false` if a cycle is already playing (no re-entry).
    @discardableResult
    func triggerSlash(swingDirection: SIMD3<Float>, speed: Float) -> Bool {
        guard isBuilt, !isPlaying else { return false }
        let cfg = config.clamped()
        config = cfg

        alignStage(to: swingDirection)
        flashDur = cfg.flashDuration(forSpeed: speed)
        isPlaying = true
        phase = .flash
        phaseElapsed = 0
        idleElapsed = 0
        activeProgress = 0
        activeSplit = 0
        activeOpacity = 1
        activeEmissive = cfg.emissivePeak
        dimOpacity = 0
        gateReveal = 0
        updateGatePose(reveal: 0, cfg: cfg)
        pushMaterials(cfg: cfg)
        slashEntity?.isEnabled = true
        return true
    }

    // MARK: - Assemble

    private func assemble(on root: Entity, cfg: SkyGateSlashConfig) async {
        guard self.root === root else { return }
        do {
            var slashMat = try await SkyGateSlashMaterial.makeSlashRift()
            SkyGateSlashMaterial.apply(
                &slashMat,
                progress: 0,
                splitOpen: 0,
                coreSharpness: cfg.coreSharpness,
                emissiveIntensity: 0,
                opacity: 0
            )
            slashMaterial = slashMat

            var portalMat = try await SkyGateSlashMaterial.makePortalGlow()
            SkyGateSlashMaterial.applyPortal(&portalMat, opacity: 0, intensity: 1)
            portalMaterial = portalMat

            let stage = Entity()
            stage.name = "SkyGateStage"
            root.addChild(stage)
            stageRoot = stage

            let arcMesh = try SkyGateSlashMeshFactory.makeSlashArc(
                radius: cfg.slashRadius,
                arcDegrees: cfg.arcDegrees,
                halfWidth: cfg.ribbonHalfWidth,
                camberFraction: cfg.camberFraction,
                segments: cfg.arcSegments,
                stageHeight: cfg.stageHeight
            )
            let slash = ModelEntity(mesh: arcMesh, materials: [slashMat])
            slash.name = "SlashArc"
            slash.isEnabled = false
            stage.addChild(slash)
            slashEntity = slash

            let gateBundle = SkyGateSlashMeshFactory.makeSkyGate(
                width: cfg.gateWidth,
                height: cfg.gateHeight,
                portalMaterial: portalMat
            )
            stage.addChild(gateBundle.root)
            gateRoot = gateBundle.root
            portalEntity = gateBundle.portal
            updateGatePose(reveal: 0, cfg: cfg)

            // Inward-facing dark dome — environment contrast without near-eye flash.
            dimmerMat = makeUnlit(.black, opacity: 0)
            dimmerMat.faceCulling = .front
            let dimmer = ModelEntity(
                mesh: .generateSphere(radius: 38),
                materials: [dimmerMat]
            )
            dimmer.name = "EnvDimmer"
            dimmer.isEnabled = false
            root.addChild(dimmer)
            dimmerEntity = dimmer

            let lightHost = Entity()
            lightHost.name = "SlashBloomLight"
            lightHost.position = SIMD3(0, cfg.stageHeight, -cfg.slashRadius * 0.92)
            let light = PointLightComponent(
                color: .white,
                intensity: 0,
                attenuationRadius: 40
            )
            lightHost.components.set(light)
            stage.addChild(lightHost)
            bloomLight = lightHost

            isBuilt = true
            phase = .idle
            idleElapsed = cfg.mockCycleGap * 0.65
        } catch {
            print("SkyGateSlashEffect: assemble failed — \(error)")
            isBuilt = false
        }
    }

    // MARK: - Pose / materials

    private func alignStage(to swingDirection: SIMD3<Float>) {
        guard let stage = stageRoot else { return }
        var dir = swingDirection
        if simd_length_squared(dir) < 1e-8 {
            dir = SIMD3(1, 0.15, 0)
        }
        dir = simd_normalize(dir)

        // Yaw so slash plane faces roughly forward; roll follows swing tilt.
        let flat = SIMD3(dir.x, 0, dir.z)
        let flatLen = simd_length(flat)
        let yaw: Float = flatLen > 1e-5 ? atan2(dir.x, -dir.z) * 0.15 : 0
        let roll = atan2(dir.y, max(flatLen, 1e-5))
        // Keep slash mostly frontal; roll conveys swingDirection.
        let qYaw = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
        let qRoll = simd_quatf(angle: roll * 0.85, axis: SIMD3(0, 0, 1))
        stage.orientation = qYaw * qRoll
    }

    private func updateGatePose(reveal: Float, cfg: SkyGateSlashConfig) {
        guard let gate = gateRoot else { return }
        let r = max(0, min(1, reveal))
        let e = easeOutCubic(r)
        // Front → back: emerge near the slash, settle deeper into the far field.
        let z = -mix(cfg.gateStartDistance, cfg.gateDistance, e)
        // Keep vertical seat stable (no bottom-up rise); portal roughly eye-framed.
        let y = cfg.stageHeight - cfg.gateHeight * 0.45
        let s = mix(0.72, 1.0, e)
        gate.position = SIMD3(0, y, z)
        gate.scale = SIMD3(repeating: s)
        gate.isEnabled = r > 0.01 && !cfg.reducedMotion
    }

    private func pushMaterials(cfg: SkyGateSlashConfig) {
        if var mat = slashMaterial {
            SkyGateSlashMaterial.apply(
                &mat,
                progress: activeProgress,
                splitOpen: cfg.reducedMotion ? 0 : activeSplit,
                coreSharpness: cfg.coreSharpness,
                emissiveIntensity: activeEmissive,
                opacity: activeOpacity
            )
            slashMaterial = mat
            slashEntity?.model?.materials = [mat]
            slashEntity?.isEnabled = activeOpacity > 0.02 && activeProgress > 0.001
        }

        if var pMat = portalMaterial {
            let pOp = cfg.reducedMotion ? 0 : activeSplit * activeOpacity * 0.9
            SkyGateSlashMaterial.applyPortal(&pMat, opacity: pOp, intensity: 0.85 + 0.4 * activeSplit)
            portalMaterial = pMat
            portalEntity?.model?.materials = [pMat]
        }

        setOpacity(&dimmerMat, on: dimmerEntity, dimOpacity)
        dimmerEntity?.isEnabled = dimOpacity > 0.02

        if var light = bloomLight?.components[PointLightComponent.self] {
            light.intensity = activeEmissive * activeOpacity * 85_000
            bloomLight?.components.set(light)
        }
    }

    private func applyIdlePose(cfg: SkyGateSlashConfig) {
        activeProgress = 0
        activeSplit = 0
        activeOpacity = 0
        activeEmissive = 0
        dimOpacity = 0
        gateReveal = 0
        updateGatePose(reveal: 0, cfg: cfg)
        pushMaterials(cfg: cfg)
        slashEntity?.isEnabled = false
    }

    private func resetVisualsToIdle() {
        activeProgress = 0
        activeSplit = 0
        activeOpacity = 0
        activeEmissive = 0
        dimOpacity = 0
        gateReveal = 0
    }

    private func enterFade() {
        phase = .fade
        phaseElapsed = 0
    }

    private func mockSwingDirection(index: Int) -> SIMD3<Float> {
        let table: [SIMD3<Float>] = [
            SIMD3(1, 0.05, 0),
            SIMD3(0.85, 0.45, 0.1),
            SIMD3(0.9, -0.35, 0),
            SIMD3(-1, 0.2, 0.05)
        ]
        return table[index % table.count]
    }

    // MARK: - Helpers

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

private func easeOutCubic(_ t: Float) -> Float {
    let u = 1 - max(0, min(1, t))
    return 1 - u * u * u
}

private func easeInCubic(_ t: Float) -> Float {
    let u = max(0, min(1, t))
    return u * u * u
}
