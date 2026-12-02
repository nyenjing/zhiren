import Foundation
import RealityKit
import simd

/// Reuses catalog renderers; combat owns positions, hits and lifetimes.
@MainActor
final class StageSkillEffects {
    private var pools: [StageSkill: [AnimeEnergySphereEffect]] = [:]
    private var active: [Int: AnimeEnergySphereEffect] = [:]
    private(set) var ready = false
    private(set) var failed = false

    func prepare(in root: Entity) async {
        for skill in [StageSkill.blueOrb, .redOrb, .purpleOrb] {
            guard let persona = EnergySpherePersona.from(effect: skill.baseEffect) else { continue }
            // Lifetime is 1.35s, minimum cooldown 0.72s: at most two per skill.
            for _ in 0..<2 {
                let effect = AnimeEnergySphereEffect(persona: persona)
                pools[skill, default: []].append(effect)
                guard await effect.prepare(in: root), !Task.isCancelled else {
                    failed = !Task.isCancelled
                    return
                }
            }
        }
        ready = true
    }

    func update(projectiles: [StageProjectileState], dt: Float, reduceMotion: Bool) {
        let live = Set(projectiles.map(\.id))
        for id in Array(active.keys) where !live.contains(id) {
            active.removeValue(forKey: id)?.setActive(false)
        }
        for projectile in projectiles {
            if active[projectile.id] == nil {
                active[projectile.id] = pools[projectile.skill]?.first { candidate in
                    !active.values.contains { $0 === candidate }
                }
            }
            guard let effect = active[projectile.id] else { continue }
            effect.setActive(true, at: projectile.position)
            effect.setReducedMotion(reduceMotion)
            // Keep catalog shell and core at their authored size.
            if !reduceMotion { effect.tick(deltaTime: dt) }
        }
    }

    func reset() {
        active.values.forEach { $0.setActive(false) }
        active.removeAll()
    }

    func teardown() {
        ready = false
        reset()
        pools.values.flatMap { $0 }.forEach { $0.teardown() }
        pools.removeAll()
    }
}
