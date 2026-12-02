//
//  HandJointMath.swift
//  xushici
//

import ARKit
import simd

/// Soft-repulsion sample (world space). Shared by hand tracking + particle field.
struct HandRepulsionSample: Sendable {
    var position: SIMD3<Float>
    var radius: Float
}

struct JointTrackMask: Equatable {
    var wrist = false
    var thumbTip = false
    var thumbKnuckle = false
    var indexTip = false
    var indexKnuckle = false
    var middleTip = false
    var middleKnuckle = false
    var ringTip = false
    var ringKnuckle = false
    var littleTip = false
    var littleKnuckle = false

    var compactText: String {
        func bit(_ ok: Bool) -> String { ok ? "1" : "0" }
        return [
            "W\(bit(wrist))",
            "T\(bit(thumbTip))\(bit(thumbKnuckle))",
            "I\(bit(indexTip))\(bit(indexKnuckle))",
            "M\(bit(middleTip))\(bit(middleKnuckle))",
            "R\(bit(ringTip))\(bit(ringKnuckle))",
            "L\(bit(littleTip))\(bit(littleKnuckle))"
        ].joined(separator: " ")
    }
}

enum HandFinger: CaseIterable {
    case thumb, index, middle, ring, little

    var tip: HandSkeleton.JointName {
        switch self {
        case .thumb: .thumbTip
        case .index: .indexFingerTip
        case .middle: .middleFingerTip
        case .ring: .ringFingerTip
        case .little: .littleFingerTip
        }
    }

    var knuckle: HandSkeleton.JointName {
        switch self {
        case .thumb: .thumbKnuckle
        case .index: .indexFingerKnuckle
        case .middle: .middleFingerKnuckle
        case .ring: .ringFingerKnuckle
        case .little: .littleFingerKnuckle
        }
    }
}

struct PalmFacingMetrics: Equatable {
    var leftDot: Float?
    var rightDot: Float?
    /// Angle from perfect facing for the worse hand, degrees. nil if unknown.
    var worseAngleDegrees: Float?
    var okAt90: Bool = false

    var leftDotText: String {
        guard let leftDot else { return "—" }
        return String(format: "%.2f", leftDot)
    }

    var rightDotText: String {
        guard let rightDot else { return "—" }
        return String(format: "%.2f", rightDot)
    }

    var angleText: String {
        guard let worseAngleDegrees else { return "—" }
        return String(format: "%.0f°", worseAngleDegrees)
    }
}

enum HandJointMath {
    static func worldPosition(
        of jointName: HandSkeleton.JointName,
        in anchor: HandAnchor
    ) -> SIMD3<Float>? {
        guard let skeleton = anchor.handSkeleton else { return nil }
        let joint = skeleton.joint(jointName)
        guard joint.isTracked else { return nil }
        let matrix = anchor.originFromAnchorTransform * joint.anchorFromJointTransform
        return matrix.columns.3.xyz
    }

    static func isJointTracked(
        _ jointName: HandSkeleton.JointName,
        in anchor: HandAnchor
    ) -> Bool {
        guard let skeleton = anchor.handSkeleton else { return false }
        return skeleton.joint(jointName).isTracked
    }

    static func extensionRatio(
        finger: HandFinger,
        in anchor: HandAnchor
    ) -> Float? {
        guard
            let tip = worldPosition(of: finger.tip, in: anchor),
            let knuckle = worldPosition(of: finger.knuckle, in: anchor),
            let wrist = worldPosition(of: .wrist, in: anchor)
        else {
            return nil
        }

        let tipDistance = distance(tip, wrist)
        let knuckleDistance = distance(knuckle, wrist)
        guard knuckleDistance > 0.001 else { return nil }
        return tipDistance / knuckleDistance
    }

    static func isFingerStraight(
        _ finger: HandFinger,
        in anchor: HandAnchor,
        threshold: Float = 0.85
    ) -> Bool {
        guard let ratio = extensionRatio(finger: finger, in: anchor) else { return false }
        return ratio >= threshold
    }

    static func isFingerBent(
        _ finger: HandFinger,
        in anchor: HandAnchor,
        threshold: Float = 0.7
    ) -> Bool {
        guard let ratio = extensionRatio(finger: finger, in: anchor) else { return false }
        return ratio <= threshold
    }

