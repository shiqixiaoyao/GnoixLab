// hello.js —— 仓库源里的 1.1.0 版。
// 演示：脚本插件可以拿宿主注入的偏好做持久化，并通过 action 回传 toast / 要求重绘。

var renders = 0;

var plugin = {
  manifest: {
    id: 'hello_js',
    name: '你好脚本',
    version: '1.1.0',
    title: '你好脚本',
    icon: 'hand.wave',
    order: 100
  },

  view: function (host) {
    renders = renders + 1;
    var info = host.info();
    return {
      subtitle: '运行在 JavaScriptCore 里的插件，不涉及任何 dylib 签名问题',
      sections: [
        {
          header: '运行环境',
          rows: [
            { kind: 'info', title: 'App 版本', value: info.appVersion },
            { kind: 'info', title: '系统', value: info.system },
            { kind: 'info', title: '机型', value: info.model },
            { kind: 'info', title: '本次进程内渲染次数', value: String(renders) }
          ]
        },
        {
          header: '交互',
          footer: 'button 行会回调 plugin.action(id)，返回值里的 reload 决定要不要重绘',
          rows: [
            { kind: 'button', id: 'bump', title: '点我一下', detail: '计数 +1 并写进宿主偏好' },
            { kind: 'button', id: 'reset', title: '清零', detail: '把偏好重置为 0' }
          ]
        },
        {
          header: '宿主偏好（host.pref / host.setPref）',
          footer: '实际落在 UserDefaults，前缀 gnoix.hello_js.',
          rows: [
            { kind: 'info', title: 'hello.count', value: host.pref('count', '0') }
          ]
        }
      ]
    };
  },

  action: function (id, host) {
    if (id === 'bump') {
      var next = parseInt(host.pref('count', '0'), 10) + 1;
      host.setPref('count', String(next));
      host.log('count -> ' + next);
      return { toast: '计数 = ' + next, reload: true };
    }
    if (id === 'reset') {
      host.setPref('count', '0');
      return { toast: '已清零', reload: true };
    }
    return { toast: '未知动作：' + id };
  }
};
