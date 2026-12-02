//
//  LaunchPhase.swift
//  GnoixLab
//
//  启动分步打点 + 连续崩溃计数。
//  自签包拿不到控制台，Documents 又通过 UIFileSharingEnabled 暴露给「文件」App，
//  所以「死在第几步」只能落盘取证。
//

import Foundation

enum LaunchPhase {
    static var fileURL: URL {
        HostPaths.documents.appendingPathComponent("launch.phase.txt")
    }

    private static let lock = NSLock()

    static func mark(_ phase: String) {
        lock.lock()
        defer { lock.unlock() }
        let line = "\(timestamp())  \(phase)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: fileURL)
        }
    }

    static func reset() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func read() -> String {
        (try? String(contentsOf: fileURL, encoding: .utf8)) ?? "（暂无记录）"
    }

    /// 连续崩溃计数：RootView 挂载成功即清零，所以只有「连崩两次」才会命中诊断页
    static var attempts: Int {
        get { UserDefaults.standard.integer(forKey: "launch.attempts") }
        set { UserDefaults.standard.set(newValue, forKey: "launch.attempts") }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }
}
