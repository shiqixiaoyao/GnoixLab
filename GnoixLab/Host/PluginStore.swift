//
//  PluginStore.swift
//  GnoixLab
//
//  已安装插件的清单、安装/卸载、以及「加载进注册表」的调度。
//

import Foundation
import Combine
import PluginKit

@MainActor
final class PluginStore: ObservableObject {
    static let shared = PluginStore()

    /// 内置示例原生插件的模块 id
    static let sampleNativeID = "com.gnoixlab.sample.native"
    /// 内置示例脚本插件的模块 id（仓库源里同名插件版本更高，用于演示更新）
    static let sampleScriptID = "hello_js"

    @Published private(set) var plugins: [InstalledPlugin] = []
    @Published private(set) var busyIDs: Set<String> = []
    @Published var lastMessage: String?

    private var indexURL: URL {
        HostPaths.documents.appendingPathComponent("plugin-store.json")
    }

    /// 脚本运行时必须被强引用住：SwiftUI 视图只是弱用到它
    private var scriptRuntimes: [String: ScriptRuntime] = [:]

    var sorted: [InstalledPlugin] {
        plugins.sorted { $0.manifest.name < $1.manifest.name }
    }

    func record(for id: String) -> InstalledPlugin? {
        plugins.first { $0.id == id }
    }

    // MARK: - 启动

    func bootstrap() {
        loadIndex()
        seedSampleNativePluginIfNeeded()
        seedSampleScriptPluginIfNeeded()
        for item in plugins where item.enabled {
            activate(item.id)
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([InstalledPlugin].self, from: data) else {
            plugins = []
            return
        }
        plugins = list
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(plugins) else { return }
        try? data.write(to: indexURL)
    }

    // MARK: - 加载 / 卸载

    func activate(_ id: String) {
        guard let index = plugins.firstIndex(where: { $0.id == id }) else { return }
        let record = plugins[index]

        let result: (ok: Bool, note: String)
        switch record.kind {
        case .native:
            result = NativePluginLoader.shared.load(record)
        case .script:
            result = loadScript(record)
        }

        plugins[index].loadNote = result.note
        plugins[index].loaded = result.ok
        save()
        notifyChange()
        LogStore.shared.append("\(record.manifest.name)：\(result.note)",
                               level: result.ok ? .info : .error,
                               tag: "plugin")
    }

    private func loadScript(_ record: InstalledPlugin) -> (ok: Bool, note: String) {
        if scriptRuntimes[record.id] != nil {
            return (true, "脚本运行时已存在，跳过重复加载")
        }
        guard record.manifest.apiVersion == GnoixPluginKitVersion.apiVersion else {
            return (false, "apiVersion \(record.manifest.apiVersion) ≠ 宿主 \(GnoixPluginKitVersion.apiVersion)")
        }
        if ModuleRegistry.shared.contains(id: record.id) {
            return (true, "模块已在注册表中")
        }
        guard let runtime = ScriptRuntime(
            directory: record.directoryURL,
            moduleID: record.id,
            prefs: HostEnvironment.shared.preferences
        ) else {
            return (false, "脚本运行时创建失败（main.js 缺失，或 plugin.manifest 解析失败）")
        }
        guard let meta = runtime.meta else { return (false, "脚本未导出 plugin.manifest") }
        guard meta.id == record.id else {
            return (false, "脚本 manifest.id=\(meta.id) 与目录 id=\(record.id) 不一致")
        }

        scriptRuntimes[record.id] = runtime

        // 注意这里的「占位 descriptor」：契约要求 static descriptor，
        // 但脚本插件的 id/title 只有运行期才知道，所以真实描述符放在注册表记录里。
        let adapter = ScriptModuleAdapter(meta: meta, runtime: runtime)
        let descriptor = GnoixModuleDescriptor(
            id: record.id,
            title: meta.title ?? meta.name ?? record.manifest.name,
            iconSystemName: meta.icon ?? "curlybraces",
            order: meta.order ?? 500,
            version: meta.version ?? record.manifest.version
        )
        ModuleRegistry.shared.register(
            RegisteredModule(descriptor: descriptor, capabilities: [.localNetwork]) { adapter }
        )
        return (true, "已加载脚本模块：\(descriptor.title)")
    }

    func deactivate(_ id: String) {
        ModuleRegistry.shared.releaseInstance(for: id)
        ModuleRegistry.shared.unregister(id: id)
        scriptRuntimes.removeValue(forKey: id)
        notifyChange()
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        guard let index = plugins.firstIndex(where: { $0.id == id }) else { return }
        plugins[index].enabled = enabled
        save()
        if enabled {
            activate(id)
        } else {
            deactivate(id)
        }
    }

    func reload(_ id: String) {
        deactivate(id)
        activate(id)
        lastMessage = "已重新加载 \(id)"
    }

    func uninstall(_ id: String) {
        deactivate(id)
        if let index = plugins.firstIndex(where: { $0.id == id }) {
            let directory = plugins[index].directoryURL
            try? FileManager.default.removeItem(at: directory)
            plugins.remove(at: index)
        }
        NativePluginLoader.shared.unload(id)
        save()
        notifyChange()
        lastMessage = "已卸载 \(id)"
    }

    // MARK: - 安装

    func installScript(source: String, entry: RepoPlugin, sourceID: String?) throws {
        let manifest = GnoixPluginManifest(
            id: entry.id,
            name: entry.name,
            version: entry.version,
            apiVersion: entry.apiVersion ?? GnoixPluginKitVersion.apiVersion,
            entryClass: "",
            binaryPath: nil,
            author: entry.author,
            details: entry.details
        )
        try write(manifest: manifest, files: ["main.js": source], sourceID: sourceID)
        activate(manifest.id)
    }

    func installPackage(_ package: RepoPackage, sourceID: String?) throws {
        try write(manifest: package.manifest, files: package.files, sourceID: sourceID)
        activate(package.manifest.id)
    }

    /// 落盘 + 记账。manifest.json 是插件目录的必需品，包里没带就按索引补一份。
    private func write(manifest: GnoixPluginManifest, files: [String: String], sourceID: String?) throws {
        let fm = FileManager.default
        let directory = HostPaths.pluginsRoot.appendingPathComponent(manifest.id, isDirectory: true)
        try? fm.removeItem(at: directory)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        for (relativePath, content) in files {
            let target = directory.appendingPathComponent(relativePath)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: target, atomically: true, encoding: .utf8)
        }

        if !files.keys.contains(GnoixPluginKitVersion.manifestFileName) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(manifest)
            try data.write(to: directory.appendingPathComponent(GnoixPluginKitVersion.manifestFileName))
        }

