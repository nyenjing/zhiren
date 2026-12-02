import Foundation
import simd

struct StageSlashStroke: Equatable, Sendable {
    // Ordered finger samples in the wearer's view plane, in metres relative to the head.
    var start: SIMD2<Float>
    var end: SIMD2<Float>
    var viewUp = SIMD3<Float>(0, 1, 0)
}

struct StageSlashView {
    let forward: SIMD3<Float>
    let right: SIMD3<Float>
    let up: SIMD3<Float>

    init(forward: SIMD3<Float>, up: SIMD3<Float>) {
        self.forward = simd_length_squared(forward) > 1e-6 ? simd_normalize(forward) : SIMD3(0, 0, -1)
        let side = simd_cross(self.forward, up)
        let fallbackUp: SIMD3<Float> = abs(self.forward.y) > 0.9 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
        right = simd_normalize(simd_length_squared(side) > 1e-6 ? side : simd_cross(self.forward, fallbackUp))
        self.up = simd_cross(right, self.forward)
    }
}

struct StageDollPose: Equatable, Sendable {
    let position: SIMD3<Float>
    let orientation: simd_quatf

    init(_ doll: PaperDollState) {
        let yaw = simd_quatf(angle: doll.yaw, axis: SIMD3(0, 1, 0))
        let pitch = simd_quatf(angle: doll.pitch, axis: SIMD3(1, 0, 0))
        let roll = simd_quatf(angle: doll.roll, axis: SIMD3(0, 0, 1))
        position = doll.position + yaw.act(doll.visualOffset)
        orientation = yaw * pitch * roll
    }

    func worldPoint(_ local: SIMD3<Float>) -> SIMD3<Float> {
        position + orientation.act(local)
    }

    func localPoint(_ world: SIMD3<Float>) -> SIMD3<Float> {
        orientation.inverse.act(world - position)
    }
}

struct StageSlashContact: Equatable, Sendable {
    let position: SIMD3<Float>
    let progress: Float
    let depth: Float
    let sweep: StageSlashSweep
}

struct StageSlashSweep: Equatable, Sendable {
    let origin: SIMD3<Float>
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let aim: SIMD3<Float>
    let travel: SIMD3<Float>
    let normal: SIMD3<Float>
    let length: Float
    private let startSlope: Float

    static let presentationDepth: Float = 0.45
    // Reference view at unit depth. The actual headset viewport varies with fit.
    static let viewportHalfTangents = SIMD2<Float>(0.90, 0.76)
    static let viewportCoverage: Float = 0.80

    init?(cast: StageCastRequest) {
        guard let stroke = cast.stroke else { return nil }
        let delta = stroke.end - stroke.start
        let span = simd_length(delta)
        guard span > 1e-4 else { return nil }
        let view = StageSlashView(forward: cast.aim, up: stroke.viewUp)
        let direction = delta / span
        origin = cast.origin
        aim = view.forward
        travel = view.right * direction.x + view.up * direction.y

        let midpoint = (stroke.start + stroke.end) * 0.5
        let referenceDepth: Float = 2.35
        let side = min(0.65, max(-0.65, midpoint.x))
        // A level gaze defaults to the doll's chest. Looking down already lowers the blade.
        let gazeHeight = origin.y + aim.y * referenceDepth
        let chestBias = min(0, max(-0.90, (0.80 - gazeHeight) / max(0.5, view.up.y)))
        let height = chestBias + min(0.40, max(-0.52, midpoint.y + 0.30))
        let center = SIMD2(side, height) / referenceDepth

        var lower: Float = -.infinity
        var upper: Float = .infinity
        for axis in 0..<2 where abs(direction[axis]) > 1e-6 {
            let bound = Self.viewportHalfTangents[axis]
            let first = (-bound - center[axis]) / direction[axis]
            let last = (bound - center[axis]) / direction[axis]
            lower = max(lower, min(first, last))
            upper = min(upper, max(first, last))
        }
        let inset = (upper - lower) * (1 - Self.viewportCoverage) * 0.5
        let first = center + direction * (lower + inset)
        let last = center + direction * (upper - inset)
        let firstRay = aim + view.right * first.x + view.up * first.y
        start = origin + firstRay
        end = origin + aim + view.right * last.x + view.up * last.y
        length = (upper - lower) * Self.viewportCoverage
        startSlope = simd_dot(first, direction)
        normal = simd_normalize(simd_cross(travel, firstRay))
    }

    var orientation: simd_quatf {
        simd_quatf(simd_float3x3(columns: (travel, simd_cross(travel, aim), -aim)))
    }

    /// The visible blade and every target at this progress share a ray from the cast viewpoint.
    func point(progress: Float, depth: Float) -> SIMD3<Float> {
        origin + (start - origin + travel * (progress * length)) * depth
    }

