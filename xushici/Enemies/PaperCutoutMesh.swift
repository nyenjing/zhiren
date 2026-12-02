//
//  PaperCutoutMesh.swift
//  xushici
//
//  Scheme C: one closed silhouette extruded 4 cm.
//  Intact keeps both arms. The hurt mesh drops the left arm and paints
//  that new edge plaster. Eyes and the seal are small boxes on the front.
//

import simd

enum PaperCutoutMesh {
    static let height: Float = 1.2
    static let thickness: Float = 0.04

    static let paper: UInt32 = 0
    static let edge: UInt32 = 1
    static let ink: UInt32 = 2
    static let seal: UInt32 = 3
    static let plaster: UInt32 = 4
    static let cutPaper: UInt32 = 5

    static func intact() -> EnemyMeshData {
        build(missingLeftArm: false)
    }

    static func missingLeftArm() -> EnemyMeshData {
        build(missingLeftArm: true)
    }

    static func outlinePoints(hurt: Bool) -> [SIMD2<Float>] {
        outline(missingLeftArm: hurt).points
    }

    static func slice(hurt: Bool, point: SIMD3<Float>, normal: SIMD3<Float>) -> [PaperCutoutPiece] {
        let ring = outline(missingLeftArm: hurt)
        return PaperCutoutSlice.make(
            outline: ring.points,
            rimMaterials: ring.points.indices.map { ring.cutEdges.contains($0) ? plaster : edge },
            details: faceDetails,
            point: point,
            normal: normal
        )
    }

    private static func build(missingLeftArm: Bool) -> EnemyMeshData {
        let ring = outline(missingLeftArm: missingLeftArm)
        var mesh = EnemyMeshData()
        let half = thickness * 0.5
        let frontZ = half
        let backZ = -half

        let triangles = Polygon2D.triangulate(ring.points)
        for triangle in triangles {
            let a = ring.points[triangle.x]
            let b = ring.points[triangle.y]
            let c = ring.points[triangle.z]
            mesh.addTriangle(
                SIMD3(a.x, a.y, frontZ),
                SIMD3(b.x, b.y, frontZ),
                SIMD3(c.x, c.y, frontZ),
                material: paper
            )
            mesh.addTriangle(
                SIMD3(c.x, c.y, backZ),
                SIMD3(b.x, b.y, backZ),
                SIMD3(a.x, a.y, backZ),
                material: paper
            )
        }

        let count = ring.points.count
        for index in 0..<count {
            let next = (index + 1) % count
            let material = ring.cutEdges.contains(index) ? plaster : edge
            let a = SIMD3(ring.points[index].x, ring.points[index].y, frontZ)
            let b = SIMD3(ring.points[next].x, ring.points[next].y, frontZ)
            let c = SIMD3(ring.points[next].x, ring.points[next].y, backZ)
            let d = SIMD3(ring.points[index].x, ring.points[index].y, backZ)
            let outward = sideOutward(ring.points[index], ring.points[next])
            addSide(a, b, c, d, outward: outward, material: material, into: &mesh)
        }

        for detail in faceDetails {
            addBox(center: detail.center, size: detail.size, material: detail.material, into: &mesh)
        }
        return mesh
    }

    private struct Outline {
        var points: [SIMD2<Float>]
        /// Edge start indices whose rim is the plaster cut.
        var cutEdges: Set<Int>
    }

    private static let intactOutline = makeOutline(missingLeftArm: false)
    private static let hurtOutline = makeOutline(missingLeftArm: true)

    private static func outline(missingLeftArm: Bool) -> Outline {
        missingLeftArm ? hurtOutline : intactOutline
    }

