//
//  PluginKitVersion.swift
//  PluginKit
//
//  契约版本与插件包约定。
//  插件 manifest.json 里的 apiVersion 必须等于这里，否则宿主直接拒绝加载 ——
//  这是「不把 ABI 炸弹留给用户」的唯一手段。
//

import Foundation

public enum GnoixPluginKitVersion {
    /// 当前契约版本。改任何 public 协议/结构体布局时必须 +1。
    public static let apiVersion = 1

    /// 插件目录/包扩展名
    public static let pluginExtension = "gnoixplugin"

    /// 插件清单文件名
    public static let manifestFileName = "manifest.json"
}
