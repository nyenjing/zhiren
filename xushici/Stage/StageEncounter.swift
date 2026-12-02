//
//  StageEncounter.swift
//  xushici
//
//  RealityKit-free invasion. Dolls walk to the wearer, skills resolve
//  into poses, and the presenter only plays what this struct decides.
//

import Foundation
import simd

struct PaperDollState: Identifiable, Equatable, Sendable {
    var id: Int
    var health: Float
    var maxHealth: Float
    var position: SIMD3<Float>
    var yaw: Float = 0
    var pitch: Float = 0
    var roll: Float = 0
    var visualOffset: SIMD3<Float> = .zero
    var velocity: SIMD3<Float> = .zero
    var pullTarget: SIMD3<Float> = .zero
    var reaction: PaperReaction = .none
    var reactionTime: Float = 0
    var age: Float = 0
    var attackTimer: Float = 0
    var lunge: Float = 0
    /// Seconds of fade remaining. Nil while the doll is still in the fight.
    var fade: Float?
    var hitFlash: Float = 0
    var hurt: Bool
    /// The skill-comparison target waits for its hit so each effect begins
    /// from the same readable pose and distance.
    var isComparisonTarget = false

    var chest: SIMD3<Float> { position + SIMD3(0, 0.75, 0) }
    var targetable: Bool { fade == nil && reaction != .cutFall && health > 0 }
}

struct StageProjectileState: Identifiable, Equatable, Sendable {
    var id: Int
    var skill: StageSkill
    var position: SIMD3<Float>
    var previous: SIMD3<Float>
    var velocity: SIMD3<Float>
    var age: Float = 0
    var hitDollIDs: Set<Int> = []
    /// Blue cores stop at their first influence point so targets converge on
    /// one readable location instead of chasing a travelling projectile.
    var pullCenter: SIMD3<Float>?
}

enum StageFXEvent: Equatable, Sendable {
    case impact(PaperDamageKind, SIMD3<Float>)
    case cut(StageSlashHit)
    case landing(SIMD3<Float>)
    case playerHurt
}

struct StageEncounter {
    private(set) var dolls: [PaperDollState] = []
    private(set) var projectiles: [StageProjectileState] = []
    private(set) var slashes: [StageActiveSlash] = []
    private(set) var playerHealth: Float = StageBalance.playerHealth
    private(set) var slain: Int = 0
    private var nextID = 1
    private var spawnWait: Float = 0.85
    private var rng: StageRNG
    private let openingInvasion: Bool
    private var needsOpeningPlacement: Bool

    var defeated: Bool { playerHealth <= 0 }
    var livingCount: Int { dolls.filter { $0.fade == nil && $0.health > 0 }.count }

    init(seed: UInt64 = 0x5EED, openingInvasion: Bool = true) {
        self.rng = StageRNG(seed: seed)
        self.openingInvasion = openingInvasion
        self.needsOpeningPlacement = openingInvasion
        if openingInvasion {
            spawn(angleFromForward: -0.62, radius: 5.1, forward: SIMD3(0, 0, -1), feet: .zero)
            spawn(angleFromForward: 0.18, radius: 4.85, forward: SIMD3(0, 0, -1), feet: .zero)
            spawn(angleFromForward: 0.9, radius: 5.4, forward: SIMD3(0, 0, -1), feet: .zero)
        }
    }

    mutating func clearDolls() {
        dolls.removeAll()
        projectiles.removeAll()
        slashes.removeAll()
        needsOpeningPlacement = false
    }

    @discardableResult
    mutating func spawnDoll(at position: SIMD3<Float>, hurt: Bool = false) -> Int {
        let id = nextID
        nextID += 1
        var doll = PaperDollState(
            id: id,
            health: StageBalance.dollHealth,
            maxHealth: StageBalance.dollHealth,
            position: position,
            hurt: hurt
        )
        doll.yaw = yaw(facing: -position, from: position)
        dolls.append(doll)
        return id
    }

    @discardableResult
    mutating func spawnComparisonDoll(at position: SIMD3<Float>, facing wearer: SIMD3<Float>) -> Int {
        let id = spawnDoll(at: position)
        guard let index = dolls.firstIndex(where: { $0.id == id }) else { return id }
        dolls[index].isComparisonTarget = true
        dolls[index].yaw = yaw(facing: wearer - dolls[index].position, from: dolls[index].position)
        return id
    }

