//
//  GestureFeatureExtractor.swift
//  xushici
//

import ARKit
import Foundation
import simd

enum GestureFeatureExtractor {
    static func extract(left: HandAnchor?, right: HandAnchor?) -> GestureFeatureVector? {
        guard
            let left, let right,
            left.isTracked, right.isTracked,
            let wL = HandJointMath.wristPosition(in: left),
            let wR = HandJointMath.wristPosition(in: right)
        else {
            return nil
        }

        let mid = (wL + wR) / 2
        var f = GestureFeatureVector()

        f.leftThumb = HandJointMath.extensionRatio(finger: .thumb, in: left)
        f.leftIndex = HandJointMath.extensionRatio(finger: .index, in: left)
        f.leftMiddle = HandJointMath.extensionRatio(finger: .middle, in: left)
        f.leftRing = HandJointMath.extensionRatio(finger: .ring, in: left)
        f.leftLittle = HandJointMath.extensionRatio(finger: .little, in: left)

        f.rightThumb = HandJointMath.extensionRatio(finger: .thumb, in: right)
        f.rightIndex = HandJointMath.extensionRatio(finger: .index, in: right)
        f.rightMiddle = HandJointMath.extensionRatio(finger: .middle, in: right)
        f.rightRing = HandJointMath.extensionRatio(finger: .ring, in: right)
        f.rightLittle = HandJointMath.extensionRatio(finger: .little, in: right)

        f.wristDistance = distance(wL, wR)
        f.wristHeightDelta = wL.y - wR.y

        if let pL = HandJointMath.palmCenter(in: left), let pR = HandJointMath.palmCenter(in: right) {
            f.palmDistance = distance(pL, pR)
            f.leftPalmRel = .init(pL - mid)
            f.rightPalmRel = .init(pR - mid)
        }

        if let iL = HandJointMath.worldPosition(of: .indexFingerTip, in: left),
           let iR = HandJointMath.worldPosition(of: .indexFingerTip, in: right) {
            f.indexTipDistance = distance(iL, iR)
            f.leftIndexTipRel = .init(iL - mid)
            f.rightIndexTipRel = .init(iR - mid)
        }

        let facing = HandJointMath.palmFacingMetrics(left: left, right: right, maxAngleDegrees: 90)
        f.leftFacingDot = facing.leftDot
        f.rightFacingDot = facing.rightDot

        f.leftWristRel = .init(wL - mid)
        f.rightWristRel = .init(wR - mid)

        return f
    }
}
