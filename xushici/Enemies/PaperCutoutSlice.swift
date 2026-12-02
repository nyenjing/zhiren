import simd

struct PaperCutoutPiece: Sendable {
    var mesh: EnemyMeshData
    var side: Float
}

struct PaperFaceDetail {
    var center: SIMD3<Float>
    var size: SIMD3<Float>
    var material: UInt32
}

enum PaperCutoutSlice {
    static func make(
        outline: [SIMD2<Float>],
        rimMaterials: [UInt32],
        details: [PaperFaceDetail],
        point: SIMD3<Float>,
        normal: SIMD3<Float>
    ) -> [PaperCutoutPiece] {
        let length = simd_length(normal)
        guard length.isFinite, length > 1e-6 else { return [] }
        let plane = Plane(point: point, normal: normal / length)
        let half = PaperCutoutMesh.thickness * 0.5
        let cells = Polygon2D.triangulate(outline).map { triangle in
            let corners = [triangle.x, triangle.y, triangle.z]
            let rim = corners.indices.map { index -> UInt32? in
                let corner = corners[index]
                let next = corners[(index + 1) % corners.count]
                return next == (corner + 1) % outline.count ? rimMaterials[corner] : nil
            }
            let prism = Prism(
                outline: corners.map { outline[$0] }, front: half, back: -half,
                paper: PaperCutoutMesh.paper, rim: rim
            )
            return Cell(corners: Set(corners), prism: prism)
        }
        guard cells.contains(where: { $0.prism.hasVolume(on: 1, plane: plane) }),
              cells.contains(where: { $0.prism.hasVolume(on: -1, plane: plane) }) else { return [] }

        var pieces: [PaperCutoutPiece] = []
        for side: Float in [1, -1] {
            var unvisited = Set(cells.indices.filter { cells[$0].prism.hasVolume(on: side, plane: plane) })
            while let seed = unvisited.min() {
                var pending = [seed]
                unvisited.remove(seed)
                var mesh = EnemyMeshData()
                while let index = pending.popLast() {
                    let cell = cells[index]
                    cell.prism.append(on: side, plane: plane, cap: PaperCutoutMesh.cutPaper, to: &mesh)
                    // The cells touch through an area only when their shared vertical face survives the cut.
                    let neighbors = unvisited.sorted().filter { neighbor in
                        let shared = cell.corners.intersection(cells[neighbor].corners)
                        return shared.count == 2 && shared.contains { corner in
                            let vertex = outline[corner]
                            return plane.distance(SIMD3(vertex.x, vertex.y, half)) * side > 0
                                || plane.distance(SIMD3(vertex.x, vertex.y, -half)) * side > 0
                        }
                    }
                    pending.append(contentsOf: neighbors)
                    unvisited.subtract(neighbors)
                }
                if mesh.triangleCount > 0 { pieces.append(PaperCutoutPiece(mesh: mesh, side: side)) }
            }
        }

        for detail in details {
            let box = detailPrism(detail)
            for side: Float in [1, -1] where box.hasVolume(on: side, plane: plane) {
                var clipped = EnemyMeshData()
                box.append(on: side, plane: plane, cap: detail.material, to: &clipped)
                guard !clipped.positions.isEmpty else { continue }
                let center = clipped.positions.reduce(.zero, +) / Float(clipped.positions.count)
                let owner = pieces.indices.filter { pieces[$0].side == side }.min { lhs, rhs in
                    distanceSquared(center, to: pieces[lhs]) < distanceSquared(center, to: pieces[rhs])
                }
                guard let owner else { continue }
                for (index, material) in clipped.materials.enumerated() {
                    let start = index * 3
                    pieces[owner].mesh.addTriangle(
                        clipped.positions[start], clipped.positions[start + 1], clipped.positions[start + 2],
                        material: material
                    )
                }
            }
        }
        return pieces
    }

    private static func detailPrism(_ detail: PaperFaceDetail) -> Prism {
        let c = detail.center
        let h = detail.size * 0.5
        return Prism(
            outline: [SIMD2(c.x - h.x, c.y - h.y), SIMD2(c.x + h.x, c.y - h.y),
                      SIMD2(c.x + h.x, c.y + h.y), SIMD2(c.x - h.x, c.y + h.y)],
            front: c.z + h.z, back: c.z - h.z,
            paper: detail.material, rim: Array(repeating: detail.material, count: 4)
        )
    }

    private static func distanceSquared(_ point: SIMD3<Float>, to piece: PaperCutoutPiece) -> Float {
        piece.mesh.positions.reduce(.infinity) { min($0, simd_distance_squared(point, $1)) }
    }

