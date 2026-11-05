//
//  BakeriAdminApp.swift
//  Bakeri Admin
//

import SwiftUI

@main
struct BakeriAdminApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(DS.ink)
                .preferredColorScheme(.light)
                .toolbarBackground(DS.pageBg, for: .windowToolbar)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1320, height: 820)
    }
}
