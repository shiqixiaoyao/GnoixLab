//
//  BuiltinModules.swift
//  GnoixLab
//
//  内置模块的「自注册器」。
//  这就是外壳唯一知道具体模块类型的地方 —— 换成插件注册时，这里一行都不用改。
//

import SwiftUI
import Combine
import PluginKit

@MainActor
struct HostInfoRegistrar: GnoixModuleRegistrar {
    static var registrationOrder: Int { 10 }

    static func register(routing: GnoixHostRouting) {
        let descriptor = GnoixModuleDescriptor(
            id: "builtin.hostinfo",
            title: "宿主自检",
            iconSystemName: "stethoscope",
            order: 10,
            version: "1.0.0"
        )

        ModuleRegistry.shared.register(
            RegisteredModule(descriptor: descriptor, capabilities: [.largeCache]) {
                HostInfoModule()
            }
        )

        ModuleSettingsRegistry.shared.register(
            ModuleSettingsEntry(
                moduleID: descriptor.id,
                title: descriptor.title,
                iconSystemName: descriptor.iconSystemName,
                tintColor: .teal
            ) {
                AnyView(HostInfoSettingsView(moduleID: descriptor.id))
            }
        )
    }
}

// MARK: - 模块

@MainActor
final class HostInfoModule: GnoixModule {
    static let descriptor = GnoixModuleDescriptor(
        id: "builtin.hostinfo",
        title: "宿主自检",
        iconSystemName: "stethoscope",
        order: 10,
        version: "1.0.0"
    )

    static let capabilities: Set<GnoixCapability> = [.largeCache]

    private var lastContext: GnoixModuleContext?

    func makeRootView(context: GnoixModuleContext) -> AnyView {
        lastContext = context
        return AnyView(HostInfoView(context: context))
    }

    func makeSettingsView(context: GnoixModuleContext) -> AnyView? {
        AnyView(HostInfoSettingsView(moduleID: context.moduleID))
    }

    func moduleDidActivate() {
        lastContext?.logger.log("宿主自检模块被激活", level: .info, tag: "lifecycle")
    }
}

// MARK: - 界面

struct HostInfoView: View {
    let context: GnoixModuleContext
    @State private var revision = 0

    @MainActor private var modules: [RegisteredModule] { ModuleRegistry.shared.sortedModules }

    var body: some View {
        List {
            Section("宿主") {
                LabeledContent("App 版本", value: appVersion)
                LabeledContent("契约 apiVersion", value: String(GnoixPluginKitVersion.apiVersion))
                LabeledContent("已装配模块", value: String(modules.count))
            }

            Section {
                ForEach(modules) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.descriptor.iconSystemName)
                            .frame(width: 24)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.descriptor.title)
                            Text("\(item.descriptor.id) · order \(item.descriptor.order) · v\(item.descriptor.version)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !item.capabilities.isEmpty {
                            Text(item.capabilities.map { $0.rawValue }.joined(separator: ","))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("注册表快照")
            } footer: {
                Text("内置模块、原生插件、脚本插件最终都落在这张表里，装配层不区分来源。")
            }

            Section("注入的服务") {
                LabeledContent("网络", value: context.network.isConnected ? (context.network.isWiFi ? "Wi-Fi" : "蜂窝") : "离线")
                LabeledContent("数据目录", value: context.storage.dataDirectory.lastPathComponent)
                LabeledContent("占用", value: "\(context.storage.currentUsageBytes()) B")
            }

            Section("跨模块意图（GnoixHostRouting）") {
                Button("requestSearch()") { GnoixRouterAccess.requestSearch() }
                Button("requestHistory()") { GnoixRouterAccess.requestHistory() }
                Text(HostRouter.shared.lastIntent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("宿主自检")
        .navigationBarTitleDisplayMode(.inline)
        .id(revision)
        .onReceive(NotificationCenter.default.publisher(for: .gnoixRegistryChanged)) { _ in
            revision += 1
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

struct HostInfoSettingsView: View {
    let moduleID: String

    var body: some View {
        List {
            Section("模块") {
                LabeledContent("moduleID", value: moduleID)
            }
            Section("契约层") {
                LabeledContent("apiVersion", value: String(GnoixPluginKitVersion.apiVersion))
                LabeledContent("插件目录", value: "Documents/Plugins/")
                LabeledContent("模块数据", value: "Documents/Modules/")
            }
            Section {
                Text("这个设置页是模块自己注册进来的，外壳没写过任何一行关于它的代码。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("模块设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
