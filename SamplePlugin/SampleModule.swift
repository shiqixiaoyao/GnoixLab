//
//  SampleModule.swift
//  SamplePlugin
//
//  插件里的模块实现。注意它只 import PluginKit，不 import 宿主，
//  也不直接碰 UserDefaults / FileManager —— 所有能力都从 GnoixModuleContext 里拿。
//

import SwiftUI
import PluginKit

@MainActor
final class SampleModule: GnoixModule {
    static let descriptor = GnoixModuleDescriptor(
        id: "com.gnoixlab.sample.native",
        title: "原生插件示例",
        iconSystemName: "shippingbox.fill",
        order: 200,
        version: "1.0.0"
    )

    static let capabilities: Set<GnoixCapability> = []

    private var lastContext: GnoixModuleContext?

    func makeRootView(context: GnoixModuleContext) -> AnyView {
        lastContext = context
        return AnyView(SampleModuleView(context: context))
    }

    func makeSettingsView(context: GnoixModuleContext) -> AnyView? {
        AnyView(SampleModuleView(context: context))
    }

    func moduleDidActivate() {
        lastContext?.logger.log("原生插件模块被激活", level: .info, tag: "lifecycle")
    }

    func moduleDidDeactivate() {
        lastContext?.logger.log("原生插件模块被挂起", level: .info, tag: "lifecycle")
    }
}

struct SampleModuleView: View {
    let context: GnoixModuleContext

    @State private var counter = 0

    var body: some View {
        List {
            Section {
                Text("这一页来自独立编译的 SamplePlugin.framework，宿主里没有任何一行代码引用它的类型。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("它是怎么被挂上来的")
            }

            Section("宿主注入的上下文") {
                LabeledContent("moduleID", value: context.moduleID)
                LabeledContent("数据目录", value: context.storage.dataDirectory.lastPathComponent)
                LabeledContent("网络", value: context.network.isConnected ? (context.network.isWiFi ? "Wi-Fi" : "蜂窝") : "离线")
                LabeledContent("主题圆角", value: "\(Int(context.theme.cardCornerRadius))")
            }

            Section("用注入的服务做点事") {
                Stepper("计数：\(counter)", value: $counter)
                Button("写入宿主偏好") {
                    context.preferences.set(counter, forKey: "sample.counter")
                    context.logger.log("写入计数 \(counter)", level: .info, tag: "sample")
                }
                Button("读出宿主偏好") {
                    counter = context.preferences.integer(forKey: "sample.counter")
                }
                Button("清理本模块缓存") {
                    try? context.storage.clearCache()
                    context.logger.log("已清理缓存", level: .warn, tag: "sample")
                }
            }
        }
        .navigationTitle("原生插件示例")
        .navigationBarTitleDisplayMode(.inline)
    }
}
