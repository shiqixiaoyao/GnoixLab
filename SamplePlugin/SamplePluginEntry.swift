//
//  SamplePluginEntry.swift
//  SamplePlugin
//
//  这是一个「真正的第三方插件」：独立编译的 framework，与宿主是两个 Mach-O。
//  宿主通过 dlopen + NSClassFromString("SamplePluginEntry") 找到它。
//

import Foundation
import PluginKit

@objc(SamplePluginEntry)
@MainActor
public final class SamplePluginEntry: NSObject, GnoixPluginEntryPoint {
    public static func register() {
        ModuleRegistry.shared.register(
            RegisteredModule(
                descriptor: SampleModule.descriptor,
                capabilities: SampleModule.capabilities
            ) {
                SampleModule()
            }
        )
    }
}
