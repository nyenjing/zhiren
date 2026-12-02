//
//  xushiciApp.swift
//  xushici
//

import SwiftUI

@main
struct xushiciApp: App {
    @State private var appModel = AppModel()

    var body: some Scene {
        @Bindable var appModel = appModel

        WindowGroup(id: "main") {
            MainTabView()
                .environment(appModel)
        }

        ImmersiveSpace(id: appModel.immersiveSpaceID) {
            ImmersiveView()
                .environment(appModel)
        }
        .immersionStyle(
            selection: $appModel.immersionStyle,
            in: .mixed, .progressive, .full
        )

        ImmersiveSpace(id: appModel.stageSpaceID) {
            StageImmersiveView()
                .environment(appModel)
        }
        .immersionStyle(selection: $appModel.stageImmersionStyle, in: .full)
    }
}
