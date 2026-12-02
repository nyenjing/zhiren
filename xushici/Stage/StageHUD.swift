//
//  StageHUD.swift
//  xushici
//
//  Helmet visor. The presenter parents it to the head anchor, so it
//  turns with the wearer instead of sitting in the world.
//

import SwiftUI

struct StageHelmetHUD: View {
    var session: StageSession
    var onCast: (StageSkill) -> Void
    var onRestart: () -> Void
    var onExit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.phase == .defeated {
                defeatBanner
            }
            HStack(alignment: .center, spacing: 14) {
                healthBlock
                skillRow
                tallyBlock
            }
            HStack {
                Text(session.status)
                    .font(.system(size: 12, weight: .medium, design: .serif))
                    .foregroundStyle(StagePalette.paperColor.opacity(0.82))
                Spacer(minLength: 12)
                Button("重置训练", action: onRestart)
                    .buttonStyle(.borderless)
                Button("离开", action: onExit)
                    .buttonStyle(.borderless)
                    .buttonBorderShape(.capsule)
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundStyle(StagePalette.paperColor.opacity(0.8))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(Color(red: 0.22, green: 0.09, blue: 0.07).opacity(0.34))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(borderColor, lineWidth: session.hurt > 0.15 ? 1.6 : 1)
        }
        .frame(width: 690)
    }

    private var borderColor: Color {
        session.hurt > 0.15 ? StagePalette.sealColor.opacity(0.95) : StagePalette.paperColor.opacity(0.38)
    }

    private var healthBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("生命")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .foregroundStyle(StagePalette.sealColor)
                Text("∞")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(StagePalette.paperColor)
                    .monospacedDigit()
            }
            healthBar
                .accessibilityLabel("无限生命")
        }
        .frame(width: 118, alignment: .leading)
    }

    private var healthBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [StagePalette.sealColor, StagePalette.paperColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(4, geo.size.width * CGFloat(session.healthFraction)))
            }
        }
        .frame(height: 7)
    }

    private var skillRow: some View {
        HStack(spacing: 8) {
            ForEach(StageSkill.allCases) { skill in
                SkillSealButton(
                    skill: skill,
                    fraction: session.cooldownFraction[skill] ?? 0,
                    enabled: session.phase == .fighting && session.isReady,
                    action: { onCast(skill) }
                )
            }
        }
    }

    private var tallyBlock: some View {
        VStack(alignment: .trailing, spacing: 4) {
            tally("入寇", value: session.paperCount)
            tally("已斩", value: session.slain)
        }
        .frame(width: 64, alignment: .trailing)
    }

    private func tally(_ title: String, value: Int) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .serif))
                .foregroundStyle(StagePalette.paperColor.opacity(0.62))
            Text("\(value)")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(StagePalette.paperColor)
                .monospacedDigit()
        }
    }

    private var defeatBanner: some View {
        HStack(spacing: 12) {
            Text("训练结束")
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(StagePalette.paperColor)
            Spacer()
            Button("再入纸阵", action: onRestart)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(StagePalette.sealColor)
                .font(.system(size: 13, weight: .semibold, design: .serif))
        }
    }
}

private struct SkillSealButton: View {
    var skill: StageSkill
    var fraction: Float
    var enabled: Bool
    var action: () -> Void

    private var ready: Bool { enabled && fraction < 0.04 }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottom) {
                VStack(spacing: 1) {
                    Text(skill.seal)
                        .font(.system(size: 26, weight: .semibold, design: .serif))
                        .foregroundStyle(StagePalette.color(for: skill))
                    Text(skill.title)
                        .font(.system(size: 11, weight: .semibold, design: .serif))
                        .foregroundStyle(StagePalette.paperColor)
                    Text(skill.effectName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(StagePalette.color(for: skill).opacity(0.9))
                    Text(skill.gesture)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(StagePalette.paperColor.opacity(0.55))
                }
                .padding(.vertical, 8)
                .frame(width: 108, height: 96)
                .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Rectangle()
                    .fill(Color.black.opacity(0.42))
                    .frame(width: 108, height: 96 * CGFloat(fraction))
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(StagePalette.color(for: skill).opacity(ready ? 0.95 : 0.28), lineWidth: ready ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel("\(skill.title)，\(skill.effectName)，\(skill.gesture)")
    }
}

struct StageAimMark: View {
    var hurt: Float

    var body: some View {
        ZStack {
            Circle()
                .stroke(StagePalette.paperColor.opacity(0.75), lineWidth: 1.2)
                .frame(width: 16, height: 16)
            Circle()
                .fill(hurt > 0.2 ? StagePalette.sealColor : StagePalette.paperColor.opacity(0.9))
                .frame(width: 3.5, height: 3.5)
        }
        .frame(width: 28, height: 28)
        .allowsHitTesting(false)
    }
}
