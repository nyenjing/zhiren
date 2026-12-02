//
//  ImmersiveView.swift
//  xushici
//

import RealityKit
import SwiftUI
import UIKit

/// Non-observable bag so RealityView make can stash entities without re-entrant UI updates.
@MainActor
private final class ImmersiveSessionBox {
    var orbitField: OrbitSoftRepulsionField?
    var energySphere: AnimeEnergySphereEffect?
    var spaceCut: SpaceCutSlashEffect?
    var crescentBlade: CrescentBladeFlashEffect?
    var arcSlash: ArcSlashFlashEffect?
    var fingerSilk: FingerSilkTrailEffect?
    var shockwave: ForceShockwaveBloomEffect?
    var skyGateSlash: SkyGateSlashEffect?
    var heavenSplitter: HeavenSplitterEffect?
    var heavenSplitterFull: HeavenSplitterFullController?
    var heavenSplitterClaude: HeavenSplitterClaudeController?
    var sphereBisect: SphereBisectEffect?
    var enemyMeshPreview: EnemyMeshPreviewEffect?
    var mudraBurst: Entity?
    var worldTransition: WorldTransitionEffect?
    var groundErosion: GroundErosionTransitionEffect?
    /// Prevents make-closure double-entry from tearing down a live floor expand.
    var floorBuildToken: Int = -1

    func reset() {
        orbitField?.teardown()
        orbitField = nil
        energySphere?.teardown()
        energySphere = nil
        spaceCut?.teardown()
        spaceCut = nil
        crescentBlade?.teardown()
        crescentBlade = nil
        arcSlash?.teardown()
        arcSlash = nil
        fingerSilk?.teardown()
        fingerSilk = nil
        shockwave?.teardown()
        shockwave = nil
        skyGateSlash?.teardown()
        skyGateSlash = nil
        heavenSplitter?.teardown()
        heavenSplitter = nil
        heavenSplitterFull?.teardown()
        heavenSplitterFull = nil
        heavenSplitterClaude?.teardown()
        heavenSplitterClaude = nil
        sphereBisect?.teardown()
        sphereBisect = nil
        enemyMeshPreview?.teardown()
        enemyMeshPreview = nil
        mudraBurst?.removeFromParent()
        mudraBurst = nil
        worldTransition?.teardown()
        worldTransition = nil
        groundErosion?.teardown()
        groundErosion = nil
        floorBuildToken = -1
    }
}

struct ImmersiveView: View {
    @Environment(AppModel.self) private var appModel
    @State private var lastHandledFireSequence = 0
    @State private var session = ImmersiveSessionBox()

    private let forwardOffset = SIMD3<Float>(0, 0.02, -0.28)

    private var isEffectSession: Bool {
        appModel.activeEffect != nil
    }

    private var isOrbitSession: Bool {
        appModel.activeEffect == .orbitSoftRepulsion
    }

    private var isSpaceCutSession: Bool {
        appModel.activeEffect == .spaceCutSlash
    }

    private var isCrescentBladeSession: Bool {
        appModel.activeEffect == .crescentBladeFlash
    }

    private var isArcSlashSession: Bool {
        appModel.activeEffect == .arcSlashFlash
    }

    private var isFingerSilkSession: Bool {
        appModel.activeEffect == .fingerSilkTrail
    }

    private var isShockwaveSession: Bool {
        appModel.activeEffect == .forceShockwaveBloom
    }

    private var isSkyGateSlashSession: Bool {
        appModel.activeEffect == .skyGateSlash
    }

    private var isHeavenSplitterSession: Bool {
        appModel.activeEffect == .heavenSplitter
    }

    private var isHeavenSplitterFullSession: Bool {
        appModel.activeEffect == .heavenSplitterFull
    }

    private var isHeavenSplitterClaudeSession: Bool {
        appModel.activeEffect == .heavenSplitterClaude
    }