    mutating func tick(
        dt rawDT: Float,
        player: StagePlayerPose,
        casts: [StageCastRequest]
    ) -> [StageFXEvent] {
        let dt = min(0.05, max(0, rawDT))
        guard dt > 0 else { return [] }
        if needsOpeningPlacement {
            // The initial group uses the first actual wearer pose, not world -Z.
            dolls.removeAll()
            for (angle, radius) in [(Float(-0.62), Float(5.1)), (0.18, 4.85), (0.9, 5.4)] {
                spawn(angleFromForward: angle, radius: radius, forward: player.forward, feet: player.feet)
            }
            needsOpeningPlacement = false
        }
        var events: [StageFXEvent] = []
        let aim = StageMath.horizontalOr(player.forward, fallback: SIMD3(0, 0, -1))

        tickSlashes(dt: dt, events: &events)
        tickProjectiles(dt: dt, events: &events)
        for var cast in casts where !defeated {
            retarget(&cast, player: player)
            resolve(cast, player: player)
        }
        tickDolls(dt: dt, player: player, aim: aim, events: &events)
        separateDolls()
        if !defeated, !StageSkillComparison.isEnabled {
            tickSpawns(dt: dt, player: player, aim: aim)
        }
        return events
    }

    // MARK: - Casts

    private func retarget(_ cast: inout StageCastRequest, player: StagePlayerPose) {
        guard cast.skill != .heavenSlash else { return }
        let gaze = StageMath.horizontalOr(player.forward, fallback: SIMD3(0, 0, -1))
        var best: (position: SIMD3<Float>, distance: Float)?
        for doll in dolls where doll.targetable {
            let flat = StageMath.horizontal(doll.position - player.feet)
            let distance = simd_length(flat)
            guard distance > 0.05, distance <= StageBalance.lockRange else { continue }
            guard simd_dot(flat / distance, gaze) >= StageBalance.lockConeCos else { continue }
            if best == nil || distance < best!.distance {
                best = (doll.position, distance)
            }
        }
        guard let best else { return }
        cast.aim = StageMath.horizontalOr(best.position - cast.origin, fallback: cast.aim)
    }

    private mutating func resolve(
        _ cast: StageCastRequest,
        player: StagePlayerPose
    ) {
        switch cast.skill {
        case .heavenSlash:
            guard let sweep = StageSlashSweep(cast: cast) else { return }
            slashes.append(StageActiveSlash(id: nextID, sweep: sweep))
            nextID += 1
        case .blueOrb, .redOrb, .purpleOrb:
            guard projectiles.count < 4 else { return }
            let aim = StageMath.horizontalOr(cast.aim, fallback: player.forward)
            let id = nextID
            nextID += 1
            var origin = cast.origin
            origin.y = 0.95
            projectiles.append(
                StageProjectileState(
                    id: id,
                    skill: cast.skill,
                    position: origin,
                    previous: origin,
                    velocity: aim * StageBalance.orbSpeed
                )
            )
        }
    }

    private mutating func tickSlashes(dt: Float, events: inout [StageFXEvent]) {
        for slashIndex in slashes.indices {
            let previous = slashes[slashIndex].progress
            guard previous < 1 else {
                slashes[slashIndex].afterglow += dt
                continue
            }
            let progress = min(1, previous + dt / StageBalance.slashDuration)
            slashes[slashIndex].progress = progress
            let slash = slashes[slashIndex]
            let contacts = dolls.indices.compactMap { index -> (Int, StageSlashContact)? in
                let doll = dolls[index]
                guard doll.targetable, !slash.hitDollIDs.contains(doll.id),
                      let contact = slash.sweep.contact(with: doll, from: previous, to: progress)
                else { return nil }
                return (index, contact)
            }.sorted {
                if $0.1.progress == $1.1.progress { return $0.1.depth < $1.1.depth }
                return $0.1.progress < $1.1.progress
            }
            for (index, contact) in contacts {
                let doll = dolls[index]
                slashes[slashIndex].hitDollIDs.insert(doll.id)
                applyDamage(index, kind: .slash)
                let lethal = dolls[index].health <= 0
                if lethal { dolls[index].reaction = .cutFall }
                events.append(.cut(StageSlashHit(
                    contact: contact, pose: StageDollPose(doll), hurt: doll.hurt, lethal: lethal
                )))
            }
        }
        dolls.removeAll { $0.reaction == .cutFall }
        slashes.removeAll { $0.afterglow >= StageBalance.slashAfterglow }
    }

    // MARK: - Projectiles

