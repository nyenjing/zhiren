import RealityKit
import UIKit

/// Reads the same blade progress and dimensions used to intersect the paper silhouettes.
@MainActor
final class StageSlashEffects {
    private var blades: [Int: Blade] = [:]

    func sync(_ slashes: [StageActiveSlash], in parent: Entity, reduceMotion: Bool) {
        let live = Set(slashes.map(\.id))
        for id in blades.keys.filter({ !live.contains($0) }) {
            blades.removeValue(forKey: id)?.root.removeFromParent()
        }

        for slash in slashes {
            let blade = blades[slash.id] ?? Blade(sweep: slash.sweep, parent: parent)
            blades[slash.id] = blade
            blade.update(slash, reduceMotion: reduceMotion)
        }
    }

    func reset() {
        for blade in blades.values { blade.root.removeFromParent() }
        blades.removeAll()
    }

    @MainActor
    private final class Blade {
        let root = Entity()
        let core: ModelEntity
        let glow: ModelEntity
        let wake: [ModelEntity]

        init(sweep: StageSlashSweep, parent: Entity) {
            root.name = "StageBladeSweep"
            root.position = sweep.point(progress: 0, depth: StageSlashSweep.depth * 0.5)
            root.orientation = sweep.orientation
            core = Self.strip(color: .white)
            glow = Self.strip(color: UIColor(red: 1, green: 0.76, blue: 0.54, alpha: 1))
            wake = (0..<4).map { _ in
                Self.strip(color: UIColor(red: 1, green: 0.90, blue: 0.77, alpha: 1))
            }
            for entity in [glow, core] + wake { root.addChild(entity) }
            parent.addChild(root)
        }

        func update(_ slash: StageActiveSlash, reduceMotion: Bool) {
            let distance = slash.progress * slash.sweep.length
            let fade = max(0, 1 - slash.afterglow / 0.20)
            core.position.x = distance
            core.scale = SIMD3(0.021, 0.013, StageSlashSweep.depth)
            core.components.set(OpacityComponent(opacity: fade))
            glow.isEnabled = !reduceMotion
            glow.position.x = distance
            glow.scale = SIMD3(0.055, 0.030, StageSlashSweep.depth)
            glow.components.set(OpacityComponent(opacity: fade * 0.38))

            let wakeLength = min(distance, reduceMotion ? 0.20 : 0.68)
            let band = wakeLength / Float(wake.count)
            for (index, strip) in wake.enumerated() {
                let offset = Float(index)
                strip.isEnabled = band > 0.001
                strip.position.x = distance - band * (offset + 0.5)
                strip.scale = SIMD3(band, 0.008 * (1 - 0.15 * offset), StageSlashSweep.depth)
                strip.components.set(OpacityComponent(opacity: fade * (0.27 - offset * 0.058)))
            }
        }

        private static func strip(color: UIColor) -> ModelEntity {
            ModelEntity(mesh: StagePrimitive.box, materials: [UnlitMaterial(color: color)])
        }
    }
}