        let isScript = fm.fileExists(atPath: directory.appendingPathComponent("main.js").path)
        let record = InstalledPlugin(
            manifest: manifest,
            kind: isScript ? .script : .native,
            directoryName: manifest.id,
            installedAt: Date(),
            sourceID: sourceID,
            enabled: true,
            loadNote: "尚未加载",
            loaded: false
        )

        deactivate(manifest.id)
        if let index = plugins.firstIndex(where: { $0.id == manifest.id }) {
            plugins[index] = record
        } else {
            plugins.append(record)
        }
        save()
        notifyChange()
    }

    // MARK: - 种入示例

    /// 把随包分发的 SamplePlugin.framework 复制进插件目录，再走正常 dlopen 流程 ——
    /// 「安装」和「加载」用的是同一套代码路径，不是特判。
    private func seedSampleNativePluginIfNeeded() {
        let id = Self.sampleNativeID
        guard !plugins.contains(where: { $0.id == id }) else { return }

        // 内嵌 framework 在 App.app/Frameworks/ 下，Bundle.url(forResource:) 找不到它
        let frameworksDirectory = Bundle.main.bundleURL.appendingPathComponent("Frameworks", isDirectory: true)
        let bundled = frameworksDirectory.appendingPathComponent("SamplePlugin.framework", isDirectory: true)
        guard FileManager.default.fileExists(atPath: bundled.path) else {
            LogStore.shared.append("未找到内嵌 SamplePlugin.framework，跳过种入", level: .warn, tag: "plugin")
            return
        }

        let fm = FileManager.default
        let directory = HostPaths.pluginsRoot.appendingPathComponent(id, isDirectory: true)
        try? fm.removeItem(at: directory)
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.copyItem(at: bundled, to: directory.appendingPathComponent("SamplePlugin.framework", isDirectory: true))
        } catch {
            LogStore.shared.append("复制 SamplePlugin.framework 失败：\(error.localizedDescription)", level: .error, tag: "plugin")
            return
        }

        let manifest = GnoixPluginManifest(
            id: id,
            name: "示例原生插件",
            version: "1.0.0",
            apiVersion: GnoixPluginKitVersion.apiVersion,
            entryClass: "SamplePluginEntry",
            binaryPath: "SamplePlugin.framework/SamplePlugin",
            author: "GnoixLab",
            details: "独立编译的 framework，运行时从沙盒目录 dlopen 加载"
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(manifest) {
            try? data.write(to: directory.appendingPathComponent(GnoixPluginKitVersion.manifestFileName))
        }

        plugins.append(InstalledPlugin(
            manifest: manifest,
            kind: .native,
            directoryName: id,
            installedAt: Date(),
            sourceID: nil,
            enabled: true,
            loadNote: "尚未加载",
            loaded: false
        ))
        save()
    }

    /// 种入 1.0.0 版脚本插件；仓库源里的同名插件是 1.1.0，正好演示「可更新」
    private func seedSampleScriptPluginIfNeeded() {
        let id = Self.sampleScriptID
        guard !plugins.contains(where: { $0.id == id }) else { return }
        guard let url = Bundle.main.url(forResource: "hello", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            LogStore.shared.append("未找到内嵌 hello.js，跳过种入", level: .warn, tag: "plugin")
            return
        }

        let manifest = GnoixPluginManifest(
            id: id,
            name: "你好脚本",
            version: "1.0.0",
            apiVersion: GnoixPluginKitVersion.apiVersion,
            entryClass: "",
            binaryPath: nil,
            author: "GnoixLab",
            details: "随包种入的旧版本，去「仓库源」可以更新到 1.1.0"
        )
        do {
            try write(manifest: manifest, files: ["main.js": source], sourceID: nil)
        } catch {
            LogStore.shared.append("种入 hello.js 失败：\(error.localizedDescription)", level: .error, tag: "plugin")
        }
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: .gnoixRegistryChanged, object: nil)
    }
}
