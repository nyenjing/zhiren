//
//  StagePresenter.swift
//  xushici
//
//  Owns the RealityKit graph for one visit to the stage.
//  Combat decisions stay in StageEncounter; this type only shows them.
//

import os
import RealityKit
import SwiftUI
import UIKit

@MainActor
final class StagePresenter {
    private let log = Logger(subsystem: "match.xushici", category: "stage")

    private var root: Entity?
    private var dollAnchor: Entity?
    private var fxRoot: Entity?
    private var headAnchor: Entity?
    private var playerRing: Entity?
    private var drifters: [StageDrifter] = []
    private var watchers: [StageWatcher] = []
    private var sceneryTime: Float = 0

    private var encounter = StageEncounter()
    private var recognizer = StageGestureRecognizer()
    private var loadout = StageLoadout()
    private var dollNodes: [Int: DollNodes] = [:]
    private var skillEffects = StageSkillEffects()
    private let slashEffects = StageSlashEffects()
    private var cutDebris: [PaperCutoutDebris] = []
    private var effectsTask: Task<Void, Never>?
    private var tethers: [ModelEntity] = []
    private var flashes: [StageFlash] = []
    private var fxRNG = StageRNG(seed: 41)
    private var loggedSlain = 0
    private var autoClock: Float = 0
    private var reportClock: Float = 0
    private var autoIndex = 0
    private let autobattle = ProcessInfo.processInfo.arguments.contains("-StageAutobattle")
    private var skillComparison = StageSkillComparison()
    private var skillComparisonPrepared = false

    private let intactTemplate: Entity
    private let hurtTemplate: Entity

    init() {
        intactTemplate = StageDollFactory.makeTemplate(hurt: false)
        hurtTemplate = StageDollFactory.makeTemplate(hurt: true)
    }

    var head: Entity? { headAnchor }

    func install(in content: RealityViewContent) {
        if root == nil {
            let shrine = StageShrineBuilder.build()
            let root = Entity()
            root.name = "StageRoot"
            root.addChild(shrine.root)
            drifters = shrine.drifters
            watchers = shrine.watchers

            let dolls = Entity()
            dolls.name = "Dolls"
            root.addChild(dolls)
            dollAnchor = dolls

            let fx = Entity()
            fx.name = "StageFX"
            root.addChild(fx)
            fxRoot = fx
            let effects = StageSkillEffects()
            let slash = slashEffects
            skillEffects = effects
            effectsTask = Task {
                await effects.prepare(in: fx)
                await slash.prepare()
            }

            let ring = ModelEntity(
                mesh: StagePrimitive.cylinder,
                materials: [UnlitMaterial(color: StagePalette.seal)]
            )
            ring.scale = SIMD3(0.62, 0.012, 0.62)
            ring.name = "PlayerRing"
            root.addChild(ring)
            playerRing = ring

            let head = AnchorEntity(.head)
            head.name = "StageHead"
            root.addChild(head)
            headAnchor = head

            self.root = root
            log.log("stage installed")
        }
        guard let root, root.parent == nil else { return }
        content.add(root)
    }

    private var didAttachHUD = false

    func attachHUD(_ panel: Entity?, aim: Entity) {
        guard let headAnchor else { return }
        aim.position = SIMD3(0, 0.0, -0.9)
        if let panel {
            panel.position = SIMD3(0, -0.2, -0.72)
            if panel.parent !== headAnchor { headAnchor.addChild(panel) }
        }
        if aim.parent !== headAnchor { headAnchor.addChild(aim) }
        if panel != nil, !didAttachHUD {
            didAttachHUD = true
            log.log("helmet attached")
        }
    }

    func attachComparisonExit(_ control: Entity) {
        guard let headAnchor else { return }
        control.position = SIMD3(0.38, 0.18, -0.72)
        if control.parent !== headAnchor { headAnchor.addChild(control) }
    }

