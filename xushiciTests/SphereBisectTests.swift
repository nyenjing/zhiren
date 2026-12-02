//
//  SphereBisectTests.swift
//  xushiciTests
//

import Testing
import simd
@testable import xushici

@MainActor
struct SphereBisectTests {
    @Test func halvesStayOnTheirSideOfThePlane() {
        let normal = simd_normalize(SIMD3<Float>(0.35, 0.85, 0.4))
        let offset: Float = 0.03
        let pair = SphereBisectGeometry.makePair(radius: 0.14, normal: normal, offset: offset, rings: 12, segments: 24)

        for position in pair.positiveShell.positions {
            #expect(simd_dot(position, pair.normal) >= offset - 0.002)
        }
        for position in pair.negativeShell.positions {
            #expect(simd_dot(position, pair.normal) <= offset + 0.002)
        }
        #expect(pair.positiveShell.indices.count > 30)
        #expect(pair.negativeShell.indices.count > 30)
    }

    @Test func capSitsOnTheCutAndFacesOut() {
        let pair = SphereBisectGeometry.makePair(radius: 0.14, normal: SIMD3(0, 1, 0), offset: 0.04, rings: 8, segments: 16)
        let radius: Float = 0.14
        let offset: Float = 0.04
        let expectedRadius = sqrt(radius * radius - offset * offset)
        #expect(abs(pair.capRadius - expectedRadius) < 0.0001)
        #expect(abs(simd_dot(pair.capCenter, pair.normal) - 0.04) < 0.0001)
        for position in pair.positiveCap.positions {
            #expect(abs(simd_dot(position, pair.normal) - 0.04) < 0.0008)
        }
        #expect(outwardFraction(pair.positiveShell) > 0.9)
        #expect(outwardFraction(pair.negativeShell) > 0.9)
        #expect(triangleFacesStoredNormal(pair.positiveCap))
        #expect(triangleFacesStoredNormal(pair.negativeCap))
    }

    @Test func holdSeparatesAndFrontCutSlidesSideways() {
        let durations = SphereBisectDurations.standard
        let holdTime = durations.intact + durations.telegraph + durations.separate + durations.hold * 0.5
        let pose = SphereBisectMath.pose(localTime: holdTime, durations: durations)
        #expect(pose.phase == .hold)
        #expect(pose.separation == 1)
        #expect(pose.seam == 0)

        let horizontal = SphereBisectMath.layout(
            pose: pose,
            normal: SIMD3(0, 1, 0),
            separationDistance: 0.16,
            maxOpenAngle: 0.95
        )
        #expect(horizontal.positivePosition.y > 0.1)
        #expect(abs(horizontal.positivePosition.x) < 0.02)
        #expect(horizontal.capsVisible)
        #expect(horizontal.positiveAngle * horizontal.negativeAngle < 0)

        let depth = SphereBisectMath.layout(
            pose: pose,
            normal: SIMD3(0, 0, 1),
            separationDistance: 0.16,
            maxOpenAngle: 0.95
        )
        #expect(depth.positivePosition.z > 0.1)
        #expect(abs(depth.positivePosition.x) > 0.1)
        #expect(depth.negativePosition.x * depth.positivePosition.x < 0)
    }

    @Test func seamOnlyShowsBeforeTheHalvesPart() {
        let durations = SphereBisectDurations.standard
        let intact = SphereBisectMath.pose(localTime: 0.01, durations: durations)
        #expect(intact.phase == .intact)
        #expect(intact.seam == 0)

        let telegraph = SphereBisectMath.pose(
            localTime: durations.intact + durations.telegraph * 0.5,
            durations: durations
        )
        #expect(telegraph.phase == .telegraph)
        #expect(telegraph.separation == 0)
        #expect(abs(telegraph.seam - 0.5) < 0.001)

        let closed = SphereBisectMath.layout(
            pose: intact,
            normal: SIMD3(1, 0, 0),
            separationDistance: 0.16,
            maxOpenAngle: 0.95
        )
        #expect(!closed.capsVisible)
        #expect(simd_length(closed.positivePosition) < 0.0001)
    }

    private func outwardFraction(_ mesh: SphereBisectHalfMesh) -> Float {
        var good = 0
        var total = 0
        var index = 0
        while index + 2 < mesh.indices.count {
            let a = Int(mesh.indices[index])
            let b = Int(mesh.indices[index + 1])
            let c = Int(mesh.indices[index + 2])
            index += 3
            let geometric = simd_cross(mesh.positions[b] - mesh.positions[a], mesh.positions[c] - mesh.positions[a])
            if simd_length_squared(geometric) < 1e-10 { continue }
            let radial = mesh.positions[a] + mesh.positions[b] + mesh.positions[c]
            if simd_length_squared(radial) < 1e-10 { continue }
            total += 1
            if simd_dot(geometric, radial) > 0 { good += 1 }
        }
        return total == 0 ? 0 : Float(good) / Float(total)
    }

    private func triangleFacesStoredNormal(_ mesh: SphereBisectHalfMesh) -> Bool {
        var index = 0
        while index + 2 < mesh.indices.count {
            let a = Int(mesh.indices[index])
            let b = Int(mesh.indices[index + 1])
            let c = Int(mesh.indices[index + 2])
            index += 3
            let geometric = simd_cross(mesh.positions[b] - mesh.positions[a], mesh.positions[c] - mesh.positions[a])
            if simd_length_squared(geometric) < 1e-10 { continue }
            return simd_dot(simd_normalize(geometric), mesh.normals[a]) > 0.5
        }
        return false
    }
}