    /// CCW in the XY plane, viewed from the front (+Z).
    private static func makeOutline(missingLeftArm: Bool) -> Outline {
        let hemY: Float = 0
        let hemX: Float = 0.24
        let attachLowY: Float = 0.54
        let attachHighY: Float = 0.72
        let shoulderY: Float = 0.90
        let headCenter = SIMD2<Float>(0, 1.04)
        let headRadius: Float = 0.16

        func edgeX(_ y: Float) -> Float {
            let t = (y - hemY) / (shoulderY - hemY)
            return hemX + (0.07 - hemX) * t
        }

        var points: [SIMD2<Float>] = [
            SIMD2(-hemX, hemY),
            SIMD2(hemX, hemY),
            SIMD2(edgeX(attachLowY), attachLowY),
            SIMD2(0.32, 0.52),
            SIMD2(0.36, 0.66),
            SIMD2(edgeX(attachHighY), attachHighY)
        ]

        let rightShoulder = SIMD2(edgeX(shoulderY), shoulderY)
        let leftShoulder = SIMD2(-rightShoulder.x, rightShoulder.y)
        points.append(projected(rightShoulder, onto: headCenter, radius: headRadius))
        points.append(contentsOf: headArc(from: rightShoulder, to: leftShoulder, center: headCenter, radius: headRadius))
        points.append(projected(leftShoulder, onto: headCenter, radius: headRadius))

        points.append(SIMD2(-edgeX(attachHighY), attachHighY))
        var cutEdges = Set<Int>()
        if missingLeftArm {
            cutEdges.insert(points.count - 1)
            points.append(SIMD2(-edgeX(attachLowY), attachLowY))
        } else {
            points.append(SIMD2(-0.36, 0.66))
            points.append(SIMD2(-0.32, 0.52))
            points.append(SIMD2(-edgeX(attachLowY), attachLowY))
        }
        return Outline(points: points, cutEdges: cutEdges)
    }

    private static func projected(_ point: SIMD2<Float>, onto center: SIMD2<Float>, radius: Float) -> SIMD2<Float> {
        let delta = point - center
        let length = simd_length(delta)
        guard length > 1e-5 else { return center + SIMD2(radius, 0) }
        return center + delta / length * radius
    }

    /// The long arc over the top of the head, not the short arc buried in the robe.
    private static func headArc(
        from right: SIMD2<Float>,
        to left: SIMD2<Float>,
        center: SIMD2<Float>,
        radius: Float
    ) -> [SIMD2<Float>] {
        let start = atan2(right.y - center.y, right.x - center.x)
        var end = atan2(left.y - center.y, left.x - center.x)
        if end < start { end += 2 * .pi }
        let steps = 12
        return (1..<steps).map { step in
            let t = Float(step) / Float(steps)
            let angle = start + (end - start) * t
            return center + SIMD2(cos(angle), sin(angle)) * radius
        }
    }

    private static func sideOutward(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD3<Float> {
        let edge = b - a
        let flat = SIMD2(edge.y, -edge.x)
        let length = simd_length(flat)
        let direction = length > 1e-6 ? flat / length : SIMD2<Float>(1, 0)
        return SIMD3(direction.x, direction.y, 0)
    }

    private static func addSide(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        _ d: SIMD3<Float>,
        outward: SIMD3<Float>,
        material: UInt32,
        into mesh: inout EnemyMeshData
    ) {
        let trial = simd_cross(d - a, c - a)
        let facesOut = simd_dot(trial, outward) > 0
        if facesOut {
            mesh.addTriangle(a, d, c, material: material)
            mesh.addTriangle(a, c, b, material: material)
        } else {
            mesh.addTriangle(a, b, c, material: material)
            mesh.addTriangle(a, c, d, material: material)
        }
    }

    private static let faceDetails: [PaperFaceDetail] = {
        let z = thickness * 0.5 + 0.006
        let eyeSize = SIMD3<Float>(0.042, 0.012, 0.008)
        return [
            PaperFaceDetail(center: SIMD3(-0.055, 1.04, z), size: eyeSize, material: ink),
            PaperFaceDetail(center: SIMD3(0.055, 1.04, z), size: eyeSize, material: ink),
            PaperFaceDetail(center: SIMD3(0, 0.58, z), size: SIMD3(0.055, 0.055, 0.008), material: seal)
        ]
    }()

    private static func addBox(
        center: SIMD3<Float>,
        size: SIMD3<Float>,
        material: UInt32,
        into mesh: inout EnemyMeshData
    ) {
        let hx = size.x * 0.5
        let hy = size.y * 0.5
        let hz = size.z * 0.5
        let c = center
        let corners: [SIMD3<Float>] = [
            c + SIMD3(-hx, -hy, -hz),
            c + SIMD3(hx, -hy, -hz),
            c + SIMD3(hx, hy, -hz),
            c + SIMD3(-hx, hy, -hz),
            c + SIMD3(-hx, -hy, hz),
            c + SIMD3(hx, -hy, hz),
            c + SIMD3(hx, hy, hz),
            c + SIMD3(-hx, hy, hz)
        ]
        func face(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            mesh.addTriangle(corners[a], corners[b], corners[c], material: material)
            mesh.addTriangle(corners[a], corners[c], corners[d], material: material)
        }
        face(4, 5, 6, 7)
        face(1, 0, 3, 2)
        face(7, 6, 2, 3)
        face(4, 7, 3, 0)
        face(5, 4, 0, 1)
        face(6, 5, 1, 2)
    }
}
