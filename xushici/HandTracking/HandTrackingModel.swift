//
//  HandTrackingModel.swift
//  xushici
//

import ARKit
import Foundation
import Observation
import simd

struct LivePoseSnapshot: Equatable {
    var bothHandsTracked: Bool = false
    var features: GestureFeatureVector?
    var jointMaskLeft = JointTrackMask()
    var jointMaskRight = JointTrackMask()

    // Add mode
    var addProgress: Float = 0
    var addHolding: Bool = false

    // Recognize mode
    var matchedName: String?
    var matchedError: Float?

    var statusLine: String = "进入空间后开始手部追踪"
}

@Observable
@MainActor
final class HandTrackingModel {
    enum Availability: Equatable {
        case unknown
        case unsupported
        case needsAuthorization
        case denied
        case ready
        case running
        case failed(String)
    }

    private(set) var availability: Availability = .unknown
    private(set) var leftHand: HandAnchor?
    private(set) var rightHand: HandAnchor?
    private(set) var live = LivePoseSnapshot()
    private(set) var fireSequence: Int = 0
    private(set) var mudraAnchorPosition: SIMD3<Float>?

    /// World-space palm centers for soft repulsion (0–2 entries).
    var palmCentersWorld: [SIMD3<Float>] {
        var palms: [SIMD3<Float>] = []
        if let left = leftHand, left.isTracked,
           let palm = HandJointMath.palmCenter(in: left) {
            palms.append(palm)
        }
        if let right = rightHand, right.isTracked,
           let palm = HandJointMath.palmCenter(in: right) {
            palms.append(palm)
        }
        return palms
    }

    /// Full-hand soft-repulsion samples (palm, wrist, tips, knuckles).
    var handRepulsionSamplesWorld: [HandRepulsionSample] {
        var samples: [HandRepulsionSample] = []
        if let left = leftHand, left.isTracked {
            samples.append(contentsOf: HandJointMath.repulsionSamples(in: left))
        }
        if let right = rightHand, right.isTracked {
            samples.append(contentsOf: HandJointMath.repulsionSamples(in: right))
        }
        return samples
    }

    /// Left / right index fingertip world positions from the same hand anchors (nil if untracked).
    /// Consumers must not open a second `HandTrackingProvider`.
    var indexFingerTipsWorld: (left: SIMD3<Float>?, right: SIMD3<Float>?) {
        let left: SIMD3<Float>? = {
            guard let anchor = leftHand, anchor.isTracked else { return nil }
            return HandJointMath.worldPosition(of: .indexFingerTip, in: anchor)
        }()
        let right: SIMD3<Float>? = {
            guard let anchor = rightHand, anchor.isTracked else { return nil }
            return HandJointMath.worldPosition(of: .indexFingerTip, in: anchor)
        }()
        return (left, right)
    }

    /// When set, UI should present naming alert.
    var pendingCapture: GestureFeatureVector?

    var mode: AppInteractionMode = .recognize
    weak var library: GestureLibraryStore?
    weak var tolerance: ToleranceSettings?

    private let session = ARKitSession()
    private var provider = HandTrackingProvider()
    private var updatesTask: Task<Void, Never>?
    private var eventsTask: Task<Void, Never>?

    // Add-mode hold state
    private var addBaseline: GestureFeatureVector?
    private var addHoldStartedAt: Date?

    // Recognize edge trigger
    private var lockedMatchID: UUID?

