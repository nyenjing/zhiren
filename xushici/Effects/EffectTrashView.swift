//
//  EffectTrashView.swift
//  xushici
//

import SwiftUI

struct EffectTrashView: View {
    @Environment(AppModel.self) private var appModel
    @State private var pendingPermanentDelete: EffectID?
    @State private var confirmEmptyTrash = false

    var body: some View {
        let trashed = appModel.effectCatalog.trashedEffects

        List {
            Section {
                if trashed.isEmpty {
                    Text("回收站为空。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(trashed) { effect in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(effect.title)
                                    .font(.headline)
                                Text(effect.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 8)
                            Button("恢复") {
                                appModel.effectCatalog.restoreFromTrash(effect)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 4)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("永久删除", role: .destructive) {
                                pendingPermanentDelete = effect
                            }
                            Button("恢复") {
                                appModel.effectCatalog.restoreFromTrash(effect)
                            }
                            .tint(.cyan)
                        }
                    }
                    .onDelete { offsets in
                        // Edit-mode trash → permanent delete with confirmation for single;
                        // multi-select maps to permanent without per-row alert.
                        if offsets.count == 1, let index = offsets.first,
                           trashed.indices.contains(index) {
                            pendingPermanentDelete = trashed[index]
                        } else {
                            appModel.effectCatalog.permanentlyDelete(at: offsets, from: trashed)
                        }
                    }
                }
            } header: {
                Text("已删除")
            } footer: {
                Text("「恢复」回到特效列表。「永久删除」后不再出现在回收站（仅藏 UI，代码仍在）。")
            }
        }
        .navigationTitle("回收站")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !trashed.isEmpty {
                    Menu {
                        Button("全部恢复") {
                            appModel.effectCatalog.restoreAllFromTrash()
                        }
                        Button("清空回收站", role: .destructive) {
                            confirmEmptyTrash = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                if !trashed.isEmpty {
                    EditButton()
                }
            }
        }
        .alert(
            "永久删除？",
            isPresented: Binding(
                get: { pendingPermanentDelete != nil },
                set: { if !$0 { pendingPermanentDelete = nil } }
            )
        ) {
            Button("永久删除", role: .destructive) {
                if let effect = pendingPermanentDelete {
                    appModel.effectCatalog.permanentlyDelete(effect)
                }
                pendingPermanentDelete = nil
            }
            Button("取消", role: .cancel) {
                pendingPermanentDelete = nil
            }
        } message: {
            if let effect = pendingPermanentDelete {
                Text("「\(effect.title)」将从回收站移除，无法再恢复到列表。")
            }
        }
        .alert("清空回收站？", isPresented: $confirmEmptyTrash) {
            Button("清空", role: .destructive) {
                appModel.effectCatalog.emptyTrash()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("回收站内全部特效将被永久删除，无法再恢复到列表。")
        }
    }
}

#Preview {
    NavigationStack {
        EffectTrashView()
    }
    .environment(AppModel())
}
