//
//  GestureMatcher.swift
//  xushici
//

import Foundation
import simd

struct GestureMatchResult: Equatable {
    var gesture: SavedGesture
    var totalError: Float
}

enum GestureMatcher {
    static func bestMatch(
        current: GestureFeatureVector,
        among gestures: [SavedGesture],
        tolerance: ToleranceSettings
    ) -> GestureMatchResult? {
        let enabled = gestures.filter(\.isEnabledForRecognition)
        var best: GestureMatchResult?

        for gesture in enabled {
            guard let error = totalError(
                current: current,
                template: gesture.features,
                tolerance: tolerance
            ) else {
                continue
            }
            if best == nil || error < best!.totalError {
                best = GestureMatchResult(gesture: gesture, totalError: error)
            }
        }
        return best
    }

    /// Returns total error if every comparable field is within tolerance; otherwise nil.
    static func totalError(
        current: GestureFeatureVector,
        template: GestureFeatureVector,
        tolerance: ToleranceSettings
    ) -> Float? {
        var sum: Float = 0
        var count: Float = 0

        func ratio(_ a: Float?, _ b: Float?) -> Bool {
            compare(a, b, eps: tolerance.ratioEpsilon, into: &sum, count: &count)
        }
        func dist(_ a: Float?, _ b: Float?) -> Bool {
            compare(a, b, eps: tolerance.distanceEpsilonMeters, into: &sum, count: &count)
        }
        func dot(_ a: Float?, _ b: Float?) -> Bool {
            compare(a, b, eps: tolerance.dotEpsilon, into: &sum, count: &count)
        }
        func vec(_ a: GestureFeatureVector.SIMD3Storage?, _ b: GestureFeatureVector.SIMD3Storage?) -> Bool {
            switch (a, b) {
            case (nil, nil):
                return true
            case let (a?, b?):
                let d = distance(a.simd, b.simd)
                guard d <= tolerance.distanceEpsilonMeters * 1.5 else { return false }
                sum += d / max(tolerance.distanceEpsilonMeters, 0.0001)
                count += 1
                return true
            default:
                // One missing — skip field.
                return true
            }
        }

        let ok =
            ratio(current.leftThumb, template.leftThumb)
            && ratio(current.leftIndex, template.leftIndex)
            && ratio(current.leftMiddle, template.leftMiddle)
            && ratio(current.leftRing, template.leftRing)
            && ratio(current.leftLittle, template.leftLittle)
            && ratio(current.rightThumb, template.rightThumb)
            && ratio(current.rightIndex, template.rightIndex)
            && ratio(current.rightMiddle, template.rightMiddle)
            && ratio(current.rightRing, template.rightRing)
            && ratio(current.rightLittle, template.rightLittle)
            && dist(current.wristDistance, template.wristDistance)
            && dist(current.palmDistance, template.palmDistance)
            && dist(current.indexTipDistance, template.indexTipDistance)
            && dist(current.wristHeightDelta, template.wristHeightDelta)
            && dot(current.leftFacingDot, template.leftFacingDot)
            && dot(current.rightFacingDot, template.rightFacingDot)
            && vec(current.leftWristRel, template.leftWristRel)
            && vec(current.rightWristRel, template.rightWristRel)
            && vec(current.leftPalmRel, template.leftPalmRel)
            && vec(current.rightPalmRel, template.rightPalmRel)
            && vec(current.leftIndexTipRel, template.leftIndexTipRel)
            && vec(current.rightIndexTipRel, template.rightIndexTipRel)

        guard ok, count > 0 else { return nil }
        return sum / count
    }

    /// Drift check for add-mode stability (same epsilons as recognition).
    static func isStable(
        current: GestureFeatureVector,
        baseline: GestureFeatureVector,
        tolerance: ToleranceSettings
    ) -> Bool {
        totalError(current: current, template: baseline, tolerance: tolerance) != nil
    }

    private static func compare(
        _ a: Float?,
        _ b: Float?,
        eps: Float,
        into sum: inout Float,
        count: inout Float
    ) -> Bool {
        switch (a, b) {
        case (nil, nil):
            return true
        case let (a?, b?):
            let d = abs(a - b)
            guard d <= eps else { return false }
            sum += d / max(eps, 0.0001)
            count += 1
            return true
        default:
            return true
        }
    }
}
