//
//  RootView.swift
//  GnoixLab
//

import SwiftUI
import Foundation

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack { ModulesView() }
                .tabItem { Label("模块", systemImage: "square.grid.2x2") }
                .tag(0)

            NavigationStack { PluginsView() }
                .tabItem { Label("插件", systemImage: "puzzlepiece.extension") }
                .tag(1)

            NavigationStack { ReposView() }
                .tabItem { Label("仓库源", systemImage: "antenna.radiowaves.left.and.right") }
                .tag(2)

            NavigationStack { LogsView() }
                .tabItem { Label("日志", systemImage: "text.alignleft") }
                .tag(3)

            NavigationStack { DocsView() }
                .tabItem { Label("说明", systemImage: "book") }
                .tag(4)
        }
        .task { app.boot() }
        .onAppear { app.markRootMounted() }
    }
}

struct DiagnosticsView: View {
    @State private var text = LaunchPhase.read()

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("启动诊断")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清除记录并退出") {
                        LaunchPhase.reset()
                        LaunchPhase.attempts = 0
                        exit(0)
                    }
                }
            }
        }
    }
}
