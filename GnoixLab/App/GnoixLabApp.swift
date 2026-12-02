//
//  GnoixLabApp.swift
//  GnoixLab
//

import SwiftUI
import PluginKit

@main
struct GnoixLabApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if appModel.showDiagnostics {
                    DiagnosticsView()
                } else {
                    RootView()
                        .environmentObject(appModel)
                        .environmentObject(PluginStore.shared)
                        .environmentObject(RepoSourceService.shared)
                        .environmentObject(HostRouter.shared)
                        .environmentObject(LogStore.shared)
                }
            }
        }
    }
}

/// 启动编排。放在 MainActor 上，App.init 里只做不依赖隔离的最小动作。
@MainActor
final class AppModel: ObservableObject {
    @Published var showDiagnostics = false
    @Published var booted = false
    @Published var bootNote = "尚未启动"

    init() {
        LaunchPhase.mark("app.init")
        LaunchPhase.attempts += 1
        // 连崩两次才降级到诊断页：首次安装、用户主动杀进程都不会命中
        showDiagnostics = LaunchPhase.attempts >= 3
    }

    func boot() {
        guard !booted else { return }
        booted = true

        HostPaths.ensureDirs()
        GnoixRouterAccess.router = HostRouter.shared
        LaunchPhase.mark("host.ready")

        // ① 内置模块：外壳唯一「知道」具体模块的地方，就是这份注册器清单
        GnoixModuleBootstrap.registrars = [HostInfoRegistrar.self]
        GnoixModuleBootstrap.registerBuiltInModules(routing: HostRouter.shared)
        LaunchPhase.mark("builtin.registered")

        // ② 仓库源订阅
        RepoSourceService.shared.bootstrap()
        LaunchPhase.mark("repos.ready")

        // ③ 插件：读清单 → 首次种入示例 → 逐个加载进注册表
        PluginStore.shared.bootstrap()
        LaunchPhase.mark("plugins.ready")

        let count = ModuleRegistry.shared.sortedModules.count
        bootNote = "已装配 \(count) 个模块"
        LaunchPhase.mark("boot.done.modules=\(count)")
    }

    func markRootMounted() {
        LaunchPhase.attempts = 0
        LaunchPhase.mark("root.mounted")
    }
}
