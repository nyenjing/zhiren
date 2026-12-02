import RealityKit
import UIKit
import simd

@MainActor
final class PaperCutoutDebris {
    private static let cutPaper = UnlitMaterial(color: UIColor(red: 0.98, green: 0.944, blue: 0.865, alpha: 1))

    private struct Fragment {
        let entity: ModelEntity
        let floorSamples: [SIMD3<Float>]
        let spinAxis: SIMD3<Float>
        var velocity: SIMD3<Float>
        var spinSpeed: Float
    }

    private let root = Entity()
    private let floor: Float
    private let life: Float
    private var age: Float = 0
    private var fragments: [Fragment] = []

    init?(
        pieces: [PaperCutoutPiece],
        transform: Transform,
        separation: SIMD3<Float>,
        parent: Entity,
        materials: [any Material],
        floor: Float,
        reduceMotion: Bool
    ) {
        guard pieces.count >= 2, materials.count == Int(PaperCutoutMesh.cutPaper) else { return nil }
        self.floor = floor
        life = reduceMotion ? 1.05 : 1.38
        root.name = "PaperCutoutDebris"

        let fragmentMaterials = materials + [Self.cutPaper]
        let separationMagnitude = simd_length(separation)
        let normal = separationMagnitude > 1e-5 ? separation / separationMagnitude : SIMD3<Float>(1, 0, 0)
        for piece in pieces {
            guard let first = piece.mesh.positions.first else { return nil }
            let bounds = piece.mesh.positions.reduce(into: (min: first, max: first)) { bounds, point in
                bounds.min = simd_min(bounds.min, point)
                bounds.max = simd_max(bounds.max, point)
            }
            let pivot = (bounds.min + bounds.max) * 0.5
            let positions = piece.mesh.positions.map { $0 - pivot }
            var descriptor = MeshDescriptor(name: "PaperFragment")
            descriptor.positions = MeshBuffer(positions)
            descriptor.normals = MeshBuffer(piece.mesh.normals)
            descriptor.primitives = .triangles(piece.mesh.indices)
            descriptor.materials = .perFace(piece.mesh.materials)
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }

            let entity = ModelEntity(mesh: mesh, materials: fragmentMaterials)
            entity.name = "PaperFragment"
            entity.transform = transform
            entity.position += transform.rotation.act(pivot * transform.scale)
            root.addChild(entity)

            let spin = simd_normalize(SIMD3<Float>(0.86, 0.12, 0.48 * piece.side))
            fragments.append(Fragment(
                entity: entity,
                floorSamples: Array(Set(positions.map { $0 * transform.scale })),
                spinAxis: transform.rotation.act(spin * piece.side),
                velocity: normal * piece.side * (reduceMotion ? 0.36 : 0.8) + SIMD3(0, 0.48, 0),
                spinSpeed: reduceMotion ? 2.2 : 4.2
            ))
        }

        parent.addChild(root)
    }

    /// Advances fragments in stage space. Returns true after removing the effect.
    func tick(_ dt: Float) -> Bool {
        age += dt
        if age >= life {
            remove()
            return true
        }

        let fade = min(1, (life - age) / 0.36)
        for index in fragments.indices {
            var fragment = fragments[index]
            let entity = fragment.entity
            fragment.velocity.y -= dt * 8.2
            entity.position += fragment.velocity * dt
            entity.orientation = simd_quatf(angle: fragment.spinSpeed * dt, axis: fragment.spinAxis) * entity.orientation

            let localUp = entity.orientation.inverse.act(SIMD3<Float>(0, 1, 0))
            let bottom = fragment.floorSamples.reduce(Float.infinity) { min($0, simd_dot(localUp, $1)) }
            let penetration = floor - (entity.position.y + bottom)
            if penetration > 0 {
                entity.position.y += penetration
                fragment.velocity.y = max(0, fragment.velocity.y)
                let friction = max(0, 1 - dt * 6)
                fragment.velocity.x *= friction
                fragment.velocity.z *= friction
                fragment.spinSpeed *= max(0, 1 - dt * 3)
            }
            if fade < 1 { entity.components.set(OpacityComponent(opacity: fade)) }
            fragments[index] = fragment
        }
        return false
    }

    func remove() {
        root.removeFromParent()
    }
}
