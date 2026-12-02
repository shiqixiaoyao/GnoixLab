//
//  PluginsView.swift
//  GnoixLab
//

import SwiftUI
import UniformTypeIdentifiers
import PluginKit

struct PluginsView: View {
    @EnvironmentObject private var store: PluginStore

    @State private var pendingDelete: InstalledPlugin?
    @State private var showImporter = false
    @State private var importError: String?

    var body: some View {
        List {
            if let message = store.lastMessage, !message.isEmpty {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(store.sorted) { item in
                Section {
                    header(item)
                    detail(item)
                    Toggle("启用", isOn: Binding(
                        get: { item.enabled },
                        set: { store.setEnabled(item.id, $0) }
                    ))
                    actions(item)
                }
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("从本地 JSON 包导入", systemImage: "square.and.arrow.down")
                }
                .alert("导入失败", isPresented: Binding(
                    get: { importError != nil },
                    set: { if !$0 { importError = nil } }
                )) {
                    Button("好") { importError = nil }
                } message: {
                    Text(importError ?? "")
                }
            } footer: {
                Text("也可以把插件目录直接拷进「文件」App → 我的 iPhone → GnoixLab → Plugins/，重启 App 生效。")
            }
        }
        .navigationTitle("插件")
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert("卸载插件", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("卸载", role: .destructive) {
                if let item = pendingDelete {
                    store.uninstall(item.id)
                }
                pendingDelete = nil
            }
        } message: {
            Text("将删除 \(pendingDelete?.manifest.name ?? "") 的插件目录，不可恢复。")
        }
    }

    // MARK: - 行

    @ViewBuilder
    private func header(_ item: InstalledPlugin) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind.symbol)
                .frame(width: 26)
                .foregroundStyle(item.loaded ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.manifest.name).font(.headline)
                Text("\(item.id) · v\(item.manifest.version) · \(item.kind.title)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(item.loaded ? "已加载" : "未加载")
                .font(.caption2)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((item.loaded ? Color.green : Color.orange).opacity(0.15))
                .clipShape(Capsule())
        }
    }

    @ViewBuilder
    private func detail(_ item: InstalledPlugin) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("加载结果").font(.caption).foregroundStyle(.secondary)
            Text(item.loadNote)
                .font(.footnote)
                .foregroundStyle(item.loaded ? Color.primary : Color.red)
        }

        LabeledContent("entryClass", value: item.manifest.entryClass.isEmpty ? "（脚本插件无入口类）" : item.manifest.entryClass)
            .font(.footnote)

        LabeledContent("binaryPath", value: item.manifest.binaryPath ?? "自动探测")
            .font(.footnote)

        LabeledContent("apiVersion", value: String(item.manifest.apiVersion))
            .font(.footnote)

        if let details = item.manifest.details {
            Text(details).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func actions(_ item: InstalledPlugin) -> some View {
        HStack {
            Button("重新加载") { store.reload(item.id) }
            Spacer()
            Button("卸载", role: .destructive) { pendingDelete = item }
        }
        .font(.footnote)
    }

    // MARK: - 导入

    private func handleImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let data = try Data(contentsOf: url)
            let package = try JSONDecoder().decode(RepoPackage.self, from: data)
            try store.installPackage(package, sourceID: nil)
            store.lastMessage = "已从本地导入 \(package.manifest.name)"
        } catch {
            importError = error.localizedDescription
        }
    }
}
