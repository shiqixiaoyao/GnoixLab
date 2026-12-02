//
//  HostServices.swift
//  GnoixLab
//
//  契约层里 `GnoixModuleContext` 只声明了「需要什么服务」，不提供实现。
//  这里就是宿主侧的最小实现：偏好、主题、存储、网络、日志。
//  插件拿到的只有这些抽象，摸不到 UserDefaults / FileManager 的全局状态。
//

import Foundation
import SwiftUI
import UIKit
import Network
import PluginKit

// MARK: - 沙盒路径

enum HostPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var caches: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// 插件安装根目录：Documents/Plugins/<manifest.id>/
    static var pluginsRoot: URL {
        documents.appendingPathComponent("Plugins", isDirectory: true)
    }

    /// 模块私有数据根目录（GnoixStorageProviding.dataDirectory 的父目录）
    static var modulesRoot: URL {
        documents.appendingPathComponent("Modules", isDirectory: true)
    }

    static func ensureDirs() {
        for url in [pluginsRoot, modulesRoot] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: []
        ) else { return 0 }

        var total: Int64 = 0
        for case let item as URL in enumerator {
            let values = try? item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}

// MARK: - 统一日志出口

struct LogLine: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    let level: GnoixLogLevel
    let tag: String
    let message: String

    var levelText: String {
        switch level {
        case .info: return "INFO"
        case .warn: return "WARN"
        case .error: return "ERROR"
        }
    }
}

@MainActor
final class LogStore: ObservableObject {
    static let shared = LogStore()

    @Published private(set) var lines: [LogLine] = []
    private let capacity = 600

    func append(_ message: String, level: GnoixLogLevel, tag: String) {
        lines.append(LogLine(date: Date(), level: level, tag: tag, message: message))
        if lines.count > capacity {
            lines.removeFirst(lines.count - capacity)
        }
    }

    func clear() {
        lines.removeAll()
    }
}

/// GnoixLogging 的实现：模块只能往这里写，写不到别的地方
final class HostLogger: GnoixLogging {
    private let prefix: String

    init(prefix: String) {
        self.prefix = prefix
    }

    func log(_ message: String, level: GnoixLogLevel, tag: String) {
        let fullTag = prefix.isEmpty ? tag : "\(prefix).\(tag)"
        print("[GnoixLab][\(fullTag)] \(message)")
        Task { @MainActor in
            LogStore.shared.append(message, level: level, tag: fullTag)
        }
    }
}

// MARK: - 偏好

final class HostPreferences: GnoixPreferencesProviding {
    private let defaults = UserDefaults.standard
    private let prefix: String

    init(prefix: String) {
        self.prefix = prefix
    }

    private func key(_ raw: String) -> String {
        "\(prefix).\(raw)"
    }

    func bool(forKey key: String) -> Bool { defaults.bool(forKey: self.key(key)) }
    func integer(forKey key: String) -> Int { defaults.integer(forKey: self.key(key)) }
    func string(forKey key: String) -> String? { defaults.string(forKey: self.key(key)) }
    func object(forKey key: String) -> Any? { defaults.object(forKey: self.key(key)) }
    func set(_ value: Any?, forKey key: String) { defaults.set(value, forKey: self.key(key)) }
    func removeObject(forKey key: String) { defaults.removeObject(forKey: self.key(key)) }
}

// MARK: - 主题

@MainActor
final class HostTheme: ObservableObject, GnoixThemeProviding {
    @Published var accent: Color = .indigo
    @Published var radius: CGFloat = 14

    var accentColor: Color { accent }
    var cardCornerRadius: CGFloat { radius }
    var isDarkMode: Bool {
        UITraitCollection.current.userInterfaceStyle == .dark
    }
}

// MARK: - 存储

final class HostStorage: GnoixStorageProviding {
    let dataDirectory: URL
    let cacheDirectory: URL

    init(moduleID: String) {
        let fm = FileManager.default
        dataDirectory = HostPaths.modulesRoot.appendingPathComponent(moduleID, isDirectory: true)
        cacheDirectory = HostPaths.caches
            .appendingPathComponent("Modules", isDirectory: true)
            .appendingPathComponent(moduleID, isDirectory: true)
        try? fm.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func currentUsageBytes() -> Int64 {
        HostPaths.size(of: dataDirectory) + HostPaths.size(of: cacheDirectory)
    }

    func clearCache() throws {
        let fm = FileManager.default
        try? fm.removeItem(at: cacheDirectory)
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }
}

// MARK: - 网络

@MainActor
final class HostNetwork: ObservableObject, GnoixNetworkMonitoring {
    @Published private(set) var isConnected = true
    @Published private(set) var isWiFi = false

    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let wifi = path.usesInterfaceType(.wifi)
            Task { @MainActor in
                self?.isConnected = connected
                self?.isWiFi = wifi
            }
        }
        monitor.start(queue: DispatchQueue(label: "gnoixlab.network"))
    }
}

// MARK: - 装配点

/// 宿主为每个模块构造上下文。模块 id 决定了它的数据目录与偏好命名空间。
@MainActor
final class HostEnvironment {
    static let shared = HostEnvironment()

    let preferences = HostPreferences(prefix: "gnoix")
    let theme = HostTheme()
    let network = HostNetwork()

    func context(for moduleID: String) -> GnoixModuleContext {
        GnoixModuleContext(
            moduleID: moduleID,
            preferences: preferences,
            theme: theme,
            storage: HostStorage(moduleID: moduleID),
            network: network,
            logger: HostLogger(prefix: moduleID)
        )
    }
}