    static func palmCenter(in anchor: HandAnchor) -> SIMD3<Float>? {
        guard
            let index = worldPosition(of: .indexFingerKnuckle, in: anchor),
            let little = worldPosition(of: .littleFingerKnuckle, in: anchor),
            let wrist = worldPosition(of: .wrist, in: anchor)
        else {
            return nil
        }
        return (index + little + wrist) / 3
    }

    /// Soft-repulsion spheres covering palm + fingertips (and knuckles) for one hand.
    static func repulsionSamples(in anchor: HandAnchor) -> [HandRepulsionSample] {
        var samples: [HandRepulsionSample] = []

        if let palm = palmCenter(in: anchor) {
            samples.append(HandRepulsionSample(position: palm, radius: 0.085))
        }
        if let wrist = worldPosition(of: .wrist, in: anchor) {
            samples.append(HandRepulsionSample(position: wrist, radius: 0.070))
        }

        let tipJoints: [(HandSkeleton.JointName, Float)] = [
            (.thumbTip, 0.045),
            (.indexFingerTip, 0.042),
            (.middleFingerTip, 0.042),
            (.ringFingerTip, 0.040),
            (.littleFingerTip, 0.038)
        ]
        for (joint, radius) in tipJoints {
            if let p = worldPosition(of: joint, in: anchor) {
                samples.append(HandRepulsionSample(position: p, radius: radius))
            }
        }

        let knuckleJoints: [(HandSkeleton.JointName, Float)] = [
            (.thumbKnuckle, 0.050),
            (.indexFingerKnuckle, 0.048),
            (.middleFingerKnuckle, 0.048),
            (.ringFingerKnuckle, 0.045),
            (.littleFingerKnuckle, 0.042)
        ]
        for (joint, radius) in knuckleJoints {
            if let p = worldPosition(of: joint, in: anchor) {
                samples.append(HandRepulsionSample(position: p, radius: radius))
            }
        }

        return samples
    }

    /// Outward palm normal (away from back of hand), world space.
    static func palmNormal(in anchor: HandAnchor) -> SIMD3<Float>? {
        guard
            let index = worldPosition(of: .indexFingerKnuckle, in: anchor),
            let little = worldPosition(of: .littleFingerKnuckle, in: anchor),
            let wrist = worldPosition(of: .wrist, in: anchor)
        else {
            return nil
        }

        let vIndex = index - wrist
        let vLittle = little - wrist
        var normal = cross(vIndex, vLittle)
        if anchor.chirality == .left {
            normal = -normal
        }
        let length = simd_length(normal)
        guard length > 0.0001 else { return nil }
        return normal / length
    }

    static func wristPosition(in anchor: HandAnchor) -> SIMD3<Float>? {
        worldPosition(of: .wrist, in: anchor)
    }

    /// Read-only facing diagnostics. `maxAngleDegrees` 90 ⇒ minDot ≈ 0.
    static func palmFacingMetrics(
        left: HandAnchor,
        right: HandAnchor,
        maxAngleDegrees: Float = 90
    ) -> PalmFacingMetrics {
        var metrics = PalmFacingMetrics()
        guard
            let nL = palmNormal(in: left),
            let nR = palmNormal(in: right),
            let cL = palmCenter(in: left),
            let cR = palmCenter(in: right)
        else {
            return metrics
        }

        let delta = cR - cL
        let span = simd_length(delta)
        if span <= 0.001 {
            metrics.leftDot = 1
            metrics.rightDot = 1
            metrics.worseAngleDegrees = 0
            metrics.okAt90 = true
            return metrics
        }

        let lToR = delta / span
        let rToL = -lToR
        let leftDot = dot(nL, lToR)
        let rightDot = dot(nR, rToL)
        metrics.leftDot = leftDot
        metrics.rightDot = rightDot

        let leftAngle = acos(max(-1, min(1, leftDot))) * 180 / .pi
        let rightAngle = acos(max(-1, min(1, rightDot))) * 180 / .pi
        metrics.worseAngleDegrees = max(leftAngle, rightAngle)

        let minDot = cos(maxAngleDegrees * .pi / 180)
        metrics.okAt90 = leftDot >= minDot && rightDot >= minDot
        return metrics
    }
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}

extension SIMD3 where Scalar == Float {
    var shortText: String {
        String(format: "(%.2f, %.2f, %.2f)", x, y, z)
    }
}