    /// Intersect each prism of the extruded silhouette with the cut plane.
    /// Clip that section between the blade rays for this frame, at every forward depth.
    func contact(with doll: PaperDollState, from previous: Float, to progress: Float) -> StageSlashContact? {
        let pose = StageDollPose(doll)
        let center = pose.worldPoint(SIMD3(0, 0.6, 0)) - origin
        let radius: Float = 0.65
        guard abs(simd_dot(center, normal)) <= radius,
              simd_dot(center, aim) >= Self.presentationDepth - radius else { return nil }

        let localOrigin = pose.localPoint(origin)
        let localNormal = pose.orientation.inverse.act(normal)
        let localTravel = pose.orientation.inverse.act(travel)
        let localAim = pose.orientation.inverse.act(aim)
        let prisms = doll.hurt ? Self.hurtPrisms : Self.intactPrisms
        let distances = prisms.vertices.map { simd_dot($0 - localOrigin, localNormal) }
        // Mere tangent contact has no cut surface.
        guard distances.contains(where: { $0 > 1e-5 }),
              distances.contains(where: { $0 < -1e-5 }) else { return nil }

        let lowerSlope = startSlope + previous * length
        let upperSlope = startSlope + progress * length
        var first: SIMD2<Float>?
        for prism in prisms.indices {
            var section: [SIMD2<Float>] = []
            for (firstIndex, secondIndex) in Self.prismEdges {
                let a = prism[firstIndex]
                let b = prism[secondIndex]
                let da = distances[a]
                let db = distances[b]
                let vertex: SIMD3<Float>
                if abs(da) <= 1e-6 {
                    vertex = prisms.vertices[a]
                } else if abs(db) <= 1e-6 {
                    vertex = prisms.vertices[b]
                } else if (da < 0) != (db < 0) {
                    vertex = prisms.vertices[a] + (prisms.vertices[b] - prisms.vertices[a]) * (da / (da - db))
                } else {
                    continue
                }
                let offset = vertex - localOrigin
                let point = SIMD2(simd_dot(offset, localTravel), simd_dot(offset, localAim))
                if !section.contains(where: { simd_distance_squared($0, point) < 1e-12 }) {
                    section.append(point)
                }
            }
            guard section.count >= 3 else { continue }
            let center = section.reduce(.zero, +) / Float(section.count)
            section.sort {
                atan2($0.y - center.y, $0.x - center.x) < atan2($1.y - center.y, $1.x - center.x)
            }
            section = Self.clip(section, normal: SIMD2(0, 1), offset: Self.presentationDepth)
            section = Self.clip(section, normal: SIMD2(1, -lowerSlope))
            section = Self.clip(section, normal: SIMD2(-1, upperSlope))
            for point in section {
                let candidate = SIMD2(point.x / point.y, point.y)
                if first.map({ candidate.x < $0.x || (candidate.x == $0.x && candidate.y < $0.y) }) ?? true {
                    first = candidate
                }
            }
        }
        guard let first else { return nil }
        let reached = min(progress, max(previous, (first.x - startSlope) / length))
        return StageSlashContact(position: point(progress: reached, depth: first.y), progress: reached, depth: first.y, sweep: self)
    }

    private static func clip(_ polygon: [SIMD2<Float>], normal: SIMD2<Float>, offset: Float = 0) -> [SIMD2<Float>] {
        guard var previous = polygon.last else { return [] }
        var clipped: [SIMD2<Float>] = []
        for point in polygon {
            let a = simd_dot(previous, normal) - offset
            let b = simd_dot(point, normal) - offset
            if (a >= 0) != (b >= 0) {
                clipped.append(previous + (point - previous) * (a / (a - b)))
            }
            if b >= 0 { clipped.append(point) }
            previous = point
        }
        return clipped
    }

    private struct Prisms {
        let vertices: [SIMD3<Float>]
        let indices: [[Int]]

        init(hurt: Bool) {
            let outline = PaperCutoutMesh.outlinePoints(hurt: hurt)
            let half = PaperCutoutMesh.thickness * 0.5
            vertices = outline.map { SIMD3($0.x, $0.y, half) } + outline.map { SIMD3($0.x, $0.y, -half) }
            indices = Polygon2D.triangulate(outline).map { triangle in
                let face = [triangle.x, triangle.y, triangle.z]
                return face + face.map { $0 + outline.count }
            }
        }
    }

    private static let intactPrisms = Prisms(hurt: false)
    private static let hurtPrisms = Prisms(hurt: true)
    private static let prismEdges = [(0, 1), (1, 2), (2, 0), (3, 4), (4, 5), (5, 3), (0, 3), (1, 4), (2, 5)]
}

struct StageActiveSlash: Identifiable, Equatable, Sendable {
    let id: Int
    let sweep: StageSlashSweep
    var progress: Float = 0
    var afterglow: Float = 0
    var hitDollIDs: Set<Int> = []
}

struct StageSlashHit: Equatable, Sendable {
    let contact: StageSlashContact
    let pose: StageDollPose
    let hurt: Bool
    let lethal: Bool

    var localPoint: SIMD3<Float> { pose.localPoint(contact.position) }
    var localNormal: SIMD3<Float> { pose.orientation.inverse.act(contact.sweep.normal) }
}
