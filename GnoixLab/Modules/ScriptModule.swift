//
//  ScriptModule.swift
//  GnoixLab
//
//  把脚本插件包装成契约层的 GnoixModule。
//
//  这里暴露一个真实的设计冲突，值得记一笔：
//  契约要求 `static var descriptor`，而脚本插件的 id/title 只有把 JS 求值之后才知道。
//  Swift 的 static 属性不可能依赖实例状态，所以包装器只能给一个占位 descriptor，
//  「对外真实描述符」由注册表记录 RegisteredModule 携带 —— 宿主 UI 读的一直是后者。
//

import SwiftUI
import PluginKit

@MainActor
final class ScriptModuleAdapter: GnoixModule {
    static var descriptor: GnoixModuleDescriptor {
        GnoixModuleDescriptor(
            id: "script.adapter",
            title: "脚本适配器占位",
            iconSystemName: "curlybraces",
            order: 9000
        )
    }

    let meta: ScriptMeta
    let runtime: ScriptRuntime

    init(meta: ScriptMeta, runtime: ScriptRuntime) {
        self.meta = meta
        self.runtime = runtime
    }

    func makeRootView(context: GnoixModuleContext) -> AnyView {
        AnyView(ScriptModuleView(runtime: runtime, moduleTitle: meta.title ?? meta.name ?? meta.id))
    }

    func makeSettingsView(context: GnoixModuleContext) -> AnyView? {
        AnyView(ScriptModuleSettingsView(runtime: runtime, context: context))
    }

    func moduleDidActivate() {
        GnoixScriptLog.shared.log("\(meta.id) 被激活", level: .info, tag: "lifecycle")
    }

    func moduleDidDeactivate() {
        GnoixScriptLog.shared.log("\(meta.id) 被挂起", level: .info, tag: "lifecycle")
    }
}

// MARK: - 根视图：渲染 JS 返回的视图 JSON

struct ScriptModuleView: View {
    let runtime: ScriptRuntime
    let moduleTitle: String

    @State private var spec: ScriptViewSpec?
    @State private var errorText: String?
    @State private var loading = true
    @State private var toast: String?

    private var sections: [ScriptSectionSpec] { spec?.sections ?? [] }

    var body: some View {
        List {
            if let errorText {
                Section {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.red)
                } header: {
                    Text("脚本报错")
                }
            }

            if let subtitle = spec?.subtitle {
                Section {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(Array(sections.enumerated()), id: \.offset) { item in
                Section {
                    ForEach(Array((item.element.rows ?? []).enumerated()), id: \.offset) { rowItem in
                        rowView(rowItem.element)
                    }
                } header: {
                    if let header = item.element.header {
                        Text(header)
                    }
                } footer: {
                    if let footer = item.element.footer {
                        Text(footer)
                    }
                }
            }
        }
        .overlay {
            if loading {
                ProgressView()
            }
        }
        .navigationTitle(moduleTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("重绘") { reload() }
        }
        .onAppear {
            if spec == nil { reload() }
        }
        .alert("脚本提示", isPresented: Binding(
            get: { toast != nil },
            set: { if !$0 { toast = nil } }
        )) {
            Button("好") { toast = nil }
        } message: {
            Text(toast ?? "")
        }
    }

    @ViewBuilder
    private func rowView(_ row: ScriptRowSpec) -> some View {
        switch row.kind ?? "info" {
        case "button", "action":
            Button {
                perform(row.action ?? row.title ?? "")
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title ?? "按钮").foregroundStyle(Color.accentColor)
                    if let detail = row.detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        case "note":
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title ?? "")
                if let detail = row.detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        default:
            HStack {
                Text(row.title ?? "")
                Spacer()
                Text(row.value ?? "—").foregroundStyle(.secondary)
            }
        }
    }

    private func reload() {
        loading = true
        runtime.render { result in
            loading = false
            switch result {
            case .success(let value):
                spec = value
                errorText = nil
            case .failure(let message):
                errorText = message
            }
        }
    }

    private func perform(_ id: String) {
        runtime.perform(actionID: id) { result, error in
            if let error {
                errorText = error
                return
            }
            if let message = result?.toast {
                toast = message
            }
            if result?.reload == true {
                reload()
            }
        }
    }
}

// MARK: - 设置页：直接展示注入进来的服务

struct ScriptModuleSettingsView: View {
    let runtime: ScriptRuntime
    let context: GnoixModuleContext

    var body: some View {
        List {
            Section("脚本") {
                LabeledContent("脚本 id", value: runtime.meta?.id ?? "?")
                LabeledContent("版本", value: runtime.meta?.version ?? "?")
                LabeledContent("moduleID", value: context.moduleID)
            }
            Section("宿主注入的服务") {
                LabeledContent("数据目录", value: context.storage.dataDirectory.lastPathComponent)
                LabeledContent("缓存占用", value: "\(context.storage.currentUsageBytes()) B")
                LabeledContent("网络", value: context.network.isConnected ? (context.network.isWiFi ? "Wi-Fi" : "蜂窝") : "离线")
                LabeledContent("圆角", value: "\(Int(context.theme.cardCornerRadius))")
            }
            Section {
                Button("清理缓存") {
                    try? context.storage.clearCache()
                    context.logger.log("脚本模块清理缓存", level: .info, tag: "settings")
                }
            }
        }
        .navigationTitle("脚本模块设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
