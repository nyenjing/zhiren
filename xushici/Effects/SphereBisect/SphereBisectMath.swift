//
//  SphereBisectMath.swift
//  xushici
//
//  One cut cycle, and the pose that keeps both pieces readable from the
//  seated camera (looking toward -Z, so the object sees the camera at +Z).
//

import simd

enum SphereBisectPhase: Equatable, Sendable {
    case intact
    case telegraph
    case separate
    case hold
    case rejoin
    case gap
}

struct SphereBisectPose: Equatable, Sendable {
    var phase: SphereBisectPhase
    var separation: Float
    var seam: Float
}

struct SphereBisectLayout: Equatable, Sendable {
    var positivePosition: SIMD3<Float>
    var negativePosition: SIMD3<Float>
    var positiveAngle: Float
    var negativeAngle: Float
    var hingeAxis: SIMD3<Float>
    var capsVisible: Bool
    var seamOpacity: Float
}

enum SphereBisectMath {
    /// Camera-relative direction from a content point toward the wearer.
    static let towardCamera = SIMD3<Float>(0, 0, 1)

    static func pose(localTime: Float, durations: SphereBisectDurations) -> SphereBisectPose {
        let cycle = max(durations.cycle, 0.001)
        var time = localTime.truncatingRemainder(dividingBy: cycle)
        if time < 0 { time += cycle }

        let marks: [(SphereBisectPhase, Float)] = [
            (.intact, durations.intact),
            (.telegraph, durations.telegraph),
            (.separate, durations.separate),
            (.hold, durations.hold),
            (.rejoin, durations.rejoin),
            (.gap, durations.gap),
        ]
        var cursor: Float = 0
        for (phase, length) in marks {
            let end = cursor + length
            if time <= end || phase == .gap {
                let u = length > 1e-4 ? min(max((time - cursor) / length, 0), 1) : 1
                return pose(phase: phase, unit: u)
            }
            cursor = end
        }
        return SphereBisectPose(phase: .gap, separation: 0, seam: 0)
    }

    static func layout(
        pose: SphereBisectPose,
        normal: SIMD3<Float>,
        separationDistance: Float,
        maxOpenAngle: Float
    ) -> SphereBisectLayout {
        let nLength = simd_length(normal)
        let n = nLength > 1e-4 ? normal / nLength : SIMD3<Float>(0, 1, 0)
        let amount = min(max(pose.separation, 0), 1)
        let travel = n * (separationDistance * amount)

        // A cut facing the camera stacks both discs on the same screen point.
        // Slide them apart sideways only in proportion to that alignment.
        let facing = abs(simd_dot(n, towardCamera))
        let lateral = simd_cross(towardCamera, SIMD3(0, 1, 0))
        let slide = lateral * (separationDistance * 1.15 * facing * amount)

        let hinge = hingeAxis(normal: n)
        // Each angle is signed so that piece's cut normal swings toward the camera.
        let positiveOpen = amount * openingAngle(capNormal: -n, hinge: hinge, maxOpenAngle: maxOpenAngle)
        let negativeOpen = amount * openingAngle(capNormal: n, hinge: hinge, maxOpenAngle: maxOpenAngle)

        return SphereBisectLayout(
            positivePosition: travel + slide,
            negativePosition: -travel - slide,
            positiveAngle: positiveOpen,
            negativeAngle: negativeOpen,
            hingeAxis: hinge,
            capsVisible: amount > 0.04,
            seamOpacity: min(max(pose.seam, 0), 1)
        )
    }

    // MARK: - Private

    private static func pose(phase: SphereBisectPhase, unit: Float) -> SphereBisectPose {
        switch phase {
        case .intact:
            return SphereBisectPose(phase: phase, separation: 0, seam: 0)
        case .telegraph:
            return SphereBisectPose(phase: phase, separation: 0, seam: unit)
        case .separate:
            let eased = easeOutCubic(unit)
            return SphereBisectPose(phase: phase, separation: eased, seam: 1 - unit)
        case .hold:
            return SphereBisectPose(phase: phase, separation: 1, seam: 0)
        case .rejoin:
            return SphereBisectPose(phase: phase, separation: 1 - easeInOut(unit), seam: 0)
        case .gap:
            return SphereBisectPose(phase: phase, separation: 0, seam: 0)
        }
    }

    /// Axis that swings `capNormal` toward the camera. Falls back to world X.
    private static func hingeAxis(normal: SIMD3<Float>) -> SIMD3<Float> {
        let axis = simd_cross(normal, towardCamera)
        let length = simd_length(axis)
        if length > 1e-4 { return axis / length }
        return SIMD3(1, 0, 0)
    }

    private static func openingAngle(capNormal: SIMD3<Float>, hinge: SIMD3<Float>, maxOpenAngle: Float) -> Float {
        let cap = simd_length(capNormal) > 1e-4 ? simd_normalize(capNormal) : SIMD3<Float>(0, 1, 0)
        let alignment = simd_dot(cap, towardCamera)
        if alignment > 0.92 { return 0 }
        let needed = acos(min(max(alignment, -1), 1))
        let capAngle = min(max(maxOpenAngle, 0), needed)
        // Keep the hinge's right-hand sense: positive angle moves `cap` toward the camera
        // only when `hinge` matches cross(cap, towardCamera).
        let sense = simd_dot(simd_cross(cap, towardCamera), hinge)
        return sense >= 0 ? capAngle : -capAngle
    }

    private static func easeOutCubic(_ t: Float) -> Float {
        let u = 1 - min(max(t, 0), 1)
        return 1 - u * u * u
    }

    private static func easeInOut(_ t: Float) -> Float {
        let u = min(max(t, 0), 1)
        if u < 0.5 { return 4 * u * u * u }
        let v = -2 * u + 2
        return 1 - (v * v * v) / 2
    }
}
