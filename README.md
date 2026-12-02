# GnoixLab

把 [oilycn/Gnoix](https://github.com/oilycn/Gnoix) 开源的 **PluginKit 契约层**，配上**插件宿主 + 仓库源**功能，做成一个能装在自己手机上的最小 App，用来学这套插件体系怎么运转。

原仓库只开源了契约（协议、manifest 结构、模块注册表），宿主主工程和仓库源协议都没开放。这里的宿主外壳是照着契约重写的，**契约层 9 个文件原样 vendor**，一行没改。

```
PluginKit.framework      ← 契约层（动态 framework，宿主与插件共享同一份单例）
   ↑                 ↑
GnoixLab.app    SamplePlugin.framework
（宿主外壳）      （示例原生插件，运行时从沙盒 dlopen）
```

## 下载安装

未签名 IPA 由 GitHub Actions 产出，挂在 Release 上：

```
https://github.com/shiqixiaoyao/GnoixLab/releases/latest
```

自己签：SideStore / AltStore / Sideloadly 都可以，免费证书 7 天有效。装完第一次启动会写 `Documents/launch.phase.txt`，起不来时先看这个文件（「文件」App → 我的 iPhone → GnoixLab）。

## 装上先看什么（学习路径）

1. **「模块」页** —— 列表来自 `ModuleRegistry.sortedModules`。内置的「宿主自检」显示注册表快照：内置模块、原生插件、脚本插件最终都落在同一张表里，装配层不区分来源。
2. **「插件」页** —— 两个已装插件。「示例原生插件」的加载结果里能看到 `dlopen` 的原始报错（侧载必失败，正常）；「你好脚本」是 1.0.0，能正常进「模块」页渲染。
3. **「仓库源」页** —— 默认已订阅本仓库的 `demo-repo/index.json`。点「你好脚本」的**更新**，1.0.0 → 1.1.0，回「插件」页对比 `loadNote` 变化。`demo_native` 故意缺二进制，装了必失败，正好对照报错。
4. **「日志」页** —— 每次加载、拉源、报错都在这，按级别过滤。
5. **「说明」页** —— 协议、加载七步、限制，装到手机上也能对着读。

## 为什么要编成动态 framework

如果契约层被静态分别编进宿主和插件，两边各有一份 `ModuleRegistry.shared`。插件 `register()` 注册进自己那份，宿主查自己那份 —— 永远是空的。这也是上游 `BUILD_LIBRARY_FOR_DISTRIBUTION = YES`（稳定 ABI）的意义所在。

## 五个页面

| Tab | 看什么 |
|---|---|
| 模块 | `ModuleRegistry.sortedModules` 装配出来的列表，内置模块 / 原生插件 / 脚本插件混在一起；点进去能看到生命周期回调 |
| 插件 | 已安装插件：manifest 全字段、`entryClass`、`binaryPath`、加载结果（含 `dlerror()` 原文）、启用 / 重载 / 卸载 |
| 仓库源 | 多源订阅、拉索引、版本比对、安装 / 更新、本地 JSON 包导入 |
| 日志 | `GnoixLogging` 的统一出口，带 level / tag |
| 说明 | 把协议、加载七步、限制直接写在 App 里，装到手机上也能对着读 |

## 双运行时

**原生插件**（`.framework` / `.dylib`）

```
manifest.json → apiVersion 校验 → 定位二进制
→ dlopen(RTLD_NOW) → NSClassFromString(entryClass)
→ GnoixPluginEntryPoint.register() → 回查注册表
```

**iOS 现实**：非越狱设备只允许加载有合法签名的可执行映像。你自己签名装的 App，沙盒里下载来的 dylib 没有 Apple 认可的签名，`dlopen` 必定失败：

```
dlopen 失败（X.framework/X）：code signature invalid
```

这不是 bug，是平台限制（TrollStore 存在的理由之一）。App 会把这行原文显示出来，失败原因本身就是教材。唯一能成功的是随宿主同一证书签出的插件 —— 内置的 `SamplePlugin.framework` 就是，它被复制到 `Documents/Plugins/` 后再 `dlopen`，走的是完全相同的一条代码路径。

**脚本插件**（`main.js`，JavaScriptCore）

侧载环境下 100% 能跑，用来演示完整的「安装 → 注册 → 渲染 → 事件」链路：

```js
var plugin = {
  manifest: { id, name, version, title, icon, order },
  view: function (host) {
    return { subtitle, sections: [{ header, footer, rows: [
      { kind: "info",   title: "键", value: "值" },
      { kind: "button", id: "do", title: "点我", detail: "说明" },
      { kind: "note",   title: "纯文本" }
    ]}]};
  },
  action: function (id, host) { return { toast: "提示", reload: true }; }
};
```

`host` 只有四个方法：`log` / `pref` / `setPref` / `info`。宿主没暴露的能力，脚本就拿不到 —— 这也是一层安全边界。

## 仓库源协议

`index.json` →

```json
{
  "name": "我的源", "apiVersion": 1, "updatedAt": "2026-12-02",
  "plugins": [{
    "id": "hello_js", "name": "你好脚本", "version": "1.1.0",
    "apiVersion": 1, "kind": "script", "title": "你好脚本",
    "icon": "hand.wave", "order": 100,
    "author": "you", "details": "说明",
    "package": "packages/hello.js"
  }]
}
```

`package` 两种形态：`*.js` 单文件脚本包（内容就是 `main.js`）、`*.json` 多文件包 `{ format, manifest, files: {路径: 文本} }`。

App 内置的默认源指向本仓库的 `demo-repo/index.json`，装完直接能用：

- `hello_js` 1.1.0 —— 随 App 种入的是 1.0.0，正好演示「可更新」
- `sysinfo_js` 1.0.0 —— 只读展示宿主信息
- `demo_native` 1.0.0 —— 故意不带二进制，安装后加载必失败，正好当反面教材

## 自己出一个包

推到 GitHub 的 `main` 分支即触发 Actions（只跑出 IPA 的 `build` job）：XcodeGen 生成工程 → Xcode 16.x 编 Release → 打未签名 IPA → 挂到 Release。

模拟器冒烟（`smoke` job）只在手动触发时跑（`workflow_dispatch`），因为 push 时两个 job 会各编译一遍，编译错误完全一样，白等一轮。

```bash
# 本机（有 Mac 时）
brew install xcodegen && xcodegen generate && open GnoixLab.xcodeproj
```

### 已验证

2026-12-02，Actions 全绿。模拟器里实际启动并存活，`Documents/launch.phase.txt` 记录：

```
app.init → root.mounted → host.ready → builtin.registered
→ repos.ready → plugins.ready → boot.done.modules=3
```

`modules=3` = 内置「宿主自检」+ 原生插件 `SamplePlugin` + 脚本插件 `hello_js`。也就是说原生 `dlopen` 那条路径在模拟器上是真跑通的；到真机侧载环境才会被代码签名拦下 —— 这正好构成对照实验。

## 目录

```
PluginKit/            契约层（vendor 自 oilycn/Gnoix）
GnoixLab/
  App/                启动编排 + 启动打点
  Host/               宿主服务、原生加载器、JS 运行时、插件仓库、订阅源
  Modules/            内置模块、脚本模块适配器
  Views/              五个页面
SamplePlugin/         示例原生插件（独立 framework）
demo-repo/            演示仓库源
```

`Documents/` 通过「文件」App 可访问：`Plugins/<id>/`、`plugin-store.json`、`launch.phase.txt`。

## 已知限制

- 免费证书 7 天有效，到期重签即可
- 原生插件在侧载环境必定加载失败（见上），这是设计上的诚实呈现，不是缺陷
- 脚本插件没有网络与文件能力，宿主没暴露
- `GnoixModule.descriptor` 是 `static` 要求，而脚本插件的 id 只有运行期才知道，所以适配器用占位 descriptor、真实描述符放在注册表记录里 —— 契约与动态性之间的真实取舍，代码里标了注释