    private mutating func tickProjectiles(dt: Float, events: inout [StageFXEvent]) {
        var keep: [StageProjectileState] = []
        for var projectile in projectiles {
            projectile.previous = projectile.position
            projectile.position += projectile.velocity * dt
            projectile.age += dt

            if projectile.skill == .blueOrb {
                let influenced = pullToward(&projectile, events: &events)
                if projectile.pullCenter == nil, influenced {
                    projectile.pullCenter = projectile.position
                    projectile.velocity = .zero
                }
            }

            var consumed = false
            if projectile.skill == .redOrb || projectile.skill == .purpleOrb {
                consumed = explodeIfNeeded(&projectile, events: &events)
            }

            let tooFar = projectile.age > 1.35 || simd_length(projectile.velocity) * projectile.age > 9.5
            if !consumed && !tooFar {
                keep.append(projectile)
            }
        }
        projectiles = keep
    }

    @discardableResult
    private mutating func pullToward(_ projectile: inout StageProjectileState, events: inout [StageFXEvent]) -> Bool {
        var influenced = false
        for index in dolls.indices {
            guard dolls[index].fade == nil, dolls[index].reaction != .cutFall, dolls[index].reaction != .launch else { continue }
            guard dolls[index].health > 0 || dolls[index].reaction == .pull else { continue }
            let distance = simd_distance(dolls[index].chest, projectile.position)
            guard distance <= StageBalance.pullRadius else { continue }
            if !projectile.hitDollIDs.contains(dolls[index].id) {
                strike(index, kind: .pull, direction: projectile.velocity, point: projectile.position, events: &events)
                projectile.hitDollIDs.insert(dolls[index].id)
            }
            dolls[index].pullTarget = SIMD3(projectile.position.x, 0, projectile.position.z)
            influenced = true
        }
        return influenced
    }

    private mutating func explodeIfNeeded(
        _ projectile: inout StageProjectileState,
        events: inout [StageFXEvent]
    ) -> Bool {
        let kind: PaperDamageKind = projectile.skill == .purpleOrb ? .launch : .knockdown
        var hit: (index: Int, contact: SIMD3<Float>, travel: Float)?
        for index in dolls.indices where dolls[index].targetable && !projectile.hitDollIDs.contains(dolls[index].id) {
            if let contact = StageMath.segmentSphereContact(
                from: projectile.previous,
                to: projectile.position,
                center: dolls[index].chest,
                radius: StageBalance.orbRadius
            ) {
                let travel = simd_length_squared(contact - projectile.previous)
                if hit == nil || travel < hit!.travel {
                    hit = (index, contact, travel)
                }
            }
        }
        guard let hit else { return false }
        let impact = hit.contact
        for index in dolls.indices where dolls[index].targetable {
            let distance = simd_distance(dolls[index].chest, impact)
            guard distance <= StageBalance.orbAoe else { continue }
            projectile.hitDollIDs.insert(dolls[index].id)
            let away = projectile.velocity
            strike(
                index,
                kind: kind,
                direction: away,
                point: impact,
                events: &events,
                emitImpact: kind != .knockdown
            )
        }
        if kind == .knockdown {
            events.append(.impact(.knockdown, impact))
        }
        return true
    }

    // MARK: - Dolls

    private mutating func tickDolls(
        dt: Float,
        player: StagePlayerPose,
        aim: SIMD3<Float>,
        events: inout [StageFXEvent]
    ) {
        var remove: [Int] = []
        for index in dolls.indices {
            dolls[index].age += dt
            dolls[index].hitFlash = max(0, dolls[index].hitFlash - dt)
            if var fade = dolls[index].fade {
                fade -= dt
                if fade <= 0 {
                    remove.append(dolls[index].id)
                } else {
                    dolls[index].fade = fade
                }
                continue
            }

            switch dolls[index].reaction {
            case .none:
                march(index, dt: dt, player: player, events: &events)
            case .leanBack:
                tickLean(index, dt: dt)
            case .knockdown:
                tickKnockdown(index, dt: dt)
            case .launch:
                tickLaunch(index, dt: dt, events: &events)
            case .pull:
                tickPull(index, dt: dt)
            case .cutFall:
                continue
            }
            _ = aim
        }
        if !remove.isEmpty {
            dolls.removeAll { remove.contains($0.id) }
        }
    }

