//
//  EffectsView.swift
//  xushici
//

import SwiftUI

struct EffectsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        let visible = appModel.effectCatalog.visibleEffects
        let trashCount = appModel.effectCatalog.trashedEffects.count

        NavigationStack {
            List {
                Section {
                    if visible.isEmpty {
                        Text(
                            trashCount > 0
                                ? "列表为空。可到回收站恢复或永久删除已删特效。"
                                : "列表为空。"
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(visible) { effect in
                            Button {
                                Task { await select(effect) }
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(effect.title)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text(effect.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 8)
                                    if appModel.activeEffect == effect, appModel.immersivePhase == .open {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.cyan)
                                            .imageScale(.large)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("删除", role: .destructive) {
                                    Task { await moveToTrash(effect) }
                                }
                            }
                        }
                        .onDelete { offsets in
                            Task { await moveToTrash(at: offsets, from: visible) }
                        }
                    }
                } header: {
                    Text("效果列表")
                } footer: {
                    Text("左滑或编辑模式可删除到回收站。粒子：Metal 点云。二次元：蓝吸/红斥；狂暴/螺旋/条带/琥珀蓄力。冲击波：黑白闪+泛光。一剑开天门：远景斩裂+天门。斩击：横斩裂缝+冲击波。弧斩：自动刀光。截断：球体按切面分成两块。敌人：厚剪影与箭簇。一斩 / 斩月 / 丝光拖尾：食指跟随（共用一手追踪）。转换世界 A 球体放大 / B 系统径向 / C 遮罩揭开 / D 空间侵蚀。结印播放仍走同一 HandTrackingModel。")
                }

                Section {
                    NavigationLink {
                        EffectTrashView()
                    } label: {
                        HStack {
                            Label("回收站", systemImage: "trash")
                            Spacer()
                            if trashCount > 0 {
                                Text("\(trashCount)")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle("特效")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !visible.isEmpty {
                        EditButton()
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if appModel.immersivePhase != .open, appModel.immersivePhase != .opening {
                        Button("侵蚀速度 · \(appModel.groundErosionSpeedTitle)") {
                            appModel.cycleGroundErosionSpeed()
                        }
                    }
                    if appModel.immersivePhase == .open, appModel.activeEffect == .heavenSplitterFull {
                        Button("挥剑开天") {
                            appModel.triggerHeavenSplitterFullSlash()
                        }
                        Button(appModel.heavenSplitterFullAutoLoop ? "自动循环：开" : "自动循环：关") {
                            appModel.heavenSplitterFullAutoLoop.toggle()
                        }
                    }
                    if appModel.immersivePhase == .open, appModel.activeEffect == .heavenSplitterClaude {
                        Button("挥剑开天") {
                            appModel.triggerHeavenSplitterClaudeSlash()
                        }
                        Button(appModel.heavenSplitterClaudeAutoLoop ? "自动循环：开" : "自动循环：关") {
                            appModel.heavenSplitterClaudeAutoLoop.toggle()
                        }
                    }
                    if appModel.immersivePhase == .open {
                        Button("退出空间") {
                            Task { await closeSpace() }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 480)
    }

    private func select(_ effect: EffectID) async {
        // If a space is already open (e.g. mudra), dismiss first to avoid duplicate load / crash.
        if appModel.immersivePhase == .open || appModel.immersivePhase == .opening {
            await dismissImmersiveSpace()
            appModel.immersivePhase = .closed
            // Let the previous ImmersiveView fully tear down before reopening.
            try? await Task.sleep(for: .milliseconds(250))
        }

        appModel.activeEffect = effect
        appModel.prepareImmersion(for: effect)
        await openSpace()
    }

    private func moveToTrash(_ effect: EffectID) async {
        if appModel.activeEffect == effect, appModel.immersivePhase == .open || appModel.immersivePhase == .opening {
            await closeSpace()
        }
        appModel.effectCatalog.moveToTrash(effect)
    }

    private func moveToTrash(at offsets: IndexSet, from visible: [EffectID]) async {
        let targets = offsets.compactMap { visible.indices.contains($0) ? visible[$0] : nil }
        if let active = appModel.activeEffect, targets.contains(active),
           appModel.immersivePhase == .open || appModel.immersivePhase == .opening {
            await closeSpace()
        }
        appModel.effectCatalog.moveToTrash(at: offsets, from: visible)
    }

    private func openSpace() async {
        if appModel.stagePhase == .open || appModel.stagePhase == .opening {
            await dismissImmersiveSpace()
            appModel.stagePhase = .closed
        }
        appModel.immersivePhase = .opening
        switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
        case .opened:
            appModel.immersivePhase = .open
        case .userCancelled:
            appModel.immersivePhase = .closed
            appModel.activeEffect = nil
            appModel.resetImmersionStyle()
        case .error:
            appModel.immersivePhase = .failed
            appModel.activeEffect = nil
            appModel.resetImmersionStyle()
        @unknown default:
            appModel.immersivePhase = .failed
            appModel.activeEffect = nil
            appModel.resetImmersionStyle()
        }
    }

    private func closeSpace() async {
        await dismissImmersiveSpace()
        appModel.immersivePhase = .closed
        appModel.activeEffect = nil
        appModel.resetImmersionStyle()
    }
}

#Preview {
    EffectsView()
        .environment(AppModel())
}
