//
//  ModulesView.swift
//  GnoixLab
//

import SwiftUI
import Combine
import PluginKit

struct ModulesView: View {
    @State private var revision = 0

    @MainActor private var modules: [RegisteredModule] { ModuleRegistry.shared.sortedModules }
    @MainActor private var settingsEntries: [ModuleSettingsEntry] { ModuleSettingsRegistry.shared.allEntries }

    var body: some View {
        List {
            Section {
                ForEach(modules) { item in
                    NavigationLink {
                        ModuleHostView(registration: item)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.descriptor.iconSystemName)
                                .frame(width: 26)
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.descriptor.title)
                                Text("\(item.descriptor.id) · v\(item.descriptor.version)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("模块（\(modules.count)）")
            } footer: {
                Text("这份列表完全来自 ModuleRegistry.sortedModules —— 外壳没有 import 任何具体模块类型。")
            }

            Section {
                if settingsEntries.isEmpty {
                    Text("没有模块注册设置入口").foregroundStyle(.secondary)
                } else {
                    ForEach(settingsEntries) { entry in
                        NavigationLink {
                            entry.destination()
                        } label: {
                            Label(entry.title, systemImage: entry.iconSystemName)
                        }
                    }
                }
            } header: {
                Text("模块设置入口（ModuleSettingsRegistry）")
            } footer: {
                Text("设置页也由模块自带，外壳只负责渲染入口行。")
            }
        }
        .navigationTitle("模块")
        .id(revision)
        .onReceive(NotificationCenter.default.publisher(for: .gnoixRegistryChanged)) { _ in
            revision += 1
        }
    }
}

/// 把注册表里的懒工厂变成真实实例，并演示生命周期回调
struct ModuleHostView: View {
    let registration: RegisteredModule

    @State private var instance: GnoixModule?

    var body: some View {
        Group {
            if let instance {
                instance.makeRootView(context: HostEnvironment.shared.context(for: registration.id))
            } else {
                ProgressView("装配中…")
            }
        }
        .navigationTitle(registration.descriptor.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if instance == nil {
                instance = registration.makeModule()
            }
            ModuleRegistry.shared.notifyActivated(id: registration.id)
        }
        .onDisappear {
            ModuleRegistry.shared.notifyDeactivated(id: registration.id)
        }
    }
}
