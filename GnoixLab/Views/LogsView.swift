//
//  LogsView.swift
//  GnoixLab
//

import SwiftUI
import PluginKit

struct LogsView: View {
    @EnvironmentObject private var logs: LogStore
    @State private var levelFilter = 0

    private var filtered: [LogLine] {
        switch levelFilter {
        case 1: return logs.lines.filter { $0.level == .warn }
        case 2: return logs.lines.filter { $0.level == .error }
        default: return logs.lines
        }
    }

    var body: some View {
        List {
            ForEach(filtered) { line in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(line.levelText)
                            .font(.caption2.bold())
                            .foregroundStyle(color(for: line.level))
                        Text(line.tag)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(line.date, style: .time)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(line.message).font(.footnote)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("日志")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("清空") { logs.clear() }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Picker("级别", selection: $levelFilter) {
                    Text("全部").tag(0)
                    Text("警告").tag(1)
                    Text("错误").tag(2)
                }
                .pickerStyle(.menu)
            }
        }
        .overlay {
            if filtered.isEmpty {
                Text("暂无日志（插件加载、源拉取都会写这里）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func color(for level: GnoixLogLevel) -> Color {
        switch level {
        case .info: return .secondary
        case .warn: return .orange
        case .error: return .red
        }
    }
}
