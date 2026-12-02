//
//  StageLevelView.swift
//  xushici
//
//  Window page for the paper-doll stage. The fight itself is the immersive space.
//

import SwiftUI

struct StageLevelView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                enterRow
                skillGrid
                howTo
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-StageOpen") else { return }
            guard appModel.stagePhase == .closed else { return }
            await openStage()
        }
        .background {
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.09, blue: 0.08),
                    Color(red: 0.07, green: 0.06, blue: 0.08)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("纸庭训练场")
                .font(.system(size: 40, weight: .semibold, design: .serif))
                .foregroundStyle(StagePalette.paperColor)
            Text("无限生命，自由练习四种技能。纸人只在你朝向的前方 160° 内刷新。")
                .font(.system(size: 16, weight: .regular, design: .serif))
                .foregroundStyle(StagePalette.paperColor.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
            Text(phaseLine)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(StagePalette.sealColor)
        }
    }

    private var phaseLine: String {
        switch appModel.stagePhase {
        case .open, .opening:
            "训练中 · 生命 ∞ · 已斩 \(appModel.stageSession.slain)"
        case .failed:
            "没能进入训练场"
        case .closed:
            "准备训练 · 无限生命"
        }
    }

    private var enterRow: some View {
        HStack(spacing: 12) {
            if appModel.stagePhase == .open || appModel.stagePhase == .opening {
                Button("离开训练场") {
                    Task { await closeStage() }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(StagePalette.paperColor)
            } else {
                Button("进入训练场") {
                    Task { await openStage() }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(StagePalette.sealColor)
                .disabled(appModel.stagePhase == .opening)
            }
        }
        .controlSize(.large)
        .font(.system(size: 17, weight: .semibold, design: .serif))
    }

    private var skillGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("四印")
                .font(.system(size: 13, weight: .semibold, design: .serif))
                .foregroundStyle(StagePalette.paperColor.opacity(0.55))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(StageSkill.allCases) { skill in
                    skillCard(skill)
                }
            }
        }
    }

    private func skillCard(_ skill: StageSkill) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(skill.seal)
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                    .foregroundStyle(StagePalette.color(for: skill))
                Text(skill.title)
                    .font(.system(size: 18, weight: .semibold, design: .serif))
                    .foregroundStyle(StagePalette.paperColor)
                Spacer()
                Text(skill.effectName)
                    .font(.system(size: 13, weight: .medium, design: .serif))
                    .foregroundStyle(StagePalette.color(for: skill))
            }
            Text(detail(for: skill))
                .font(.system(size: 13))
                .foregroundStyle(StagePalette.paperColor.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
            Text(skill.gesture)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(StagePalette.paperColor.opacity(0.5))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(StagePalette.color(for: skill).opacity(0.35), lineWidth: 1)
        }
    }

    private func detail(for skill: StageSkill) -> String {
        switch skill {
        case .heavenSlash:
            "朝头部瞄准的方向挥出大范围斩击。刀锋扫到的远近纸人都会受伤，致死时沿切口分开。"
        case .blueOrb:
            "蓝引力核遇到纸人时停住，把范围内的纸人牵引到同一点。"
        case .redOrb:
            "红斥力核命中后向外推开并击倒纸人。"
        case .purpleOrb:
            "三层赛璐璐气浪命中后将纸人击飞。"
        }
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("纸人近身会提示接触，但不会扣血。技能沿头部朝向释放，可点按符印或使用卡片所示手势。结印页面保留独立录制与 JSON 导出工具。")
                .font(.system(size: 13))
                .foregroundStyle(StagePalette.paperColor.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func openStage() async {
        if appModel.immersivePhase == .open || appModel.immersivePhase == .opening {
            await dismissImmersiveSpace()
            appModel.immersivePhase = .closed
            appModel.activeEffect = nil
            appModel.resetImmersionStyle()
        }
        appModel.handTracking.mode = .recognize
        appModel.stageSession.restart()
        appModel.stageImmersionStyle = .full
        appModel.stagePhase = .opening
        switch await openImmersiveSpace(id: appModel.stageSpaceID) {
        case .opened:
            appModel.stagePhase = .open
            dismissWindow(id: "main")
        case .userCancelled:
            appModel.stagePhase = .closed
        case .error:
            appModel.stagePhase = .failed
        @unknown default:
            appModel.stagePhase = .failed
        }
    }

    private func closeStage() async {
        await dismissImmersiveSpace()
        appModel.stagePhase = .closed
    }
}

#Preview(windowStyle: .automatic) {
    StageLevelView()
        .environment(AppModel())
}