    func teardown() {
        root?.removeFromParent()
        root = nil
        dollAnchor = nil
        fxRoot = nil
        headAnchor = nil
        playerRing = nil
        dollNodes.removeAll()
        effectsTask?.cancel()
        effectsTask = nil
        skillEffects.teardown()
        slashEffects.teardown()
        cutDebris.forEach { $0.remove() }
        cutDebris.removeAll()
        tethers.removeAll()
        flashes.removeAll()
        drifters.removeAll()
        watchers.removeAll()
        didAttachHUD = false
    }

    func tick(dt: Float, frame: StageHandFrame, session: StageSession, reduceMotion: Bool) {
        if session.consumeRestart() {
            resetEncounter()
            session.restart()
        }

        let effectsReady = skillEffects.ready && slashEffects.ready
        let effectFailed = skillEffects.failed || slashEffects.failed
        session.setReady(effectsReady, status: effectFailed ? "特效加载失败，请离开后重试" : "正在准备技能特效…")
        guard effectsReady else { return }
        let step = min(0.05, max(0, dt))
        loadout.tick(step)
        session.decayHurt(step)

        var casts: [StageCastRequest] = []
        var status: String?

        if let skill = session.consumeCast(), !encounter.defeated {
            if loadout.isReady(skill) {
                loadout.commit(skill)
                casts.append(.looking(skill, pose: pose(from: frame)))
                status = "\(skill.title) · \(skill.effectName)"
                log.log("seal \(skill.rawValue, privacy: .public)")
            } else {
                status = "印法未复"
            }
        }

        if let gesture = recognizer.consume(frame), !encounter.defeated {
            if loadout.isReady(gesture.skill) {
                loadout.commit(gesture.skill)
                casts.append(gesture)
                status = "\(gesture.skill.title) · \(gesture.skill.effectName)"
                log.log("gesture \(gesture.skill.rawValue, privacy: .public)")
            } else if status == nil {
                status = "印法未复"
            }
        }

        if autobattle, !encounter.defeated {
            autoClock += step
            reportClock += step
            if reportClock > 2 {
                reportClock = 0
                log.log("hp \(Int(self.encounter.playerHealth)) living \(self.encounter.livingCount) slain \(self.encounter.slain)")
            }
            if autoClock > 0.9 {
                autoClock = 0
                let skill = StageSkill.allCases[autoIndex % StageSkill.allCases.count]
                autoIndex += 1
                if loadout.isReady(skill) {
                    loadout.commit(skill)
                    casts.append(.looking(skill, pose: pose(from: frame)))
                    log.log("autobattle \(skill.rawValue, privacy: .public)")
                }
            }
        }

        if StageSkillComparison.isEnabled {
            let player = pose(from: frame)
            if !skillComparisonPrepared {
                skillComparison.reset(encounter: &encounter, player: player)
                skillComparisonPrepared = true
            }
            casts.removeAll()
            status = nil
            if let cast = skillComparison.nextCast(dt: step, player: player, encounter: &encounter) {
                casts.append(cast)
            }
        }

        let events = encounter.tick(dt: step, player: pose(from: frame), casts: casts)
        let cuts = events.reduce(into: 0) { count, event in
            if case .cut(let hit) = event, hit.lethal { count += 1 }
        }
        if cuts > 0 {
            status = cuts == 1 ? "\(StageSkill.heavenSlash.title) · 斩落" : "\(StageSkill.heavenSlash.title) · 斩落 \(cuts)"
        }
        let playerWasHurt = events.contains { if case .playerHurt = $0 { true } else { false } }
        if playerWasHurt, status == nil {
            status = "纸人近身"
        }

        syncDolls()
        skillEffects.update(projectiles: encounter.projectiles, dt: step, reduceMotion: reduceMotion)
        syncTethers()
        if let fxRoot { slashEffects.sync(encounter.slashes, in: fxRoot, reduceMotion: reduceMotion) }
        cutDebris.removeAll { $0.tick(step) }
        tickFlashes(step)
        play(events, reduceMotion: reduceMotion)
        bob(step)
        updateRing(feet: frame.feet, hurt: session.hurt)

        if encounter.slain != loggedSlain {
            loggedSlain = encounter.slain
            log.log("slain \(self.encounter.slain) living \(self.encounter.livingCount)")
        }
        if encounter.defeated, status == nil {
            status = "阵破了"
        }

        var fractions: [StageSkill: Float] = [:]
        for skill in StageSkill.allCases {
            fractions[skill] = loadout.fraction(skill)
        }
        session.publish(
            health: encounter.playerHealth,
            paperCount: encounter.livingCount,
            slain: encounter.slain,
            defeated: encounter.defeated,
            fractions: fractions,
            status: status,
            playerWasHurt: playerWasHurt
        )
    }

