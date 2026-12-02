//
//  ContentView.swift
//  xushici
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    @State private var exportDocument = GestureJSONDocument()
    @State private var showExport = false
    @State private var exportMessage: String?
    @State private var showSettings = false
    @State private var renameTarget: SavedGesture?
    @State private var renameText = ""
    @State private var captureName = ""
    @State private var showCaptureAlert = false

    var body: some View {
        @Bindable var appModel = appModel

        HStack(alignment: .top, spacing: 20) {
            leftColumn
                .frame(maxWidth: .infinity, alignment: .leading)
            livePanel
                .frame(width: 400, alignment: .topLeading)
        }
        .padding(24)
        .frame(minWidth: 960, minHeight: 720)
        .onChange(of: appModel.handTracking.mode) { _, _ in
            appModel.handTracking.resetTransientState()
        }
        .onChange(of: appModel.handTracking.pendingCapture) { _, pending in
            if pending != nil, !showCaptureAlert {
                captureName = appModel.library.nextDefaultName()
                showCaptureAlert = true
            }
        }
        .alert("命名新手势", isPresented: $showCaptureAlert) {
            TextField("名称", text: $captureName)
            Button("保存") {
                let name = captureName.trimmingCharacters(in: .whitespacesAndNewlines)
                appModel.handTracking.confirmPendingCapture(
                    name: name.isEmpty ? appModel.library.nextDefaultName() : name
                )
            }
            Button("取消", role: .cancel) {
                appModel.handTracking.cancelPendingCapture()
            }
        } message: {
            Text("已稳定采集 \(Int(appModel.tolerance.addHoldSeconds)) 秒特征。新手势默认不启用识别。")
        }
        .fileExporter(isPresented: $showExport, document: exportDocument, contentType: .json, defaultFilename: "gesture_library") { result in
            switch result {
            case .success: exportMessage = "已导出手势 JSON，包含名称、姿势数据和识别开关。"
            case .failure(let error): exportMessage = "导出失败：\(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $showSettings) {
            ToleranceSettingsView(settings: appModel.tolerance)
        }
        .alert("重命名", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("名称", text: $renameText)
            Button("保存") {
                if let id = renameTarget?.id {
                    let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty {
                        appModel.library.rename(id: id, to: name)
                    }
                }
                renameTarget = nil
            }
            Button("取消", role: .cancel) {
                renameTarget = nil
            }
        }
    }

    // MARK: - Left

    private var leftColumn: some View {
        @Bindable var tracking = appModel.handTracking

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("虚实词 · 结印")
                    .font(.largeTitle)

                Picker("模式", selection: $tracking.mode) {
                    ForEach(AppInteractionMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(appModel.handTracking.live.statusLine)
                    .font(.headline)
                    .foregroundStyle(.orange)

                if tracking.mode == .add {
                    ProgressView(value: tracking.live.addProgress)
                        .tint(.cyan)
                    Text(tracking.live.addHolding ? "保持姿势中…" : "摆好姿势开始计时")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if let name = tracking.live.matchedName {
                    Text("当前匹配：\(name)")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.cyan)
                }

                gestureList

                Button("导出手势 JSON") {
                    do {
                        exportDocument = GestureJSONDocument(data: try appModel.library.exportJSON())
                        showExport = true
                    } catch { exportMessage = "导出失败：\(error.localizedDescription)" }
                }
                .disabled(appModel.library.gestures.isEmpty)
                if let exportMessage {
                    Text(exportMessage).font(.callout).foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button("进入结印空间") {
                        Task { await openSpace() }
                    }
                    .disabled(appModel.immersivePhase == .opening || appModel.immersivePhase == .open)

                    Button("退出") {
                        Task { await closeSpace() }
                    }
                    .disabled(appModel.immersivePhase != .open)

                    Button("容差设置") {
                        showSettings = true
                    }
                }

                #if targetEnvironment(simulator)
                Button("模拟开火粒子") {
                    appModel.handTracking.debugForceFire()
                }
                #endif
            }
        }
    }

    private var gestureList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("手势列表")
                .font(.title3.weight(.semibold))

            if appModel.library.gestures.isEmpty {
                Text("暂无手势。切换到添加模式，稳定维持姿势即可录入。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(appModel.library.gestures) { gesture in
                    gestureRow(gesture)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func gestureRow(_ gesture: SavedGesture) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Toggle(
                "识别",
                isOn: Binding(
                    get: { gesture.isEnabledForRecognition },
                    set: { appModel.library.setEnabled(id: gesture.id, enabled: $0) }
                )
            )
            .labelsHidden()
            .frame(width: 50)

            VStack(alignment: .leading, spacing: 2) {
                Text(gesture.name)
                    .font(.headline)
                Text(gesture.isEnabledForRecognition ? "识别：开" : "识别：关")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("改名") {
                renameTarget = gesture
                renameText = gesture.name
            }
            .buttonStyle(.borderless)

            Button("删除", role: .destructive) {
                appModel.library.delete(id: gesture.id)
                if appModel.handTracking.live.matchedName == gesture.name {
                    appModel.handTracking.resetTransientState()
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Live (relative features)

    private var livePanel: some View {
        let live = appModel.handTracking.live
        let f = live.features

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("完整 Live（相对坐标）")
                    .font(.title2.weight(.semibold))

                group("状态") {
                    mono("双手 \(live.bothHandsTracked ? "✓" : "✗")  模式 \(appModel.handTracking.mode.title)")
                    if let name = live.matchedName {
                        mono(String(format: "匹配 %@  err=%.2f", name, live.matchedError ?? -1))
                    }
                    if appModel.handTracking.mode == .add {
                        mono(String(format: "添加进度 %.0f%%", live.addProgress * 100))
                    }
                }

                group("追踪掩码") {
                    mono("左 \(live.jointMaskLeft.compactText)")
                    mono("右 \(live.jointMaskRight.compactText)")
                }

                group("屈伸比") {
                    mono("左拇\(r(f?.leftThumb)) 食\(r(f?.leftIndex)) 中\(r(f?.leftMiddle)) 无\(r(f?.leftRing)) 小\(r(f?.leftLittle))")
                    mono("右拇\(r(f?.rightThumb)) 食\(r(f?.rightIndex)) 中\(r(f?.rightMiddle)) 无\(r(f?.rightRing)) 小\(r(f?.rightLittle))")
                }

                group("相对量 / 距离") {
                    mono("腕距 \(cm(f?.wristDistance))  掌心距 \(cm(f?.palmDistance))  食尖距 \(cm(f?.indexTipDistance))")
                    mono("腕高度差 \(cmSigned(f?.wristHeightDelta))")
                    mono("dot L \(dot(f?.leftFacingDot))  R \(dot(f?.rightFacingDot))")
                }

                group("相对中点坐标") {
                    mono("左腕 \(f?.leftWristRel?.shortText ?? "—")")
                    mono("右腕 \(f?.rightWristRel?.shortText ?? "—")")
                    mono("左掌 \(f?.leftPalmRel?.shortText ?? "—")")
                    mono("右掌 \(f?.rightPalmRel?.shortText ?? "—")")
                    mono("左食尖 \(f?.leftIndexTipRel?.shortText ?? "—")")
                    mono("右食尖 \(f?.rightIndexTipRel?.shortText ?? "—")")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            content()
            Divider().padding(.top, 4)
        }
    }

    private func mono(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
    }

    private func r(_ v: Float?) -> String {
        guard let v else { return "—" }
        return String(format: "%.2f", v)
    }

    private func cm(_ v: Float?) -> String {
        guard let v else { return "—" }
        return String(format: "%.0fcm", v * 100)
    }

    private func cmSigned(_ v: Float?) -> String {
        guard let v else { return "—" }
        return String(format: "%+.0fcm", v * 100)
    }

    private func dot(_ v: Float?) -> String {
        guard let v else { return "—" }
        return String(format: "%.2f", v)
    }

    private func openSpace() async {
        // Mudra session must not carry an effects-catalog selection.
        if appModel.stagePhase == .open || appModel.stagePhase == .opening {
            await dismissImmersiveSpace()
            appModel.stagePhase = .closed
        }
        appModel.activeEffect = nil
        appModel.resetImmersionStyle()
        appModel.immersivePhase = .opening
        switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
        case .opened: appModel.immersivePhase = .open
        case .userCancelled: appModel.immersivePhase = .closed
        case .error: appModel.immersivePhase = .failed
        @unknown default: appModel.immersivePhase = .failed
        }
    }

    private func closeSpace() async {
        await dismissImmersiveSpace()
        appModel.immersivePhase = .closed
        appModel.resetImmersionStyle()
    }
}

#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}
