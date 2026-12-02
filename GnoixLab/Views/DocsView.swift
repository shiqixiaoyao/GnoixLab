//
//  DocsView.swift
//  GnoixLab
//
//  把「这套东西怎么运作」直接写在 App 里，装到手机上也能对着看。
//

import SwiftUI
import PluginKit

struct DocsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section(
                    title: "1. 三个目标，依赖单向",
                    body: """
                    PluginKit.framework  ← 契约层（只定义协议与数据结构）
                       ↑            ↑
                    GnoixLab.app   SamplePlugin.framework

                    PluginKit 必须是**动态** framework。若把契约层静态分别编进宿主和插件，\
                    两边各有一份 ModuleRegistry.shared，插件注册进自己那份单例，宿主永远查不到。
                    """
                )

                section(
                    title: "2. 一次插件加载的七步",
                    body: """
                    ① 读 manifest.json → GnoixPluginManifest
                    ② apiVersion 必须 == GnoixPluginKitVersion.apiVersion
                    ③ 定位二进制：manifest.binaryPath，或自动探测 *.framework / *.dylib
                    ④ dlopen(path, RTLD_NOW)      ← iOS 的签名闸门就在这一步
                    ⑤ NSClassFromString(entryClass)
                    ⑥ 转成 GnoixPluginEntryPoint.Type，调用 register()
                    ⑦ 回查 ModuleRegistry.contains(id)，确认真的注册进来了

                    GnoixLab/PluginStore.swift  的 activate() 走的就是这七步，\
                    GnoixLab/Host/NativePluginLoader.swift 里能看到每一步失败的原文报错。
                    """
                )

                section(
                    title: "3. manifest.json",
                    body: """
                    {
                      "id": "com.example.plugin",
                      "name": "示例插件",
                      "version": "1.0.0",
                      "apiVersion": 1,
                      "entryClass": "MyPluginEntry",
                      "binaryPath": "MyPlugin.framework/MyPlugin",
                      "author": "you",
                      "details": "说明"
                    }

                    插件入口类必须是 @objc 可见名，且实现 GnoixPluginEntryPoint：

                    @objc(MyPluginEntry)
                    @MainActor
                    public final class MyPluginEntry: NSObject, GnoixPluginEntryPoint {
                        public static func register() {
                            ModuleRegistry.shared.register(
                                RegisteredModule(descriptor: MyModule.descriptor,
                                                 capabilities: MyModule.capabilities) { MyModule() }
                            )
                        }
                    }
                    """
                )

                section(
                    title: "4. 为什么侧载包里的原生插件一定失败",
                    body: """
                    iOS 只允许加载有合法签名的可执行映像（amfid 校验），且要求签名与宿主同源。\
                    你自己签名安装的 App，沙盒里下载来的 .dylib 没有 Apple 认可的签名，\
                    dlopen 会直接失败，报错形如：

                    dlopen 失败（X.framework/X）：code signature invalid

                    这不是代码 bug，是平台限制 —— TrollStore 存在的原因之一就是这个。\
                    所以「插件页」里那个失败状态是预期行为，报错原文就是结论。
                    唯一能成功的场景：插件随宿主同一证书签出（本 App 内嵌的 SamplePlugin 就是）。
                    """
                )

                section(
                    title: "5. 脚本插件协议（100% 能跑的那条路）",
                    body: """
                    一个 main.js，导出三个东西：

                    var plugin = {
                      manifest: { id, name, version, title, icon, order },
                      view: function (host) {
                        return {
                          subtitle: "一句话说明",
                          sections: [{
                            header: "分组",
                            footer: "页脚说明",
                            rows: [
                              { kind: "info",   title: "键", value: "值" },
                              { kind: "button", id: "do", title: "点我", detail: "说明" },
                              { kind: "note",   title: "纯文本" }
                            ]
                          }]
                        };
                      },
                      action: function (id, host) {
                        return { toast: "提示语", reload: true };
                      }
                    };

                    host 只暴露四个方法：
                      host.log(msg)
                      host.pref(key, default) -> String
                      host.setPref(key, value)
                      host.info() -> { appVersion, system, model, locale }

                    渲染就是「脚本返回 JSON，宿主用 SwiftUI 画」—— 和 Gnoix 的规则化视频源\
                    一个思路：把宿主当渲染器，逻辑留在脚本里。
                    """
                )

                section(
                    title: "6. 仓库源协议",
                    body: """
                    index.json：

                    {
                      "name": "我的源",
                      "apiVersion": 1,
                      "updatedAt": "2026-12-02",
                      "plugins": [{
                        "id": "hello_js",
                        "name": "你好脚本",
                        "version": "1.1.0",
                        "apiVersion": 1,
                        "kind": "script",
                        "title": "你好脚本",
                        "icon": "hand.wave",
                        "order": 100,
                        "author": "you",
                        "details": "说明",
                        "package": "packages/hello.js"
                      }]
                    }

                    package 两种形态：
                      · xxx.js   单文件脚本包，内容就是 main.js
                      · xxx.json { format, manifest, files: { "相对路径": "文本" } }

                    安装流程：拉索引 → 展示版本 → 比对已装版本（VersionCompare）→
                    下载 package → 落到 Documents/Plugins/<id>/ → 走同一套加载流程。
                    """
                )

                section(
                    title: "7. 目录约定",
                    body: """
                    Documents/Plugins/<manifest.id>/
                        manifest.json
                        main.js               （脚本插件）
                        X.framework/X         （原生插件）

                    Documents/Modules/<moduleID>/   模块私有数据（GnoixStorageProviding）
                    Documents/plugin-store.json     已安装清单
                    Documents/launch.phase.txt      启动分步打点，崩溃排查用

                    用「文件」App 打开 我的 iPhone → GnoixLab 就能直接看到这些。
                    """
                )

                Text("契约层文件 vendor 自 github.com/oilycn/Gnoix（PluginKit），其余为本工程实现。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .padding(16)
        }
        .navigationTitle("说明")
    }

    private func section(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(body)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