    private struct Cell {
        var corners: Set<Int>
        var prism: Prism
    }

    private struct Plane {
        var point: SIMD3<Float>
        var normal: SIMD3<Float>

        func distance(_ vertex: SIMD3<Float>) -> Float {
            let distance = simd_dot(vertex - point, normal)
            return abs(distance) <= 1e-6 ? 0 : distance
        }

        func crossing(from a: SIMD3<Float>, to b: SIMD3<Float>, distances: SIMD2<Float>) -> SIMD3<Float>? {
            guard distances.x * distances.y < 0 else { return nil }
            return a + (b - a) * (distances.x / (distances.x - distances.y))
        }

        func clip(_ vertices: [SIMD3<Float>], on side: Float) -> [SIMD3<Float>] {
            var result: [SIMD3<Float>] = []
            for index in vertices.indices {
                let a = vertices[index]
                let b = vertices[(index + 1) % vertices.count]
                let distances = SIMD2(distance(a), distance(b))
                if let seam = crossing(from: a, to: b, distances: distances) { result.append(seam) }
                if side * distances.y >= 0 { result.append(b) }
            }
            return result
        }
    }

    private struct Prism {
        private struct Face {
            var vertices: [SIMD3<Float>]
            var material: UInt32?
        }

        private let front: [SIMD3<Float>]
        private let back: [SIMD3<Float>]
        private let faces: [Face]

        init(outline: [SIMD2<Float>], front zFront: Float, back zBack: Float, paper: UInt32, rim: [UInt32?]) {
            front = outline.map { SIMD3($0.x, $0.y, zFront) }
            back = outline.map { SIMD3($0.x, $0.y, zBack) }
            var faces = [Face(vertices: front, material: paper), Face(vertices: back.reversed(), material: paper)]
            for index in outline.indices {
                let next = (index + 1) % outline.count
                faces.append(Face(vertices: [front[index], back[index], back[next], front[next]], material: rim[index]))
            }
            self.faces = faces
        }

        func hasVolume(on side: Float, plane: Plane) -> Bool {
            (front + back).contains { plane.distance($0) * side > 0 }
        }

        func append(on side: Float, plane: Plane, cap: UInt32, to mesh: inout EnemyMeshData) {
            for face in faces {
                guard let material = face.material else { continue }
                appendPolygon(plane.clip(face.vertices, on: side), material: material, to: &mesh)
            }

            // Intersect each convex prism independently so concave outlines retain all gaps in the section.
            let cutThroughVolume = hasVolume(on: -side, plane: plane)
            let cutAlongSharedFace = faces.contains { face in
                face.material == nil && face.vertices.allSatisfy { plane.distance($0) == 0 }
            }
            guard cutThroughVolume || cutAlongSharedFace else { return }
            let section = sectionVertices(plane: plane)
            appendPolygon(side > 0 ? section.reversed() : section, material: cap, to: &mesh)
        }

        private func sectionVertices(plane: Plane) -> [SIMD3<Float>] {
            var points: [SIMD3<Float>] = []
            for face in faces {
                for index in face.vertices.indices {
                    let a = face.vertices[index]
                    let b = face.vertices[(index + 1) % face.vertices.count]
                    let distances = SIMD2(plane.distance(a), plane.distance(b))
                    let candidate = distances.x == 0 ? a : plane.crossing(from: a, to: b, distances: distances)
                    if let candidate, !points.contains(where: { simd_distance_squared($0, candidate) < 1e-12 }) {
                        points.append(candidate)
                    }
                }
            }
            guard points.count >= 3 else { return [] }
            let center = points.reduce(.zero, +) / Float(points.count)
            let axis: SIMD3<Float> = abs(plane.normal.y) < 0.8 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            let tangent = simd_normalize(simd_cross(axis, plane.normal))
            let bitangent = simd_cross(plane.normal, tangent)
            func angle(_ point: SIMD3<Float>) -> Float {
                let offset = point - center
                return atan2(simd_dot(offset, bitangent), simd_dot(offset, tangent))
            }
            return points.sorted { angle($0) < angle($1) }
        }

        private func appendPolygon(_ vertices: [SIMD3<Float>], material: UInt32, to mesh: inout EnemyMeshData) {
            guard vertices.count >= 3 else { return }
            for index in 1..<(vertices.count - 1) {
                mesh.addTriangle(vertices[0], vertices[index], vertices[index + 1], material: material)
            }
        }
    }
}