    // MARK: - Scene sync

    private func resetEncounter() {
        encounter = StageEncounter()
        skillComparisonPrepared = false
        recognizer = StageGestureRecognizer()
        loadout.reset()
        loggedSlain = 0
        for nodes in dollNodes.values {
            nodes.root.removeFromParent()
            nodes.shadow.removeFromParent()
        }
        dollNodes.removeAll()
        skillEffects.reset()
        resetSlashEffects()
        for tether in tethers { tether.removeFromParent() }
        tethers.removeAll()
        for flash in flashes {
            flash.root.removeFromParent()
            for spark in flash.sparks { spark.entity.removeFromParent() }
        }
        flashes.removeAll()
    }

    private func resetSlashEffects() {
        slashEffects.reset()
        cutDebris.forEach { $0.remove() }
        cutDebris.removeAll()
    }

    private func pose(from frame: StageHandFrame) -> StagePlayerPose {
        StagePlayerPose(feet: frame.feet, forward: frame.forward, head: frame.head, viewUp: frame.viewUp)
    }

    private func syncDolls() {
        guard let dollAnchor else { return }
        let live = Set(encounter.dolls.map(\.id))
        for id in dollNodes.keys.filter({ !live.contains($0) }) {
            dollNodes[id]?.root.removeFromParent()
            dollNodes[id]?.shadow.removeFromParent()
            dollNodes[id] = nil
        }

        for doll in encounter.dolls {
            let nodes = dollNodes[doll.id] ?? makeDoll(doll, in: dollAnchor)
            dollNodes[doll.id] = nodes
            let pose = StageDollPose(doll)
            nodes.root.position = doll.position
            nodes.body.position = pose.position - doll.position
            nodes.body.orientation = pose.orientation
            let fraction = max(0.04, doll.health / doll.maxHealth)
            nodes.fill.scale = SIMD3(0.34 * fraction, 0.016, 0.016)
            nodes.fill.position = SIMD3(0, 1.36, 0.03)
            let opacity = doll.fade.map { max(0, $0 / 0.45) } ?? 1
            nodes.model.components.set(OpacityComponent(opacity: opacity))
            nodes.hitOverlay.isEnabled = doll.hitFlash > 0
            nodes.hitOverlay.components.set(OpacityComponent(opacity: min(0.8, doll.hitFlash / 0.18)))
            nodes.shadow.position = SIMD3(doll.position.x, 0.025, doll.position.z)
            nodes.shadow.components.set(OpacityComponent(opacity: opacity * 0.45))
            nodes.shadow.isEnabled = doll.position.y < 0.4
        }
    }

