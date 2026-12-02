import RealityKit

/// Renders the original Heaven Splitter materials from the same progress that
/// the encounter uses to test the blade against paper dolls.
@MainActor
final class StageSlashEffects {
    private static let coreHalfHeight: Float = 0.018
    private static let glowHalfHeight: Float = 0.05
    private static let riftHalfHeight: Float = 0.05

    private var resources: Resources?
    private var blades: [Int: Blade] = [:]
    private(set) var ready = false
    private(set) var failed = false

    func prepare() async {
        guard !ready, !failed, !Task.isCancelled else { return }
        do {
            let front = try await HeavenSplitterMaterial.makeSlashFront()
            guard !Task.isCancelled else { return }
            let trail = try await HeavenSplitterMaterial.makeSlashTrail()
            guard !Task.isCancelled else { return }
            let texture = HeavenSplitterRiftTexture.makeInteriorTexture(size: 256)
            let rift = try await HeavenSplitterMaterial.makeProgressiveRift(interiorTexture: texture)
            guard !Task.isCancelled else { return }
            resources = try Resources(front: front, trail: trail, rift: rift)
            ready = true
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
    }

    func sync(_ slashes: [StageActiveSlash], in parent: Entity, reduceMotion: Bool) {
        guard let resources else { return }
        let live = Set(slashes.map(\.id))
        for id in blades.keys.filter({ !live.contains($0) }) {
            blades.removeValue(forKey: id)?.root.removeFromParent()
        }
        for slash in slashes {
            let blade = blades[slash.id] ?? Blade(sweep: slash.sweep, resources: resources, parent: parent)
            blades[slash.id] = blade
            blade.update(slash, reduceMotion: reduceMotion)
        }
    }

    func reset() {
        for blade in blades.values { blade.root.removeFromParent() }
        blades.removeAll()
    }

    func teardown() {
        reset()
        resources = nil
        ready = false
        failed = false
    }

    private struct Resources {
        let front: ShaderGraphMaterial
        let trail: ShaderGraphMaterial
        let rift: ShaderGraphMaterial
        let frontMesh: MeshResource
        let trailMesh: MeshResource
        let riftMesh: MeshResource

        init(front: ShaderGraphMaterial, trail: ShaderGraphMaterial, rift: ShaderGraphMaterial) throws {
            self.front = front
            self.trail = trail
            self.rift = rift
            frontMesh = try HeavenSplitterMeshFactory.makeHorizontalRibbon(
                width: 1, halfHeight: StageSlashEffects.coreHalfHeight,
                segments: 96, name: "StageSlashFront"
            )
            trailMesh = try HeavenSplitterMeshFactory.makeHorizontalRibbon(
                width: 1, halfHeight: StageSlashEffects.glowHalfHeight,
                segments: 96, name: "StageSlashTrail"
            )
            riftMesh = try HeavenSplitterMeshFactory.makeRiftBand(
                width: 1, maxHeight: StageSlashEffects.riftHalfHeight * 2, segments: 96
            )
        }
    }

    private final class Blade {
        let root = Entity()
        let front: ModelEntity
        let trail: ModelEntity
        let rift: ModelEntity
        var frontMaterial: ShaderGraphMaterial
        var trailMaterial: ShaderGraphMaterial
        var riftMaterial: ShaderGraphMaterial

        init(sweep: StageSlashSweep, resources: Resources, parent: Entity) {
            root.name = "StageHeavenSplitter"
            root.position = sweep.point(progress: 0.5, depth: StageSlashSweep.presentationDepth)
            root.orientation = sweep.orientation
            root.scale.x = sweep.length * StageSlashSweep.presentationDepth

            frontMaterial = resources.front
            trailMaterial = resources.trail
            riftMaterial = resources.rift
            front = ModelEntity(mesh: resources.frontMesh, materials: [frontMaterial])
            trail = ModelEntity(mesh: resources.trailMesh, materials: [trailMaterial])
            rift = ModelEntity(mesh: resources.riftMesh, materials: [riftMaterial])
            front.name = "StageSlashFront"
            trail.name = "StageSlashTrail"
            rift.name = "StageSlashRift"
            // Keep the blade on its collision projection plane. Offset the
            // other layers slightly to establish depth order.
            trail.position.z = -0.001
            rift.position.z = -0.002
            root.addChild(rift)
            root.addChild(trail)
            root.addChild(front)
            parent.addChild(root)
        }

        func update(_ slash: StageActiveSlash, reduceMotion: Bool) {
            let fade = max(0, 1 - slash.afterglow / StageBalance.slashAfterglow)
            let progress = slash.progress
            let bladeOpacity: Float = slash.afterglow > 0 ? 0 : 1
            let flowPhase = progress * StageBalance.slashDuration + slash.afterglow

            HeavenSplitterMaterial.applySlashFront(
                &frontMaterial, slashProgress: progress, frontWidth: 0.014,
                frontIntensity: 1.55, opacity: bladeOpacity
            )
            HeavenSplitterMaterial.applySlashTrail(
                &trailMaterial, slashProgress: progress,
                trailLength: reduceMotion ? 0.12 : 0.32,
                trailFade: 0.9, intensity: 0.85, opacity: fade
            )
            HeavenSplitterMaterial.applyProgressiveRift(
                &riftMaterial, slashProgress: progress, riftOpenProgress: fade,
                riftEdgeGlow: 1.15, riftNoiseStrength: reduceMotion ? 0.25 : 0.65,
                flowPhase: flowPhase, opacity: reduceMotion ? 0 : fade
            )
            front.model?.materials = [frontMaterial]
            trail.model?.materials = [trailMaterial]
            rift.model?.materials = [riftMaterial]
            front.isEnabled = bladeOpacity > 0.02
            trail.isEnabled = fade > 0.02 && progress > 0.01
            rift.isEnabled = !reduceMotion && fade > 0.02 && progress > 0.02
        }
    }
}