    func start() async {
        guard HandTrackingProvider.isSupported else {
            availability = .unsupported
            live.statusLine = "此设备不支持手部追踪"
            return
        }

        let required = HandTrackingProvider.requiredAuthorizations
        let auth = await session.requestAuthorization(for: required)
        guard required.allSatisfy({ auth[$0] == .allowed }) else {
            let denied = required.contains { auth[$0] == .denied }
            availability = denied ? .denied : .needsAuthorization
            live.statusLine = denied ? "手部追踪权限被拒绝" : "需要授权手部追踪"
            return
        }

        eventsTask?.cancel()
        eventsTask = Task { [weak self] in
            guard let self else { return }
            for await event in self.session.events {
                if case .dataProviderStateChanged(_, .stopped, let error) = event {
                    self.availability = .failed(error?.localizedDescription ?? "provider stopped")
                    self.live.statusLine = "追踪失败"
                }
            }
        }

        do {
            try await session.run([provider])
            availability = .running
            live.statusLine = "追踪运行中"
        } catch {
            provider = HandTrackingProvider()
            availability = .failed(error.localizedDescription)
            live.statusLine = "追踪失败：\(error.localizedDescription)"
            return
        }

        updatesTask?.cancel()
        updatesTask = Task { [weak self] in
            guard let self else { return }
            for await update in self.provider.anchorUpdates {
                self.handle(update)
            }
        }
    }

    func stop() {
        updatesTask?.cancel()
        updatesTask = nil
        eventsTask?.cancel()
        eventsTask = nil
        session.stop()
        leftHand = nil
        rightHand = nil
        resetTransientState()
        availability = .ready
    }

    func resetTransientState() {
        addBaseline = nil
        addHoldStartedAt = nil
        lockedMatchID = nil
        pendingCapture = nil
        live.addProgress = 0
        live.addHolding = false
        live.matchedName = nil
        live.matchedError = nil
        mudraAnchorPosition = nil
    }

    func confirmPendingCapture(name: String) {
        guard let features = pendingCapture, let library else { return }
        library.add(name: name, features: features)
        pendingCapture = nil
        addBaseline = nil
        addHoldStartedAt = nil
        live.addProgress = 0
        live.addHolding = false
        live.statusLine = "已保存「\(name)」（默认未启用识别）"
    }

    func cancelPendingCapture() {
        pendingCapture = nil
        addBaseline = nil
        addHoldStartedAt = nil
        live.addProgress = 0
        live.addHolding = false
    }

    func debugForceFire() {
        fireSequence += 1
        mudraAnchorPosition = SIMD3(0, 1.2, -0.5)
    }

    private func handle(_ update: AnchorUpdate<HandAnchor>) {
        switch update.event {
        case .added, .updated:
            let anchor = update.anchor
            guard anchor.isTracked else { return }
            if anchor.chirality == .left {
                leftHand = anchor
            } else {
                rightHand = anchor
            }
        case .removed:
            if update.anchor.chirality == .left {
                leftHand = nil
            } else {
                rightHand = nil
            }
        @unknown default:
            break
        }

        processFrame()
    }

    private func processFrame() {
        var snap = LivePoseSnapshot()
        snap.bothHandsTracked = (leftHand?.isTracked == true) && (rightHand?.isTracked == true)

        if let left = leftHand, left.isTracked {
            snap.jointMaskLeft = Self.makeMask(left)
        }
        if let right = rightHand, right.isTracked {
            snap.jointMaskRight = Self.makeMask(right)
        }

        let features = GestureFeatureExtractor.extract(left: leftHand, right: rightHand)
        snap.features = features

        if let features, let left = leftHand, let right = rightHand,
           let wL = HandJointMath.wristPosition(in: left),
           let wR = HandJointMath.wristPosition(in: right) {
            mudraAnchorPosition = (wL + wR) / 2
        } else {
            mudraAnchorPosition = nil
        }

        let tol = tolerance ?? ToleranceSettings()

        switch mode {
        case .add:
            processAdd(features: features, into: &snap, tolerance: tol)
        case .recognize:
            processRecognize(features: features, into: &snap, tolerance: tol)
        }

        live = snap
    }