    private func makeDoll(_ doll: PaperDollState, in parent: Entity) -> DollNodes {
        let root = Entity()
        root.name = "Doll\(doll.id)"
        let body = Entity()
        body.name = "Body"
        let model = (doll.hurt ? hurtTemplate : intactTemplate).clone(recursive: true)
        body.addChild(model)
        let hitOverlay = model.clone(recursive: true)
        hitOverlay.name = "HitFlash"
        hitOverlay.scale = SIMD3(repeating: 1.008)
        func whiten(_ entity: Entity) {
            if var component = entity.components[ModelComponent.self] {
                component.materials = component.materials.map { _ in UnlitMaterial(color: StagePalette.white) }
                entity.components.set(component)
            }
            entity.children.forEach { whiten($0) }
        }
        whiten(hitOverlay)
        hitOverlay.isEnabled = false
        body.addChild(hitOverlay)
        let fill = ModelEntity(mesh: StagePrimitive.box, materials: [UnlitMaterial(color: StagePalette.seal)])
        fill.name = "Health"
        body.addChild(fill)
        root.addChild(body)
        parent.addChild(root)

        let shadow = ModelEntity(mesh: StagePrimitive.cylinder, materials: [UnlitMaterial(color: StagePalette.ink)])
        shadow.scale = SIMD3(0.34, 0.01, 0.22)
        shadow.name = "Shadow"
        parent.addChild(shadow)

        let nodes = DollNodes(root: root, body: body, model: model, hitOverlay: hitOverlay, fill: fill, shadow: shadow, hurt: doll.hurt)
        dollNodes[doll.id] = nodes
        return nodes
    }

    private func syncTethers() {
        guard let fxRoot else { return }
        let pulling = encounter.dolls.filter { $0.reaction == .pull && $0.fade == nil }
        while tethers.count < pulling.count {
            let line = ModelEntity(mesh: StagePrimitive.box, materials: [UnlitMaterial(color: StagePalette.blue)])
            line.name = "Tether"
            fxRoot.addChild(line)
            tethers.append(line)
        }
        for (index, line) in tethers.enumerated() {
            guard index < pulling.count else {
                line.isEnabled = false
                continue
            }
            let doll = pulling[index]
            let start = StageDollPose(doll).worldPoint(SIMD3(0, 0.75, 0.02))
            let end = SIMD3(doll.pullTarget.x, 0.95, doll.pullTarget.z)
            let delta = end - start
            let length = simd_length(delta)
            line.isEnabled = length > 0.02
            guard line.isEnabled else { continue }
            line.position = (start + end) * 0.5
            line.scale = SIMD3(0.014, 0.014, length)
            line.orientation = simd_quatf(from: SIMD3(0, 0, 1), to: delta / length)
        }
    }

    // MARK: - One-shot effects

    private func play(_ events: [StageFXEvent], reduceMotion: Bool) {
        for event in events {
            switch event {
            case .impact(let kind, let position):
                addRing(at: position, kind: kind, reduceMotion: reduceMotion)
            case .cut(let hit):
                addCut(hit, reduceMotion: reduceMotion)
            case .landing(let position):
                addPaperDust(at: position + SIMD3(0, 0.05, 0), reduceMotion: reduceMotion)
            case .playerHurt:
                let feet = playerRing?.position ?? .zero
                addRing(at: feet + SIMD3(0, 0.04, 0), kind: .pull, reduceMotion: reduceMotion)
            }
        }
    }

    private func addRing(at position: SIMD3<Float>, kind: PaperDamageKind, reduceMotion: Bool) {
        guard let fxRoot else { return }
        let color = color(for: kind)
        let root = Entity()
        root.position = SIMD3(position.x, max(0.03, position.y), position.z)
        let ring = ModelEntity(mesh: StagePrimitive.cylinder, materials: [UnlitMaterial(color: color)])
        ring.scale = SIMD3(0.25, 0.012, 0.25)
        root.addChild(ring)
        fxRoot.addChild(root)
        // The repulse reads as the instant the doll starts moving away. The
        // launch has room to bloom because its strongest cue is takeoff.
        let life: Float
        if reduceMotion {
            life = 0.2
        } else if kind == .knockdown {
            life = 0.18
        } else if kind == .launch {
            life = 0.5
        } else {
            life = 0.34
        }
        let flash = StageFlash(root: root, life: life)
        flash.ring = ring
        flash.ringColorIsLaunch = kind == .launch
        if !reduceMotion {
            flash.sparks = burstSparks(
                count: kind == .launch ? 14 : (kind == .knockdown ? 9 : 6),
                at: root.position,
                color: color,
                speed: kind == .launch ? 3.2 : (kind == .knockdown ? 2.6 : 1.1),
                in: fxRoot,
                upward: kind == .launch
            )
        }
        flashes.append(flash)
        trimFlashes()
    }

