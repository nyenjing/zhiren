//
//  ToleranceSettingsView.swift
//  xushici
//

import SwiftUI

struct ToleranceSettingsView: View {
    @Bindable var settings: ToleranceSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("识别 / 添加稳定容差") {
                    SteppedFloatRow(
                        title: "屈伸比 ±",
                        value: $settings.ratioEpsilon,
                        range: 0.02...0.25,
                        step: 0.01,
                        format: "%.2f"
                    )
                    SteppedFloatRow(
                        title: "距离 ± (m)",
                        value: $settings.distanceEpsilonMeters,
                        range: 0.01...0.12,
                        step: 0.005,
                        format: "%.3f"
                    )
                    SteppedFloatRow(
                        title: "掌相对 dot ±",
                        value: $settings.dotEpsilon,
                        range: 0.05...0.5,
                        step: 0.05,
                        format: "%.2f"
                    )
                }

                Section("添加模式") {
                    SteppedDoubleRow(
                        title: "维持时长 (s)",
                        value: $settings.addHoldSeconds,
                        range: 1...10,
                        step: 0.5,
                        format: "%.1f"
                    )
                }

                Section {
                    Button("恢复默认") {
                        settings.resetToDefaults()
                    }
                }
            }
            .navigationTitle("容差设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 480)
    }
}

private struct SteppedFloatRow: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let format: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(String(format: format, value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Stepper("", value: $value, in: range, step: step)
                .labelsHidden()
        }
    }
}

private struct SteppedDoubleRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(String(format: format, value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Stepper("", value: $value, in: range, step: step)
                .labelsHidden()
        }
    }
}