    private mutating func march(
        _ index: Int,
        dt: Float,
        player: StagePlayerPose,
        events: inout [StageFXEvent]
    ) {
        var doll = dolls[index]
        let toPlayer = player.feet - doll.position
        let flat = StageMath.horizontal(toPlayer)
        let distance = simd_length(flat)
        if distance > 1e-4 {
            doll.yaw = yaw(facing: flat, from: doll.position)
        }
        doll.pitch = 0
        doll.roll = sin((doll.age + Float(doll.id)) * 4.2) * 0.04
        doll.lunge = max(0, doll.lunge - dt * 3.2)
        doll.visualOffset = SIMD3(0, 0, 0.1 * doll.lunge)

        if doll.isComparisonTarget {
            dolls[index] = doll
            return
        }

        if defeated {
            dolls[index] = doll
            return
        }

        if distance > StageBalance.attackRange {
            let speed = StageBalance.marchSpeed
            let step = min(distance - StageBalance.attackRange * 0.92, speed * dt)
            if distance > 1e-4 {
                doll.position += (flat / distance) * max(0, step)
            }
        } else {
            doll.attackTimer += dt
            if doll.attackTimer >= StageBalance.attackPeriod {
                doll.attackTimer = 0
                doll.lunge = 1
                // Training: contact feedback stays, health is unlimited.
                events.append(.playerHurt)
            }
        }
        dolls[index] = doll
    }

    private mutating func tickLean(_ index: Int, dt: Float) {
        dolls[index].reactionTime += dt
        let duration: Float = 0.42
        let u = min(1, dolls[index].reactionTime / duration)
        dolls[index].pitch = -0.72 * sin(u * .pi)
        dolls[index].visualOffset = .zero
        if u >= 1 {
            dolls[index].reaction = .none
            dolls[index].pitch = 0
            dolls[index].reactionTime = 0
        }
    }

    private mutating func tickKnockdown(_ index: Int, dt: Float) {
        dolls[index].reactionTime += dt
        dolls[index].position += dolls[index].velocity * dt
        dolls[index].velocity *= max(0, 1 - dt * 5)
        let t = dolls[index].reactionTime
        let leanEnd: Float = 0.18
        let fallEnd: Float = 0.46
        if t <= leanEnd {
            dolls[index].pitch = -0.78 * (t / leanEnd)
        } else if t <= fallEnd {
            let u = (t - leanEnd) / (fallEnd - leanEnd)
            dolls[index].pitch = -0.78 + (-1.42 - (-0.78)) * u
        } else if dolls[index].health <= 0 {
            dolls[index].pitch = -1.42
            if t > 1.2 { beginFade(index) }
        } else if t <= fallEnd + 0.62 {
            dolls[index].pitch = -1.42
        } else if t <= fallEnd + 1.02 {
            let u = (t - (fallEnd + 0.62)) / 0.4
            dolls[index].pitch = -1.42 * (1 - u)
        } else {
            dolls[index].reaction = .none
            dolls[index].pitch = 0
            dolls[index].roll = 0
            dolls[index].reactionTime = 0
        }
        dolls[index].visualOffset = SIMD3(0, 0, 0)
    }

    private mutating func tickLaunch(_ index: Int, dt: Float, events: inout [StageFXEvent]) {
        dolls[index].reactionTime += dt
        dolls[index].velocity.y -= 12 * dt
        dolls[index].position += dolls[index].velocity * dt
        dolls[index].pitch = -0.35
        dolls[index].roll += dt * 8
        let landed = dolls[index].position.y <= 0 && dolls[index].velocity.y < 0
        let overtime = dolls[index].reactionTime > 2.8
        guard landed || overtime else { return }
        dolls[index].position.y = 0
        dolls[index].velocity = .zero
        dolls[index].roll = 0
        events.append(.landing(dolls[index].position))
        if dolls[index].health <= 0 {
            dolls[index].pitch = -1.42
            beginFade(index)
        } else {
            dolls[index].reaction = .none
            dolls[index].pitch = 0
            dolls[index].reactionTime = 0
        }
    }

    private mutating func tickPull(_ index: Int, dt: Float) {
        dolls[index].reactionTime += dt
        var to = dolls[index].pullTarget - dolls[index].position
        to.y = 0
        let distance = simd_length(to)
        if distance > 0.18 {
            let step = min(distance, StageBalance.pullSpeed * dt)
            dolls[index].position += (to / distance) * step
            dolls[index].yaw = yaw(facing: to, from: dolls[index].position)
        }
        dolls[index].pitch = 0.48
        dolls[index].position.y = 0
        let finished = dolls[index].reactionTime > 0.85 && distance < 0.4
            || dolls[index].reactionTime > 1.45
        guard finished else { return }
        if dolls[index].health <= 0 {
            dolls[index].reaction = .knockdown
            dolls[index].reactionTime = 0
            dolls[index].pitch = 0
        } else {
            dolls[index].reaction = .none
            dolls[index].pitch = 0
            dolls[index].reactionTime = 0
        }
    }

