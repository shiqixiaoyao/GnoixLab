//
//  HostRouter.swift
//  GnoixLab
//
//  GnoixHostRouting 的宿主实现。
//  模块不能直接操作宿主导航 —— 它只能发出「我想搜索」这类意图，由宿主决定怎么响应。
//

import Foundation
import SwiftUI
import PluginKit

@MainActor
final class HostRouter: ObservableObject, GnoixHostRouting {
    static let shared = HostRouter()

    @Published var toast: String?
    @Published var lastIntent: String = "尚未收到模块请求"

    func requestSearch() {
        lastIntent = "requestSearch()"
        toast = "宿主收到「打开搜索」意图"
    }

    func requestHistory() {
        lastIntent = "requestHistory()"
        toast = "宿主收到「打开历史」意图"
    }

    func contentDidLoad(moduleID: String) {
        lastIntent = "contentDidLoad(\(moduleID))"
        LogStore.shared.append("模块 \(moduleID) 报告内容已加载", level: .info, tag: "router")
    }

    func requestSettings() {
        lastIntent = "requestSettings()"
        toast = "宿主收到「打开设置」意图"
    }
}