    private var isSphereBisectSession: Bool {
        appModel.activeEffect == .sphereBisect
    }

    private var energyPersona: EnergySpherePersona? {
        guard let effect = appModel.activeEffect else { return nil }
        return EnergySpherePersona.from(effect: effect)
    }

    var body: some View {
        let position = appModel.handTracking.mudraAnchorPosition
        let fireSequence = appModel.handTracking.fireSequence
        let effect = appModel.activeEffect
        let transitionToken = appModel.worldTransitionToken

        RealityView { content in
            switch effect {
            case .orbitSoftRepulsion:
                session.reset()
                let field = OrbitSoftRepulsionField()
                field.build(into: content)
                session.orbitField = field

            case .animeEnergyAttract, .animeEnergyRepulse,
                 .animeEnergyBerserkAirwaveShell, .animeEnergyHelixGather,
                 .animeEnergyCelStripInhale, .animeEnergyCelTroughStripInhale,
                 .animeEnergyCelNoiseCore,
                 .animeEnergySurgeCharge:
                session.reset()
                if let persona = EnergySpherePersona.from(effect: effect!) {
                    let sphere = AnimeEnergySphereEffect(persona: persona)
                    sphere.build(into: content)
                    session.energySphere = sphere
                }

            case .spaceCutSlash:
                session.reset()
                let cut = SpaceCutSlashEffect(config: .default)
                cut.build(into: content)
                session.spaceCut = cut

            case .crescentBladeFlash:
                session.reset()
                let crescent = CrescentBladeFlashEffect(config: .default)
                crescent.build(into: content)
                session.crescentBlade = crescent

            case .arcSlashFlash:
                session.reset()
                let arc = ArcSlashFlashEffect(config: .default)
                arc.build(into: content)
                session.arcSlash = arc

            case .fingerSilkTrail:
                session.reset()
                let silk = FingerSilkTrailEffect(config: .default)
                silk.build(into: content)
                session.fingerSilk = silk

            case .forceShockwaveBloom:
                session.reset()
                let wave = ForceShockwaveBloomEffect(config: .default)
                wave.build(into: content)
                session.shockwave = wave

            case .skyGateSlash:
                session.reset()
                let slash = SkyGateSlashEffect(config: .default)
                slash.build(into: content)
                session.skyGateSlash = slash

            case .heavenSplitter:
                session.reset()
                let split = HeavenSplitterEffect(config: .default)
                split.build(into: content)
                session.heavenSplitter = split

            case .heavenSplitterFull:
                session.reset()
                let fullSplit = HeavenSplitterFullController(config: .default)
                fullSplit.build(into: content)
                session.heavenSplitterFull = fullSplit

            case .heavenSplitterClaude:
                session.reset()
                let claudeSplit = HeavenSplitterClaudeController(config: .default)
                claudeSplit.build(into: content)
                session.heavenSplitterClaude = claudeSplit

            case .sphereBisect:
                session.reset()
                let bisect = SphereBisectEffect(config: .default)
                bisect.build(into: content)
                session.sphereBisect = bisect

            case .enemyMeshStudy:
                session.reset()
                let study = EnemyMeshPreviewEffect()
                study.build(into: content)
                session.enemyMeshPreview = study

            case .worldTransitionFloor:
                installFloorTransition(into: content)

            case .worldTransitionMaskReveal:
                installMaskRevealTransition(into: content)

            case .worldTransitionGroundErosion:
                installGroundErosionTransition(into: content)

            case .worldTransitionProgressive:
                session.reset()
                let transition = WorldTransitionEffect()
                session.worldTransition = transition
                if appModel.worldTransitionPhase == .completed {
                    transition.buildFullSkybox(into: content)
                } else {
                    transition.buildProgressiveSkybox(into: content)
                }

            case nil:
                session.reset()
                let burst = Entity()
                burst.name = "MudraParticles"
                burst.components.set(Self.makeBlueBurstEmitter())
                content.add(burst)
                session.mudraBurst = burst
            }
        } update: { _ in
            guard !isEffectSession, let burst = session.mudraBurst else { return }

            let hands = position ?? SIMD3<Float>(0, 1.2, -0.45)
            burst.position = hands + forwardOffset

            if fireSequence != lastHandledFireSequence, fireSequence > 0 {
                lastHandledFireSequence = fireSequence
                burstParticles(on: burst)
            }
        }
        .task(id: isOrbitSession) {
            await appModel.handTracking.start()
            if isOrbitSession {
                await runOrbitLoop()
            } else {
                session.orbitField?.teardown()
                session.orbitField = nil
            }
        }
        .task(id: isSpaceCutSession) {
            // Same HandTrackingModel session as mudra / orbit — do not start a second provider.
            await appModel.handTracking.start()
            if isSpaceCutSession {
                await runSpaceCutLoop()
            } else {
                session.spaceCut?.teardown()
                session.spaceCut = nil
            }
        }
        .task(id: isCrescentBladeSession) {
            await appModel.handTracking.start()
            if isCrescentBladeSession {
                await runCrescentBladeLoop()
            } else {
                session.crescentBlade?.teardown()
                session.crescentBlade = nil
            }
        }
        .task(id: isArcSlashSession) {
            if isArcSlashSession {
                await runArcSlashLoop()
            } else {
                session.arcSlash?.teardown()
                session.arcSlash = nil
            }
        }
        .task(id: isFingerSilkSession) {
            await appModel.handTracking.start()
            if isFingerSilkSession {
                await runFingerSilkLoop()
            } else {
                session.fingerSilk?.teardown()
                session.fingerSilk = nil
            }
        }
        .task(id: isShockwaveSession) {
            if isShockwaveSession {
                await runShockwaveLoop()
            } else {
                session.shockwave?.teardown()
                session.shockwave = nil
            }
        }
        .task(id: isSkyGateSlashSession) {
            if isSkyGateSlashSession {
                await runSkyGateSlashLoop()
            } else {
                session.skyGateSlash?.teardown()
                session.skyGateSlash = nil
            }
        }
        .task(id: isHeavenSplitterSession) {
            if isHeavenSplitterSession {
                await runHeavenSplitterLoop()
            } else {
                session.heavenSplitter?.teardown()
                session.heavenSplitter = nil
            }
        }
        .task(id: isHeavenSplitterFullSession) {
            if isHeavenSplitterFullSession {
                await runHeavenSplitterFullLoop()
            } else {
                session.heavenSplitterFull?.teardown()
                session.heavenSplitterFull = nil
            }
        }
        .onChange(of: appModel.heavenSplitterFullTriggerToken) { _, _ in
            guard isHeavenSplitterFullSession else { return }
            _ = session.heavenSplitterFull?.triggerSlash(forceRestart: true)
        }
        .task(id: isHeavenSplitterClaudeSession) {
            if isHeavenSplitterClaudeSession {
                await runHeavenSplitterClaudeLoop()
            } else {
                session.heavenSplitterClaude?.teardown()
                session.heavenSplitterClaude = nil
            }
        }
        .onChange(of: appModel.heavenSplitterClaudeTriggerToken) { _, _ in
            guard isHeavenSplitterClaudeSession else { return }
            session.heavenSplitterClaude?.triggerSlash()
        }
        .task(id: isSphereBisectSession) {
            if isSphereBisectSession {
                await runSphereBisectLoop()
            } else {
                session.sphereBisect?.teardown()
                session.sphereBisect = nil
            }
        }
        .task(id: energyPersona?.rawValue ?? "none") {
            if energyPersona != nil {
                await runEnergySphereLoop()
            } else {
                session.energySphere?.teardown()
                session.energySphere = nil
            }
        }
        .task(id: transitionToken) {
            guard appModel.activeEffect == .worldTransitionProgressive else { return }
            guard appModel.worldTransitionPhase == .running else { return }
            try? await Task.sleep(for: .milliseconds(350))
            for _ in 0..<30 where session.worldTransition == nil {
                try? await Task.sleep(for: .milliseconds(33))
            }
            session.worldTransition?.runProgressiveRamp { style in
                if style is FullImmersionStyle {
                    appModel.completeToFullImmersion()
                    appModel.markWorldTransitionCompleted()
                } else {
                    appModel.immersionStyle = style
                }
            }
        }
        .onDisappear {
            session.reset()
            lastHandledFireSequence = 0
        }
    }

