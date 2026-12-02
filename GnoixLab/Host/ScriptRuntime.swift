//
//  ScriptRuntime.swift
//  GnoixLab
//
//  脚本插件运行时：JavaScriptCore + 「声明式视图协议」。
//
//  为什么要这条通道：侧载环境下载来的 dylib 一定过不了代码签名，原生插件只能看报错。
//  脚本插件不涉及任何可执行页映射，是唯一能在免费自签包上真正跑起来的插件形态。
//
//  JS 侧契约（三个可选全局）：
//    plugin.manifest  -> { id, name, version, title, icon, order }
//    plugin.view(host) -> { subtitle, sections: [{ header, footer, rows: [...] }] }
//    plugin.action(id, host) -> { toast, reload }
//  行的 kind：info（标题+值）/ button（点击回调）/ note（说明）
//
//  ⚠️ 线程：JSContext 不是线程安全的，所有求值都在这条串行队列上做，
//  结果统一回主线程 —— 这也是为什么 host.* 可以在脚本里同步返回（它本来就跑在后台队列）。
//

import Foundation
import JavaScriptCore
import UIKit
import PluginKit

// MARK: - 视图协议模型

// 注意：`let id = UUID()` 这种「带初值的 let」不会进 Decodable 的合成 CodingKeys，
// 所以加 id 不影响 JS 侧的 JSON 结构；但没有它，ForEach 就只能靠 `\.offset`，
// 而 Swift 的 KeyPath 无法指向元组元素（编译期直接报错），所以必须给它一个真 id。
struct ScriptRowSpec: Decodable, Identifiable {
    let id = UUID()
    var kind: String?
    var title: String?
    var value: String?
    var detail: String?
    var action: String?
}

struct ScriptSectionSpec: Decodable, Identifiable {
    let id = UUID()
    var header: String?
    var footer: String?
    var rows: [ScriptRowSpec]?
}

struct ScriptViewSpec: Decodable {
    var subtitle: String?
    var sections: [ScriptSectionSpec]?
    var error: String?
}

struct ScriptActionResult: Decodable {
    var toast: String?
    var reload: Bool?
    var error: String?
}

struct ScriptMeta: Decodable {
    var id: String
    var name: String?
    var version: String?
    var title: String?
    var icon: String?
    var order: Int?
}

/// 渲染结果。
/// 不能用 `Result<ScriptViewSpec, String>` —— Result 的 Failure 必须符合 Error，
/// String 不符合。这里直接给一个语义更直白的枚举，调用方的 switch 写法不变。
enum ScriptRenderResult {
    case success(ScriptViewSpec)
    case failure(String)
}

/// 脚本侧日志出口（避免在 init 期让闭包捕获 self）
final class GnoixScriptLog: GnoixLogging {
    static let shared = GnoixScriptLog()
    private let inner = HostLogger(prefix: "script")

    func log(_ message: String, level: GnoixLogLevel, tag: String) {
        inner.log(message, level: level, tag: tag)
    }
}

// MARK: - 运行时

final class ScriptRuntime {
    let moduleID: String
    private(set) var meta: ScriptMeta?

    private let ctx: JSContext
    private let queue: DispatchQueue
    private let prefs: GnoixPreferencesProviding

