//
//  RepoSourceService.swift
//  GnoixLab
//
//  仓库源（订阅源）管理：拉索引 → 比对版本 → 下载安装包。
//
//  协议（宿主自定义，Gnoix 官方源协议未开源）：
//    index.json  { name, apiVersion, updatedAt, plugins: [ ... ] }
//    plugins[]   { id, name, version, apiVersion, kind, title, icon, order,
//                  author, details, package }
//    package     相对 index.json 的路径或绝对 URL
//                · *.js   单文件脚本包（内容就是 main.js）
//                · *.json 多文件包 { format, manifest, files: {路径: 文本} }
//

import Foundation
import Combine
import PluginKit

@MainActor
final class RepoSourceService: ObservableObject {
    static let shared = RepoSourceService()

    /// 默认演示源：本仓库里的 demo-repo/index.json
    static let demoSourceURL = "https://raw.githubusercontent.com/shiqixiaoyao/GnoixLab/main/demo-repo/index.json"

    @Published private(set) var sources: [RepoSource] = []
    @Published private(set) var indexes: [String: RepoIndex] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var loadingIDs: Set<String> = []

    /// 加速前缀（国内拉 raw.githubusercontent.com 常常超时）
    @Published var accelPrefix: String {
        didSet { UserDefaults.standard.set(accelPrefix, forKey: Self.accelKey) }
    }

    private static let sourcesKey = "repo.sources.v1"
    private static let accelKey = "repo.accel.v1"

    init() {
        accelPrefix = UserDefaults.standard.string(forKey: Self.accelKey) ?? ""
    }

    // MARK: - 订阅管理

    func bootstrap() {
        loadSources()
        if sources.isEmpty {
            sources = [RepoSource(id: "demo", name: "GnoixLab 演示源", url: Self.demoSourceURL, enabled: true)]
            saveSources()
        }
        Task { await refreshAll() }
    }

    private func loadSources() {
        guard let data = UserDefaults.standard.data(forKey: Self.sourcesKey),
              let list = try? JSONDecoder().decode([RepoSource].self, from: data) else {
            sources = []
            return
        }
        sources = list
    }

    private func saveSources() {
        guard let data = try? JSONEncoder().encode(sources) else { return }
        UserDefaults.standard.set(data, forKey: Self.sourcesKey)
    }

    func addSource(name: String, urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = RepoSource(
            id: UUID().uuidString,
            name: title.isEmpty ? "未命名源" : title,
            url: trimmed,
            enabled: true
        )
        sources.append(source)
        saveSources()
        Task { await refresh(source) }
    }

    func removeSource(_ id: String) {
        sources.removeAll { $0.id == id }
        indexes.removeValue(forKey: id)
        errors.removeValue(forKey: id)
        saveSources()
    }

    func toggleSource(_ id: String) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[index].enabled.toggle()
        saveSources()
    }

    // MARK: - 拉取

    func refreshAll() async {
        for source in sources where source.enabled {
            await refresh(source)
        }
    }

    func refresh(_ source: RepoSource) async {
        guard let url = resolve(source.url) else {
            errors[source.id] = "URL 非法"
            return
        }
        loadingIDs.insert(source.id)
        errors[source.id] = nil
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.setValue("GnoixLab/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)

            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                errors[source.id] = "HTTP \(http.statusCode)"
                loadingIDs.remove(source.id)
                return
            }

            let index = try JSONDecoder().decode(RepoIndex.self, from: data)
            indexes[source.id] = index
            LogStore.shared.append("源「\(source.name)」拉取成功，\(index.plugins.count) 个插件",
                                   level: .info, tag: "repo")
        } catch {
            errors[source.id] = error.localizedDescription
            LogStore.shared.append("源「\(source.name)」拉取失败：\(error.localizedDescription)",
                                   level: .error, tag: "repo")
        }
        loadingIDs.remove(source.id)
    }

    // MARK: - 安装

    func install(_ entry: RepoPlugin, from source: RepoSource) async {
        guard let base = resolve(source.url) else { return }

        let target: URL?
        if entry.package.hasPrefix("http") {
            target = URL(string: entry.package)
        } else {
            target = base.deletingLastPathComponent().appendingPathComponent(entry.package)
        }
        guard let packageURL = target else {
            errors[source.id] = "包地址非法：\(entry.package)"
            return
        }

        loadingIDs.insert(source.id)
        defer { loadingIDs.remove(source.id) }

        do {
            var request = URLRequest(url: packageURL)
            request.timeoutInterval = 20
            let (data, _) = try await URLSession.shared.data(for: request)

            if packageURL.pathExtension.lowercased() == "js" {
                guard let code = String(data: data, encoding: .utf8) else {
                    errors[source.id] = "脚本包不是合法 UTF-8"
                    return
                }
                try PluginStore.shared.installScript(source: code, entry: entry, sourceID: source.id)
            } else {
                let package = try JSONDecoder().decode(RepoPackage.self, from: data)
                try PluginStore.shared.installPackage(package, sourceID: source.id)
            }

            PluginStore.shared.lastMessage = "已安装 \(entry.name) \(entry.version)"
            LogStore.shared.append("安装 \(entry.id)@\(entry.version) 成功", level: .info, tag: "repo")
        } catch {
            errors[source.id] = "安装失败：\(error.localizedDescription)"
            LogStore.shared.append("安装 \(entry.id) 失败：\(error.localizedDescription)", level: .error, tag: "repo")
        }
    }

    // MARK: - 查询

    func entries(for source: RepoSource) -> [RepoPlugin] {
        indexes[source.id]?.plugins ?? []
    }

    func state(for entry: RepoPlugin) -> RepoPluginState {
        guard let installed = PluginStore.shared.record(for: entry.id) else { return .notInstalled }
        if VersionCompare.isNewer(entry.version, than: installed.manifest.version) {
            return .upgradable(installedVersion: installed.manifest.version)
        }
        return .installed
    }

    private func resolve(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !accelPrefix.isEmpty, text.hasPrefix("http") {
            text = accelPrefix + text
        }
        return URL(string: text)
    }
}
