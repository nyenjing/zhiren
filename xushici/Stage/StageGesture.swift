//
//  StageGesture.swift
//  xushici
//
//  Turns a hand snapshot into one skill cast, and tracks shared cooldowns
//  for gestures and the helmet seals.
//

import Foundation
import simd

struct StageHandFrame: Equatable, Sendable {
    var time: TimeInterval
    var head: SIMD3<Float>
    var feet: SIMD3<Float>
    var forward: SIMD3<Float>
    var rightIndex: SIMD3<Float>?
    /// Thumb-tip to index-tip distance. Nil when that hand is not tracked.
    var leftPinch: Float?
    var rightPinch: Float?
    var leftWrist: SIMD3<Float>?
    var rightWrist: SIMD3<Float>?
    var leftExtended: Int
    var rightExtended: Int
    var viewUp: SIMD3<Float> = SIMD3(0, 1, 0)
}

struct StageGestureRecognizer {
    private var indexTrail: [(time: TimeInterval, point: SIMD2<Float>)] = []
    private var previous: StageHandFrame?
    private var leftPinched = false
    private var rightPinched = false
    private var readyAt: [StageSkill: TimeInterval] = [:]

    mutating func consume(_ frame: StageHandFrame) -> StageCastRequest? {
        defer { previous = frame }
        appendIndex(frame)

        if let slash = detectSlash(frame) {
            // A fast cut should not also release the red pinch on the same hand.
            if let distance = frame.rightPinch {
                rightPinched = distance < StageBalance.pinchClosed
            }
            return slash
        }
        if let thrust = detectThrust(frame) {
            return thrust
        }
        if let blue = detectPinch(frame, hand: .blueOrb) {
            return blue
        }
        if let red = detectPinch(frame, hand: .redOrb) {
            return red
        }
        return nil
    }

    private mutating func appendIndex(_ frame: StageHandFrame) {
        guard let index = frame.rightIndex else {
            indexTrail.removeAll()
            return
        }
        let view = StageSlashView(forward: frame.forward, up: frame.viewUp)
        let offset = index - frame.head
        let point = SIMD2(simd_dot(offset, view.right), simd_dot(offset, view.up))
        indexTrail.append((frame.time, point))
        let cutoff = frame.time - 0.28
        indexTrail.removeAll { $0.time < cutoff }
    }

    private mutating func detectSlash(_ frame: StageHandFrame) -> StageCastRequest? {
        guard frame.time >= (readyAt[.heavenSlash] ?? -.infinity) else { return nil }
        guard let newest = indexTrail.last, newest.time == frame.time else { return nil }
        guard let earlier = indexTrail.first(where: { frame.time - $0.time <= StageBalance.swipeWindow && frame.time - $0.time >= 0.05 })
            ?? indexTrail.first
        else { return nil }
        let dt = frame.time - earlier.time
        guard dt >= 0.05, dt <= StageBalance.swipeWindow else { return nil }
        let length = simd_distance(earlier.point, newest.point)
        guard length >= StageBalance.swipeLength else { return nil }
        guard length / Float(dt) >= StageBalance.swipeSpeed else { return nil }

        readyAt[.heavenSlash] = frame.time + StageBalance.gestureRefractory
        indexTrail.removeAll()
        return StageCastRequest(
            skill: .heavenSlash,
            origin: frame.head,
            aim: frame.forward,
            stroke: StageSlashStroke(start: earlier.point, end: newest.point, viewUp: frame.viewUp)
        )
    }

    private mutating func detectThrust(_ frame: StageHandFrame) -> StageCastRequest? {
        guard frame.time >= (readyAt[.purpleOrb] ?? -.infinity) else { return nil }
        guard frame.leftExtended >= 3, frame.rightExtended >= 3 else { return nil }
        guard
            let left = frame.leftWrist,
            let right = frame.rightWrist,
            let previous,
            let previousLeft = previous.leftWrist,
            let previousRight = previous.rightWrist
        else { return nil }
        let dt = frame.time - previous.time
        guard dt > 0.016, dt < 0.12 else { return nil }
        let aim = StageMath.horizontalOr(frame.forward, fallback: SIMD3(0, 0, -1))
        let leftSpeed = simd_dot((left - previousLeft) / Float(dt), aim)
        let rightSpeed = simd_dot((right - previousRight) / Float(dt), aim)
        guard leftSpeed > StageBalance.thrustSpeed, rightSpeed > StageBalance.thrustSpeed else { return nil }

        readyAt[.purpleOrb] = frame.time + StageBalance.gestureRefractory
        let origin = (left + right) * 0.5
        let planted = SIMD3(origin.x, 0.95, origin.z)
        return StageCastRequest(
            skill: .purpleOrb,
            origin: planted,
            aim: aim
        )
    }

    private mutating func detectPinch(_ frame: StageHandFrame, hand skill: StageSkill) -> StageCastRequest? {
        let distance = skill == .blueOrb ? frame.leftPinch : frame.rightPinch
        let wasPinched = skill == .blueOrb ? leftPinched : rightPinched
        guard let distance else {
            if skill == .blueOrb { leftPinched = false } else { rightPinched = false }
            return nil
        }
        let closed = distance < StageBalance.pinchClosed
        defer {
            if skill == .blueOrb { leftPinched = closed } else { rightPinched = closed }
        }
        guard closed, !wasPinched else { return nil }
        guard frame.time >= (readyAt[skill] ?? -.infinity) else { return nil }
        readyAt[skill] = frame.time + StageBalance.gestureRefractory

        let aim = StageMath.horizontalOr(frame.forward, fallback: SIMD3(0, 0, -1))
        let handPoint: SIMD3<Float>? = {
            if skill == .blueOrb { return frame.leftWrist }
            return frame.rightIndex ?? frame.rightWrist
        }()
        let origin = handPoint.map { SIMD3($0.x, 0.95, $0.z) }
            ?? (frame.feet + aim * 0.42 + SIMD3(0, 0.95, 0))
        return StageCastRequest(
            skill: skill,
            origin: origin,
            aim: aim
        )
    }
}

struct StageLoadout {
    private var remaining: [StageSkill: Float] = [:]

    mutating func tick(_ dt: Float) {
        guard dt > 0 else { return }
        for skill in StageSkill.allCases {
            remaining[skill] = max(0, (remaining[skill] ?? 0) - dt)
        }
    }

    func isReady(_ skill: StageSkill) -> Bool {
        (remaining[skill] ?? 0) <= 0.001
    }

    mutating func commit(_ skill: StageSkill) {
        remaining[skill] = StageBalance.cooldown(skill)
    }

    func fraction(_ skill: StageSkill) -> Float {
        let total = StageBalance.cooldown(skill)
        guard total > 0 else { return 0 }
        return min(1, max(0, (remaining[skill] ?? 0) / total))
    }

    mutating func reset() {
        remaining.removeAll()
    }
}