    /// Landing stays quiet. The purple launch owns the large motion cue, and
    /// this only leaves a short-lived paper trace where the doll comes down.
    private func addPaperDust(at position: SIMD3<Float>, reduceMotion: Bool) {
        guard !reduceMotion, let fxRoot else { return }
        let root = Entity()
        root.position = position
        fxRoot.addChild(root)
        let flash = StageFlash(root: root, life: 0.3)
        flash.sparks = burstSparks(
            count: 5,
            at: position,
            color: StagePalette.dust,
            speed: 0.55,
            in: fxRoot
        )
        flashes.append(flash)
        trimFlashes()
    }

    private func addCut(_ hit: StageSlashHit, reduceMotion: Bool) {
        guard let fxRoot else { return }
        let contact = hit.contact
        let sweep = contact.sweep
        if hit.lethal {
            let pieces = PaperCutoutMesh.slice(hurt: hit.hurt, point: hit.localPoint, normal: hit.localNormal)
            let pose = Transform(scale: .one, rotation: hit.pose.orientation, translation: hit.pose.position)
            if let debris = PaperCutoutDebris(
                pieces: pieces, transform: pose, separation: sweep.normal, parent: fxRoot,
                materials: StageDollFactory.materials, floor: 0, reduceMotion: reduceMotion
            ) {
                cutDebris.append(debris)
            } else {
                log.error("could not render paper cut fragments")
            }
        }

        let root = Entity()
        root.position = contact.position
        root.orientation = sweep.orientation
        let line = ModelEntity(mesh: StagePrimitive.box, materials: [UnlitMaterial(color: StagePalette.white)])
        line.scale = SIMD3(hit.lethal ? 0.20 : 0.12, 0.022, 0.023)
        root.addChild(line)
        fxRoot.addChild(root)
        let flash = StageFlash(root: root, life: hit.lethal ? 0.22 : 0.15)
        flash.parts = [line]
        flash.baseScales = [line.scale]
        if !reduceMotion {
            flash.sparks = burstChips(at: contact.position, direction: sweep.aim, in: fxRoot)
        }
        flashes.append(flash)
        trimFlashes()
    }

    private func burstSparks(
        count: Int,
        at position: SIMD3<Float>,
        color: UIColor,
        speed: Float,
        in parent: Entity,
        upward: Bool = false
    ) -> [StageSpark] {
        var sparks: [StageSpark] = []
        for _ in 0..<count {
            let spark = ModelEntity(mesh: StagePrimitive.box, materials: [UnlitMaterial(color: color)])
            spark.scale = SIMD3(repeating: 0.03)
            spark.position = position
            parent.addChild(spark)
            let angle = fxRNG.range(0, .pi * 2)
            let lift = upward ? fxRNG.range(1.4, 3.2) : fxRNG.range(0.2, 1.3)
            let velocity = SIMD3(cos(angle) * speed, lift, sin(angle) * speed)
            sparks.append(StageSpark(entity: spark, velocity: velocity))
        }
        return sparks
    }

    private func burstChips(at position: SIMD3<Float>, direction: SIMD3<Float>, in parent: Entity) -> [StageSpark] {
        var sparks: [StageSpark] = []
        for index in 0..<4 {
            let chip = ModelEntity(mesh: StagePrimitive.box, materials: [UnlitMaterial(color: index == 0 ? StagePalette.ink : StagePalette.paper)])
            chip.scale = index == 0 ? SIMD3(0.029, 0.030, 0.005) : SIMD3(0.034, 0.041, 0.004)
            chip.position = position
            parent.addChild(chip)
            let side = SIMD3(-direction.z, 0, direction.x)
            let velocity = direction * fxRNG.range(0.35, 0.95)
                + side * fxRNG.range(-0.65, 0.65)
                + SIMD3(0, fxRNG.range(0.35, 1.2), 0)
            sparks.append(StageSpark(entity: chip, velocity: velocity))
        }
        return sparks
    }