    private func processAdd(
        features: GestureFeatureVector?,
        into snap: inout LivePoseSnapshot,
        tolerance: ToleranceSettings
    ) {
        // Don't accumulate while naming dialog is up.
        if pendingCapture != nil {
            snap.statusLine = "等待命名保存…"
            snap.addProgress = 1
            snap.addHolding = true
            return
        }

        guard let features else {
            addBaseline = nil
            addHoldStartedAt = nil
            snap.addProgress = 0
            snap.addHolding = false
            snap.statusLine = "添加模式：双手放进视野并保持姿势"
            return
        }

        let now = Date()
        if let baseline = addBaseline,
           GestureMatcher.isStable(current: features, baseline: baseline, tolerance: tolerance),
           let started = addHoldStartedAt {
            let elapsed = now.timeIntervalSince(started)
            let need = tolerance.addHoldSeconds
            snap.addHolding = true
            snap.addProgress = Float(min(1, elapsed / need))
            snap.statusLine = String(format: "保持中 %.1f / %.1fs", min(elapsed, need), need)
            if elapsed >= need {
                pendingCapture = baseline
                snap.addProgress = 1
                snap.statusLine = "采集完成，请命名"
                addBaseline = nil
                addHoldStartedAt = nil
            }
        } else {
            addBaseline = features
            addHoldStartedAt = now
            snap.addHolding = true
            snap.addProgress = 0
            snap.statusLine = "姿势已锁定，请保持…"
        }
    }

    private func processRecognize(
        features: GestureFeatureVector?,
        into snap: inout LivePoseSnapshot,
        tolerance: ToleranceSettings
    ) {
        addBaseline = nil
        addHoldStartedAt = nil
        snap.addProgress = 0
        snap.addHolding = false

        guard let features else {
            lockedMatchID = nil
            snap.matchedName = nil
            snap.matchedError = nil
            snap.statusLine = "识别模式：需要双手"
            return
        }

        guard let library else {
            snap.statusLine = "识别模式：手势库未连接"
            return
        }

        let enabledCount = library.gestures.filter(\.isEnabledForRecognition).count
        if enabledCount == 0 {
            lockedMatchID = nil
            snap.matchedName = nil
            snap.matchedError = nil
            snap.statusLine = "没有已启用的手势（在列表中打开识别）"
            return
        }

        if let match = GestureMatcher.bestMatch(
            current: features,
            among: library.gestures,
            tolerance: tolerance
        ) {
            snap.matchedName = match.gesture.name
            snap.matchedError = match.totalError
            snap.statusLine = String(format: "匹配「%@」 error=%.2f", match.gesture.name, match.totalError)

            if lockedMatchID != match.gesture.id {
                lockedMatchID = match.gesture.id
                fireSequence += 1
            }
        } else {
            lockedMatchID = nil
            snap.matchedName = nil
            snap.matchedError = nil
            snap.statusLine = "识别中：无匹配"
        }
    }

    private static func makeMask(_ anchor: HandAnchor) -> JointTrackMask {
        JointTrackMask(
            wrist: HandJointMath.isJointTracked(.wrist, in: anchor),
            thumbTip: HandJointMath.isJointTracked(.thumbTip, in: anchor),
            thumbKnuckle: HandJointMath.isJointTracked(.thumbKnuckle, in: anchor),
            indexTip: HandJointMath.isJointTracked(.indexFingerTip, in: anchor),
            indexKnuckle: HandJointMath.isJointTracked(.indexFingerKnuckle, in: anchor),
            middleTip: HandJointMath.isJointTracked(.middleFingerTip, in: anchor),
            middleKnuckle: HandJointMath.isJointTracked(.middleFingerKnuckle, in: anchor),
            ringTip: HandJointMath.isJointTracked(.ringFingerTip, in: anchor),
            ringKnuckle: HandJointMath.isJointTracked(.ringFingerKnuckle, in: anchor),
            littleTip: HandJointMath.isJointTracked(.littleFingerTip, in: anchor),
            littleKnuckle: HandJointMath.isJointTracked(.littleFingerKnuckle, in: anchor)
        )
    }
}
