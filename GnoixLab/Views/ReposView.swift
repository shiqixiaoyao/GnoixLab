//
//  ReposView.swift
//  GnoixLab
//

import SwiftUI
import PluginKit

struct ReposView: View {
    @EnvironmentObject private var service: RepoSourceService

    @State private var showAdd = false
    @State private var newName = ""
    @State private var newURL = ""

    var body: some View {
        List {
            ForEach(service.sources) { source in
                sourceSection(source)
            }

            Section {
                TextField("加速前缀（可空），例如 https://ghproxy.example/", text: $service.accelPrefix)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote)
            } header: {
                Text("下载加速")
            } footer: {
                Text("国内直连 raw.githubusercontent.com 常常超时，这里填一个反代前缀，只影响仓库源请求。")
            }
        }
        .navigationTitle("仓库源")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    Task { await service.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            addSheet
        }
    }

    // MARK: - 单个源

    @ViewBuilder
    private func sourceSection(_ source: RepoSource) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(source.name).font(.headline)
                    Spacer()
                    if service.loadingIDs.contains(source.id) {
                        ProgressView()
                    }
                }
                Text(source.url)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let error = service.errors[source.id] {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            ForEach(service.entries(for: source)) { entry in
                entryRow(entry, source: source)
            }

            Button("移除该源", role: .destructive) {
                service.removeSource(source.id)
            }
            .font(.footnote)
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: RepoPlugin, source: RepoSource) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(entry.name).font(.subheadline.weight(.medium))
                Text("v\(entry.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(service.state(for: entry).label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let details = entry.details {
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button(buttonTitle(for: entry)) {
                    Task { await service.install(entry, from: source) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Text(entry.kind == "script" ? "JS 脚本包" : "原生插件包")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func buttonTitle(for entry: RepoPlugin) -> String {
        switch service.state(for: entry) {
        case .notInstalled: return "安装"
        case .installed: return "重装"
        case .upgradable: return "更新"
        }
    }

    // MARK: - 新增源

    private var addSheet: some View {
        NavigationStack {
            Form {
                TextField("名称", text: $newName)
                TextField("index.json 地址", text: $newURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }
            .navigationTitle("新增源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showAdd = false
                        newName = ""
                        newURL = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        service.addSource(name: newName, urlString: newURL)
                        showAdd = false
                        newName = ""
                        newURL = ""
                    }
                }
            }
        }
    }
}