    /// Idempotent install: skip if this token already built; resume from AppModel progress on remount.
    private func installFloorTransition(into content: RealityViewContent) {
        let token = appModel.worldTransitionToken

        if session.floorBuildToken == token, session.worldTransition?.isBuilt == true {
            session.worldTransition?.attachIfNeeded(into: content)
            return
        }

        if appModel.worldTransitionPhase == .completed {
            session.worldTransition?.teardown()
            let transition = WorldTransitionEffect()
            session.worldTransition = transition
            session.floorBuildToken = token
            transition.buildCompletedFeetSkybox(into: content)
            return
        }

        let progress = appModel.floorExpandProgress
        session.worldTransition?.teardown()
        let transition = WorldTransitionEffect()
        session.worldTransition = transition
        session.floorBuildToken = token

        transition.buildFeetRadialReveal(
            into: content,
            startProgress: progress,
            onProgress: { p in
                appModel.floorExpandProgress = p
            },
            onFinished: {
                // Stay .mixed — coverage itself is the end state (no promote / style flash).
                appModel.markWorldTransitionCompleted()
            }
        )
    }

    /// Ground erosion D (Step 1): feet marker + veil + request mixed→full + preloaded world.
    private func installGroundErosionTransition(into content: RealityViewContent) {
        let token = appModel.worldTransitionToken

        if session.floorBuildToken == token, session.groundErosion?.isBuilt == true {
            session.groundErosion?.attachIfNeeded(into: content)
            return
        }

        if appModel.worldTransitionPhase == .completed {
            session.groundErosion?.teardown()
            let effect = GroundErosionTransitionEffect()
            session.groundErosion = effect
            session.floorBuildToken = token
            effect.buildCompleted(into: content)
            return
        }

        let progress = appModel.floorExpandProgress
        session.groundErosion?.teardown()
        let effect = GroundErosionTransitionEffect()
        session.groundErosion = effect
        session.floorBuildToken = token

        effect.buildAndRun(
            into: content,
            startProgress: progress,
            speedMultiplier: appModel.groundErosionSpeedMultiplier,
            currentStyle: { appModel.immersionStyle },
            applyStyle: { style in
                if style is FullImmersionStyle {
                    appModel.completeToFullImmersion()
                } else {
                    appModel.immersionStyle = style
                }
            },
            onProgress: { p in
                appModel.floorExpandProgress = p
            },
            onFinished: {
                appModel.completeToFullImmersion()
                appModel.markWorldTransitionCompleted()
            }
        )
    }