    private mutating func applyDamage(_ index: Int, kind: PaperDamageKind) {
        let before = dolls[index].health
        dolls[index].health = max(0, before - StageBalance.damage(for: kind))
        if before > 0, dolls[index].health <= 0 {
            slain += 1
        }
    }

    private mutating func strike(
        _ index: Int,
        kind: PaperDamageKind,
        direction: SIMD3<Float>,
        point: SIMD3<Float>,
        events: inout [StageFXEvent],
        emitImpact: Bool = true
    ) {
        guard dolls[index].fade == nil, dolls[index].reaction != .cutFall else { return }
        applyDamage(index, kind: kind)
        dolls[index].reactionTime = 0
        dolls[index].hitFlash = 0.18
        dolls[index].lunge = 0
        dolls[index].visualOffset = .zero
        let away = StageMath.horizontalOr(dolls[index].position - point, fallback: direction)

        switch kind {
        case .slash:
            break  // Slash damage is resolved at the moving blade, with its contact plane.
        case .knockdown:
            dolls[index].reaction = .knockdown
            dolls[index].velocity = away * 4.5
            if emitImpact {
                events.append(.impact(.knockdown, point))
            }
        case .pull:
            dolls[index].reaction = .pull
            dolls[index].pullTarget = SIMD3(point.x, 0, point.z)
            dolls[index].velocity = .zero
            events.append(.impact(.pull, point))
        case .launch:
            dolls[index].reaction = .launch
            dolls[index].velocity = away * 3.3 + SIMD3(0, 4.4, 0)
            events.append(.impact(.launch, dolls[index].position + SIMD3(0, 0.2, 0)))
        }
    }

    private mutating func beginFade(_ index: Int) {
        guard dolls[index].fade == nil else { return }
        dolls[index].fade = 0.45
    }

    private mutating func separateDolls() {
        guard dolls.count > 1 else { return }
        for i in dolls.indices {
            for j in (i + 1)..<dolls.count {
                guard dolls[i].fade == nil, dolls[j].fade == nil else { continue }
                guard dolls[i].reaction == .none, dolls[j].reaction == .none else { continue }
                var delta = dolls[j].position - dolls[i].position
                delta.y = 0
                let distance = simd_length(delta)
                let minimum: Float = 0.64
                if distance < 0.001 {
                    dolls[j].position.x += minimum
                    continue
                }
                guard distance < minimum else { continue }
                let push = (delta / distance) * (minimum - distance) * 0.5
                dolls[i].position -= push
                dolls[j].position += push
            }
        }
    }

    private mutating func tickSpawns(dt: Float, player: StagePlayerPose, aim: SIMD3<Float>) {
        spawnWait -= dt
        guard spawnWait <= 0 else { return }
        guard livingCount < StageBalance.maxDolls else {
            spawnWait = 0.35
            return
        }
        spawnWait = StageBalance.spawnInterval
        let angle = rng.range(-StageBalance.spawnHalfAngle, StageBalance.spawnHalfAngle)
        let radius = rng.range(StageBalance.minSpawnRadius, StageBalance.maxSpawnRadius)
        spawn(angleFromForward: angle, radius: radius, forward: aim, feet: player.feet)
    }

    private mutating func spawn(
        angleFromForward: Float,
        radius: Float,
        forward: SIMD3<Float>,
        feet: SIMD3<Float>
    ) {
        let aim = StageMath.horizontalOr(forward, fallback: SIMD3(0, 0, -1))
        let rotation = simd_quatf(angle: angleFromForward, axis: SIMD3(0, 1, 0))
        let dir = rotation.act(aim)
        let position = feet + dir * radius
        let hurt = rng.unit() > 0.72
        let id = spawnDoll(at: SIMD3(position.x, 0, position.z), hurt: hurt)
        if let index = dolls.firstIndex(where: { $0.id == id }) {
            dolls[index].yaw = yaw(facing: feet - dolls[index].position, from: dolls[index].position)
        }
    }

    private func yaw(facing: SIMD3<Float>, from: SIMD3<Float>) -> Float {
        _ = from
        let flat = StageMath.horizontal(facing)
        guard simd_length(flat) > 1e-4 else { return 0 }
        return atan2(flat.x, flat.z)
    }
}

struct StageRNG: Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func unit() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float((state >> 40) & 0xFFFFFF) / Float(1 << 24)
    }

    mutating func range(_ lower: Float, _ upper: Float) -> Float {
        lower + (upper - lower) * unit()
    }
}
