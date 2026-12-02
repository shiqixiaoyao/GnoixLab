//
//  PluginModels.swift
//  GnoixLab
//
//  插件/仓库源的数据模型。
//
//  原生插件的 manifest 直接复用契约层 `GnoixPluginManifest`（一字不改），
//  仓库源索引则是宿主自定义的协议 —— Gnoix 官方的源协议没有开源，
//  这里定义了一套等价结构，够学、够扩展。
//

import Foundation
import PluginKit

extension Notification.Name {
    /// 注册表内容变化（插件加载/卸载）。视图靠它刷新，因为 ModuleRegistry 不是 ObservableObject。
    static let gnoixRegistryChanged = Notification.Name("GnoixLabRegistryChanged")
}

// MARK: - 插件类型

enum PluginKind: String, Codable {
    /// 编译产物：.framework / .dylib，走 dlopen
    case native
    /// JavaScriptCore 脚本，走桥接
    case script

    var title: String {
        switch self {
        case .native: return "原生 dylib"
        case .script: return "JS 脚本"
        }
    }

    var symbol: String {
        switch self {
        case .native: return "shippingbox.fill"
        case .script: return "curlybraces"
        }
    }
}

// MARK: - 已安装插件

struct InstalledPlugin: Codable, Identifiable, Equatable {
    var manifest: GnoixPluginManifest
    var kind: PluginKind
    /// 目录名（= manifest.id），Documents/Plugins/<directoryName>/
    var directoryName: String
    var installedAt: Date
    /// 来自哪个仓库源；nil 表示本地种入 / 手动导入
    var sourceID: String?
    var enabled: Bool
    /// 上次加载结果（原文，成功失败都记，便于对照）
    var loadNote: String
    var loaded: Bool

    var id: String { manifest.id }

    var directoryURL: URL {
        HostPaths.pluginsRoot.appendingPathComponent(directoryName, isDirectory: true)
    }
}

// MARK: - 仓库源

struct RepoSource: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// index.json 的完整 URL
    var url: String
    var enabled: Bool
}

/// 源索引。`plugins[].package` 支持两种形态：
///   · xxx.js   单文件脚本包（直连 JS 源码，最省事）
///   · xxx.json 多文件包 { format, manifest, files }
struct RepoIndex: Codable {
    var name: String?
    var apiVersion: Int?
    var updatedAt: String?
    var plugins: [RepoPlugin]
}

struct RepoPlugin: Codable, Identifiable {
    var id: String
    var name: String
    var version: String
    var apiVersion: Int?
    var kind: String?
    var title: String?
    var icon: String?
    var order: Int?
    var author: String?
    var details: String?
    /// 相对 index.json 的路径，或绝对 URL
    var package: String

    var resolvedKind: PluginKind {
        (kind == "script") ? .script : .native
    }

    var resolvedTitle: String { title ?? name }
    var resolvedIcon: String { icon ?? "puzzlepiece.extension" }
    var resolvedOrder: Int { order ?? 500 }
}

/// 多文件插件包（本地导入 / 未来放原生二进制时用）
struct RepoPackage: Codable {
    var format: Int?
    var manifest: GnoixPluginManifest
    /// 相对路径 -> 文本内容
    var files: [String: String]
}

// MARK: - 安装状态

enum RepoPluginState: Equatable {
    case notInstalled
    case installed
    case upgradable(installedVersion: String)

    var label: String {
        switch self {
        case .notInstalled: return "未安装"
        case .installed: return "已安装"
        case .upgradable(let v): return "可更新（\(v) →）"
        }
    }
}

// MARK: - 版本比较

enum VersionCompare {
    /// 语义化版本比较，忽略后缀（1.2.0-beta 视作 1.2.0）
    static func compare(_ lhs: String, _ rhs: String) -> Int {
        let a = parts(lhs)
        let b = parts(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        compare(lhs, rhs) > 0
    }

    private static func parts(_ raw: String) -> [Int] {
        var result: [Int] = []
        for chunk in raw.split(separator: ".") {
            let digits = chunk.prefix { $0.isNumber }
            result.append(Int(digits) ?? 0)
        }
        return result
    }
}
