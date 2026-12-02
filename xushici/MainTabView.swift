//
//  MainTabView.swift
//  xushici
//

import SwiftUI

struct MainTabView: View {
    @State private var tab = ProcessInfo.processInfo.arguments.contains("-StageOpen") ? "stage" : "mudra"

    var body: some View {
        TabView(selection: $tab) {
            Tab("结印", systemImage: "hand.raised.fill", value: "mudra") {
                ContentView()
            }
            Tab("特效", systemImage: "sparkles", value: "effects") {
                EffectsView()
            }
            Tab("训练场", systemImage: "moon.haze.fill", value: "stage") {
                StageLevelView()
            }
        }
    }
}

#Preview {
    MainTabView()
        .environment(AppModel())
}