    /// Mask reveal C: full world preloaded; only the portal aperture animates.
    private func installMaskRevealTransition(into content: RealityViewContent) {
        let token = appModel.worldTransitionToken

        if session.floorBuildToken == token, session.worldTransition?.isBuilt == true {
            session.worldTransition?.attachIfNeeded(into: content)
            return
        }

        if appModel.worldTransitionPhase == .completed {
            session.worldTransition?.teardown()
            let transition = WorldTransitionEffect()
            session.worldTransition = transition
            session.floorBuildToken = token
            transition.buildCompletedMaskReveal(into: content)
            return
        }

        let progress = appModel.floorExpandProgress
        session.worldTransition?.teardown()
        let transition = WorldTransitionEffect()
        session.worldTransition = transition
        session.floorBuildToken = token

        transition.buildPortalMaskReveal(
            into: content,
            startProgress: progress,
            onProgress: { p in
                appModel.floorExpandProgress = p
            },
            onFinished: {
                appModel.markWorldTransitionCompleted()
            }
        )
    }

    private func runOrbitLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let field = session.orbitField {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                field.tick(
                    deltaTime: dt,
                    samplesWorld: appModel.handTracking.handRepulsionSamplesWorld
                )
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runEnergySphereLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let sphere = session.energySphere {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                sphere.tick(deltaTime: dt)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runSpaceCutLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let cut = session.spaceCut {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                let tips = appModel.handTracking.indexFingerTipsWorld
                cut.tick(
                    deltaTime: dt,
                    leftIndexTip: tips.left,
                    rightIndexTip: tips.right
                )
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runCrescentBladeLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let crescent = session.crescentBlade {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                let tips = appModel.handTracking.indexFingerTipsWorld
                crescent.tick(
                    deltaTime: dt,
                    leftIndexTip: tips.left,
                    rightIndexTip: tips.right
                )
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runArcSlashLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let arc = session.arcSlash {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                arc.tick(deltaTime: dt)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runFingerSilkLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let silk = session.fingerSilk {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                let tips = appModel.handTracking.indexFingerTipsWorld
                silk.tick(
                    deltaTime: dt,
                    leftIndexTip: tips.left,
                    rightIndexTip: tips.right
                )
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runShockwaveLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let wave = session.shockwave {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                wave.tick(deltaTime: dt)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runSkyGateSlashLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let slash = session.skyGateSlash {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                slash.tick(deltaTime: dt)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runHeavenSplitterLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let split = session.heavenSplitter {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                split.tick(deltaTime: dt)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runHeavenSplitterFullLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let fullSplit = session.heavenSplitterFull {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                fullSplit.tick(deltaTime: dt, autoLoopOverride: appModel.heavenSplitterFullAutoLoop)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runHeavenSplitterClaudeLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let claudeSplit = session.heavenSplitterClaude {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                claudeSplit.tick(deltaTime: dt, autoLoop: appModel.heavenSplitterClaudeAutoLoop)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func runSphereBisectLoop() async {
        var last = CACurrentMediaTime()
        let frameNanos: UInt64 = 11_111_111
        while !Task.isCancelled {
            if let bisect = session.sphereBisect {
                let now = CACurrentMediaTime()
                let dt = Float(now - last)
                last = now
                bisect.tick(deltaTime: dt)
            }
            try? await Task.sleep(nanoseconds: frameNanos)
        }
    }

    private func burstParticles(on particleEntity: Entity) {
        var emitter = particleEntity.components[ParticleEmitterComponent.self] ?? Self.makeBlueBurstEmitter()
        emitter.isEmitting = true
        particleEntity.components.set(emitter)
        emitter.burst()
        particleEntity.components.set(emitter)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            if var current = particleEntity.components[ParticleEmitterComponent.self] {
                current.isEmitting = false
                particleEntity.components.set(current)
            }
        }
    }

    private static func makeBlueBurstEmitter() -> ParticleEmitterComponent {
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = SIMD3(repeating: 0.03)
        emitter.birthLocation = .surface
        emitter.speed = 0.35
        emitter.speedVariation = 0.15
        emitter.burstCount = 80
        emitter.burstCountVariation = 20
        emitter.mainEmitter.birthRate = 0
        emitter.mainEmitter.lifeSpan = 0.7
        emitter.mainEmitter.lifeSpanVariation = 0.25
        emitter.mainEmitter.size = 0.012
        emitter.mainEmitter.sizeVariation = 0.006
        emitter.mainEmitter.spreadingAngle = .pi
        emitter.mainEmitter.color = .constant(.single(UIColor(red: 0.35, green: 0.7, blue: 1.0, alpha: 0.95)))
        emitter.isEmitting = false
        return emitter
    }
}