    private func tickFlashes(_ dt: Float) {
        for flash in flashes {
            flash.age += dt
            let u = min(1, flash.age / max(0.001, flash.life))
            let open = min(1, flash.age / 0.12)
            let fade = u < 0.45 ? 1 : max(0, 1 - (u - 0.45) / 0.55)
            for (index, part) in flash.parts.enumerated() where index < flash.baseScales.count {
                var scale = flash.baseScales[index]
                scale.x *= 0.15 + 0.85 * open
                part.scale = scale
                part.components.set(OpacityComponent(opacity: fade))
            }
            if let ring = flash.ring {
                let grow: Float = flash.ringColorIsLaunch ? 1.6 : 1.15
                ring.scale = SIMD3(0.2 + grow * open, 0.012, 0.2 + grow * open)
                ring.components.set(OpacityComponent(opacity: fade * 0.85))
            }
            for spark in flash.sparks {
                spark.velocity.y -= dt * 3.2
                spark.entity.position += spark.velocity * dt
                spark.entity.orientation *= simd_quatf(angle: dt * 6, axis: SIMD3(0, 1, 0))
                spark.entity.components.set(OpacityComponent(opacity: fade))
            }
        }
        flashes.removeAll { flash in
            let dead = flash.age >= flash.life
            if dead {
                flash.root.removeFromParent()
                for spark in flash.sparks { spark.entity.removeFromParent() }
            }
            return dead
        }
    }

    private func trimFlashes() {
        while flashes.count > 18 {
            let old = flashes.removeFirst()
            old.root.removeFromParent()
            for spark in old.sparks { spark.entity.removeFromParent() }
        }
    }

    private func color(for kind: PaperDamageKind) -> UIColor {
        switch kind {
        case .slash: StagePalette.white
        case .knockdown: StagePalette.redOrb
        case .pull: StagePalette.blue
        case .launch: StagePalette.purple
        }
    }

    private func bob(_ dt: Float) {
        sceneryTime += dt
        for drifter in drifters {
            let wave = sin(sceneryTime * 0.7 + drifter.phase)
            drifter.entity.position = drifter.base + SIMD3(wave * 0.08, wave * 0.12, 0)
            drifter.entity.orientation = simd_quatf(angle: wave * 0.4, axis: SIMD3(0, 1, 0))
        }
        for watcher in watchers {
            let sway = sin(sceneryTime * 0.45 + watcher.phase) * 0.08
            watcher.entity.orientation = watcher.base * simd_quatf(angle: sway, axis: SIMD3(0, 1, 0))
        }
    }

    private func updateRing(feet: SIMD3<Float>, hurt: Float) {
        playerRing?.position = SIMD3(feet.x, 0.03, feet.z)
        let scale: Float = 0.62 + hurt * 0.18
        playerRing?.scale = SIMD3(scale, 0.012, scale)
    }
}

private final class DollNodes {
    let root: Entity
    let body: Entity
    let model: Entity
    let hitOverlay: Entity
    let fill: ModelEntity
    let shadow: ModelEntity
    let hurt: Bool

    init(root: Entity, body: Entity, model: Entity, hitOverlay: Entity, fill: ModelEntity, shadow: ModelEntity, hurt: Bool) {
        self.root = root
        self.body = body
        self.model = model
        self.hitOverlay = hitOverlay
        self.fill = fill
        self.shadow = shadow
        self.hurt = hurt
    }
}

private final class StageSpark {
    let entity: Entity
    var velocity: SIMD3<Float>
    init(entity: Entity, velocity: SIMD3<Float>) {
        self.entity = entity
        self.velocity = velocity
    }
}

private final class StageFlash {
    let root: Entity
    var age: Float = 0
    var life: Float
    var parts: [Entity] = []
    var baseScales: [SIMD3<Float>] = []
    var ring: ModelEntity?
    var ringColorIsLaunch = false
    var sparks: [StageSpark] = []

    init(root: Entity, life: Float) {
        self.root = root
        self.life = life
    }
}