    init?(directory: URL, moduleID: String, prefs: GnoixPreferencesProviding) {
        guard let context = JSContext() else { return nil }
        self.ctx = context
        self.moduleID = moduleID
        self.prefs = prefs
        self.queue = DispatchQueue(label: "gnoixlab.script.\(moduleID)", qos: .userInitiated)

        context.exceptionHandler = { _, exception in
            let text = exception?.toString() ?? "unknown"
            GnoixScriptLog.shared.log("JS 异常：\(text)", level: .error, tag: "runtime")
        }

        installBridge()

        let mainURL = directory.appendingPathComponent("main.js")
        guard let source = try? String(contentsOf: mainURL, encoding: .utf8) else { return nil }
        context.evaluateScript(source, withSourceURL: mainURL)

        guard let json = context.evaluateScript("__meta()")?.toString(),
              let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ScriptMeta.self, from: data),
              !decoded.id.isEmpty else {
            return nil
        }
        self.meta = decoded
    }

    // MARK: 宿主 API 桥

    private func installBridge() {
        let dispatcher: @convention(block) (String, String) -> String = { [weak self] name, arg in
            guard let self else { return "null" }
            return self.handle(name: name, arg: arg)
        }
        ctx.setObject(unsafeBitCast(dispatcher, to: AnyObject.self), forKeyedSubscript: "__hostCall" as NSString)
        ctx.evaluateScript(Self.prelude)
    }

    /// 唯一的宿主入口：一个函数，按名字分发。比给每个 API 单独 unsafeBitCast 安全得多。
    private func handle(name: String, arg: String) -> String {
        switch name {
        case "log":
            GnoixScriptLog.shared.log(arg, level: .info, tag: "js")
            return "null"

        case "pref":
            let args = Self.jsonArray(arg)
            guard let key = args.first as? String else { return "null" }
            if let stored = prefs.string(forKey: key) {
                return Self.jsonString(stored)
            }
            if args.count > 1, let fallback = args[1] as? String {
                return Self.jsonString(fallback)
            }
            return "null"

        case "setPref":
            let args = Self.jsonArray(arg)
            guard let key = args.first as? String else { return "null" }
            if args.count > 1 {
                prefs.set(args[1], forKey: key)
            } else {
                prefs.set(nil, forKey: key)
            }
            return "null"

        case "info":
            // 这里必须原样返回 JSON 对象文本：JS 侧是 JSON.parse(__hostCall(...))，
            // 若再套一层 jsonString 就会变成「字符串的 JSON」，host.info().appVersion 全是 undefined。
            return infoJSON()

        default:
            return "null"
        }
    }

    private func infoJSON() -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let payload: [String: String] = [
            "appVersion": "\(version) (\(build))",
            "system": "iOS \(UIDevice.current.systemVersion)",
            "model": UIDevice.current.model,
            "locale": Locale.current.identifier
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    // MARK: 求值

    func render(completion: @escaping (ScriptRenderResult) -> Void) {
        queue.async { [weak self] in
            // 先把结果算成确定类型，再一次性回主线程。
            // 别在嵌套闭包里写 completion(.failure(...))：外层闭包没有签名，
            // 内层拿不到上下文类型，编译器会报 "cannot infer contextual base"。
            let outcome: ScriptRenderResult

            if let self {
                let raw = self.ctx.evaluateScript("__render()")?.toString() ?? "null"
                if let data = raw.data(using: .utf8),
                   let spec = try? JSONDecoder().decode(ScriptViewSpec.self, from: data) {
                    if let scriptError = spec.error {
                        outcome = .failure("脚本抛错：\(scriptError)")
                    } else {
                        outcome = .success(spec)
                    }
                } else {
                    outcome = .failure("视图 JSON 解析失败或脚本没有返回 JSON\n原始返回：\(String(raw.prefix(200)))")
                }
            } else {
                outcome = .failure("运行时已释放")
            }

            DispatchQueue.main.async {
                completion(outcome)
            }
        }
    }

    func perform(actionID: String, completion: @escaping (ScriptActionResult?, String?) -> Void) {
        queue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion(nil, "运行时已释放") }
                return
            }
            let safe = actionID
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            let raw = self.ctx.evaluateScript("__action('\(safe)')")?.toString() ?? "null"
            let data = raw.data(using: .utf8) ?? Data("{}".utf8)
            let result = try? JSONDecoder().decode(ScriptActionResult.self, from: data)
            DispatchQueue.main.async {
                if let error = result?.error {
                    completion(nil, "脚本抛错：\(error)")
                } else {
                    completion(result, nil)
                }
            }
        }
    }

    // MARK: 工具

    private static func jsonArray(_ raw: String) -> [Any] {
        guard let data = raw.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data),
              let array = value as? [Any] else { return [] }
        return array
    }

    private static func jsonString(_ raw: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [raw], options: []),
              var text = String(data: data, encoding: .utf8) else { return "\"\"" }
        text.removeFirst()
        text.removeLast()
        return text
    }

    /// 注入到 JS 环境的前置代码：把散装 API 收敛到一个 host 对象
    private static let prelude: String = """
    var host = {
      log: function (m) { return __hostCall('log', String(m)); },
      pref: function (k, d) {
        var r = __hostCall('pref', JSON.stringify([String(k), (d === undefined ? null : String(d))]));
        try { return JSON.parse(r); } catch (e) { return d; }
      },
      setPref: function (k, v) {
        return __hostCall('setPref', JSON.stringify([String(k), (v === undefined ? null : String(v))]));
      },
      info: function () { try { return JSON.parse(__hostCall('info', '')); } catch (e) { return {}; } }
    };

    function __meta() {
      try { return JSON.stringify(plugin.manifest); }
      catch (e) { return JSON.stringify({ id: '', error: String(e) }); }
    }

    function __render() {
      try { return JSON.stringify(plugin.view(host)); }
      catch (e) { return JSON.stringify({ error: String(e) }); }
    }

    function __action(id) {
      try { return JSON.stringify(plugin.action ? plugin.action(id, host) : {}); }
      catch (e) { return JSON.stringify({ error: String(e) }); }
    }
    """
}
