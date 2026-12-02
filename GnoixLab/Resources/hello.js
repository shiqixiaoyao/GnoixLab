// hello.js —— 随包种入的 1.0.0 版示例脚本插件。
// 仓库源里有同名插件的 1.1.0，用来演示「可更新」状态。

var plugin = {
  manifest: {
    id: 'hello_js',
    name: '你好脚本',
    version: '1.0.0',
    title: '你好脚本',
    icon: 'hand.wave',
    order: 100
  },

  view: function (host) {
    return {
      subtitle: '运行在 JavaScriptCore 里的插件，1.0.0 版',
      sections: [
        {
          header: '运行环境',
          rows: [
            { kind: 'info', title: 'App 版本', value: host.info().appVersion },
            { kind: 'info', title: '系统', value: host.info().system }
          ]
        },
        {
          header: '提示',
          footer: '去「仓库源」把它更新到 1.1.0 看看差异',
          rows: [
            { kind: 'note', title: '这个模块的视图是脚本返回 JSON、宿主用 SwiftUI 画出来的。' }
          ]
        }
      ]
    };
  },

  action: function (id, host) {
    return { toast: '1.0.0 版没有多余交互' };
  }
};
