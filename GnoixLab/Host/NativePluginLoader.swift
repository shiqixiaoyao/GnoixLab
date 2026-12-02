//
//  NativePluginLoader.swift
//  GnoixLab
//
//  原生插件加载器：dlopen → NSClassFromString → register()
//
//  这是整个插件体系最关键的一段代码，也是唯一一段「宿主侧」逻辑
//  （Gnoix 官方没开源 ModulePluginLoader，这里按契约推出一致实现）。
//
//  ⚠️ iOS 现实：非越狱设备上，沙盒里下载来的 .dylib/.framework 没有合法代码签名，
//  dlopen 会被 amfid 拦下（报错通常是 "code signature invalid"）。
//  本 App 如实把 dlerror() 原文显示在插件页 —— 失败原因本身就是教材。
//  唯一能成功的情形：插件与宿主同一证书签出（例如随包内嵌的 SamplePlugin）。
//

import Foundation
import PluginKit

@MainActor
final class NativePluginLoader {
    static let shared = NativePluginLoader()

    /// 已 dlopen 的句柄。插件模块可能长期被持有，这里不主动 dlclose
    private var handles: [String: UnsafeMutableRawPointer] = [:]

    func load(_ record: InstalledPlugin) -> (ok: Bool, note: String) {
        let manifest = record.manifest

        // ① 契约版本闸门：版本对不上直接拒绝，别让它在运行时炸
        guard manifest.apiVersion == GnoixPluginKitVersion.apiVersion else {
            return (false, "apiVersion \(manifest.apiVersion) ≠ 宿主 \(GnoixPluginKitVersion.apiVersion)，按契约拒绝加载")
        }

        // ② 重复注册保护
        if ModuleRegistry.shared.contains(id: manifest.id) {
            return (true, "模块 \(manifest.id) 已在注册表中，跳过重复加载")
        }

        // ③ 定位二进制
        guard let binary = resolveBinary(record) else {
            let hint = manifest.binaryPath ?? "nil（自动探测也没找到 .framework/.dylib）"
            return (false, "找不到动态库：\(hint)")
        }

        // ④ dlopen —— iOS 上的签名闸门就在这一步
        guard let handle = dlopen(binary.path, RTLD_NOW | RTLD_LOCAL) else {
            let raw = dlerror()
            let text = raw == nil ? "未知错误" : String(cString: raw!)
            return (false, "dlopen 失败（\(binary.lastPathComponent)）：\(text)")
        }

        // ⑤ 按 @objc 类名找入口类（类名查找跨动态库是稳定的）
        guard let cls = NSClassFromString(manifest.entryClass) else {
            dlclose(handle)
            return (false, "找不到入口类 \(manifest.entryClass)：NSClassFromString 返回 nil")
        }

        guard let entry = cls as? GnoixPluginEntryPoint.Type else {
            dlclose(handle)
            return (false, "\(manifest.entryClass) 未实现 GnoixPluginEntryPoint")
        }

        // ⑥ 让插件自己把模块塞进注册表
        entry.register()

        // ⑦ 校验插件真的注册进来了
        guard ModuleRegistry.shared.contains(id: manifest.id) else {
            return (false, "入口 register() 已执行，但注册表里没有 \(manifest.id)（模块 descriptor.id 与 manifest.id 不一致？）")
        }

        handles[manifest.id] = handle
        let title = ModuleRegistry.shared.module(id: manifest.id)?.descriptor.title ?? manifest.name
        return (true, "已加载：\(title)")
    }

    func unload(_ pluginID: String) {
        guard let handle = handles.removeValue(forKey: pluginID) else { return }
        dlclose(handle)
    }

    // MARK: - 二进制探测

    private func resolveBinary(_ record: InstalledPlugin) -> URL? {
        let fm = FileManager.default
        let dir = record.directoryURL

        if let relative = record.manifest.binaryPath, !relative.isEmpty {
            let explicit = dir.appendingPathComponent(relative)
            if fm.fileExists(atPath: explicit.path) { return explicit }
        }

        guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return nil }
        for name in items.sorted() {
            if name.hasSuffix(".dylib") {
                return dir.appendingPathComponent(name)
            }
            if name.hasSuffix(".framework") {
                let inner = dir
                    .appendingPathComponent(name)
                    .appendingPathComponent(String(name.dropLast(".framework".count)))
                if fm.fileExists(atPath: inner.path) { return inner }
            }
        }
        return nil
    }
}
