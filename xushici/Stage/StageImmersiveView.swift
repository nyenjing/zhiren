//
//  StageImmersiveView.swift
//  xushici
//
//  Full-immersion courtyard. Hand samples stay on the app's single
//  HandTrackingModel; this view never opens a second provider.
//

import ARKit
import QuartzCore
import RealityKit
import simd
import SwiftUI

struct StageImmersiveView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presenter = StagePresenter()

    var body: some View {
        RealityView { content, attachments in
            presenter.install(in: content)
            placeHelmet(attachments)
        } update: { _, attachments in
            placeHelmet(attachments)
        } attachments: {
            if !StageSkillComparison.isEnabled {
                Attachment(id: "stageHUD") {
                    StageHelmetHUD(
                        session: appModel.stageSession,
                        onCast: { appModel.stageSession.requestCast($0) },
                        onRestart: { appModel.stageSession.requestRestart() },
                        onExit: { Task { await dismissImmersiveSpace() } }
                    )
                }
            }
            if StageSkillComparison.isEnabled {
                Attachment(id: "stageComparisonExit") {
                    Button("退出对照") { Task { await dismissImmersiveSpace() } }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(StagePalette.paperColor)
                        .font(.system(size: 13, weight: .semibold, design: .serif))
                }
            }
            Attachment(id: "stageAim") {
                StageAimMark(hurt: appModel.stageSession.hurt)
            }
        }
        .task {
            await runLoop()
        }
        .onDisappear {
            presenter.teardown()
            if appModel.stagePhase == .open {
                appModel.stagePhase = .closed
            }
            openWindow(id: "main")
        }
    }

    private func placeHelmet(_ attachments: RealityViewAttachments) {
        guard let aim = attachments.entity(for: "stageAim") else { return }
        presenter.attachHUD(attachments.entity(for: "stageHUD"), aim: aim)
        if let exit = attachments.entity(for: "stageComparisonExit") {
            presenter.attachComparisonExit(exit)
        }
    }

    private func runLoop() async {
        if appModel.handTracking.availability != .running {
            await appModel.handTracking.start()
        }
        var last = CACurrentMediaTime()
        while !Task.isCancelled {
            let now = CACurrentMediaTime()
            let dt = Float(now - last)
            last = now
            let frame = makeFrame(at: now)
            presenter.tick(
                dt: dt,
                frame: frame,
                session: appModel.stageSession,
                reduceMotion: reduceMotion
            )
            try? await Task.sleep(nanoseconds: 16_666_667)
        }
    }

    private func makeFrame(at time: TimeInterval) -> StageHandFrame {
        let tracking = appModel.handTracking
        let pose = headPose()
        return StageHandFrame(
            time: time,
            head: pose.head,
            feet: pose.feet,
            forward: pose.forward,
            rightIndex: joint(.indexFingerTip, on: tracking.rightHand),
            leftPinch: pinch(tracking.leftHand),
            rightPinch: pinch(tracking.rightHand),
            leftWrist: joint(.wrist, on: tracking.leftHand),
            rightWrist: joint(.wrist, on: tracking.rightHand),
            leftExtended: extendedCount(tracking.leftHand),
            rightExtended: extendedCount(tracking.rightHand),
            viewUp: pose.up
        )
    }

    private func headPose() -> (head: SIMD3<Float>, feet: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>) {
        guard let head = presenter.head else {
            return (SIMD3(0, 1.5, 0), .zero, SIMD3(0, 0, -1), SIMD3(0, 1, 0))
        }
        let position = head.position(relativeTo: nil)
        let orientation = head.orientation(relativeTo: nil)
        let forward = orientation.act(SIMD3(0, 0, -1))
        let up = orientation.act(SIMD3(0, 1, 0))
        return (position, SIMD3(position.x, 0, position.z), forward, up)
    }

    private func joint(_ name: HandSkeleton.JointName, on anchor: HandAnchor?) -> SIMD3<Float>? {
        guard let anchor, anchor.isTracked else { return nil }
        return HandJointMath.worldPosition(of: name, in: anchor)
    }

    private func pinch(_ anchor: HandAnchor?) -> Float? {
        guard
            let thumb = joint(.thumbTip, on: anchor),
            let index = joint(.indexFingerTip, on: anchor)
        else { return nil }
        return simd_distance(thumb, index)
    }

    private func extendedCount(_ anchor: HandAnchor?) -> Int {
        guard let anchor, anchor.isTracked else { return 0 }
        return HandFinger.allCases.reduce(into: 0) { count, finger in
            if HandJointMath.isFingerStraight(finger, in: anchor, threshold: 0.75) {
                count += 1
            }
        }
    }
}
