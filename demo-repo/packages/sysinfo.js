// sysinfo.js —— 第二个示例脚本插件，演示 note 行与无副作用的只读视图。

var plugin = {
  manifest: {
    id: 'sysinfo_js',
    name: '环境观测',
    version: '1.0.0',
    title: '环境观测',
    icon: 'info.circle',
    order: 300
  },

  view: function (host) {
    var info = host.info();
    return {
      subtitle: '把宿主暴露的只读信息摊开看一眼',
      sections: [
        {
          header: '设备与系统',
          rows: [
            { kind: 'info', title: '机型', value: info.model },
            { kind: 'info', title: '系统版本', value: info.system },
            { kind: 'info', title: '区域', value: info.locale }
          ]
        },
        {
          header: '宿主',
          rows: [
            { kind: 'info', title: 'GnoixLab', value: info.appVersion },
            { kind: 'button', id: 'log', title: '往宿主日志写一条' }
          ]
        },
        {
          header: '说明',
          rows: [
            { kind: 'note', title: '这个插件没有 action 里的写操作，纯只读。' },
            { kind: 'note', title: '脚本拿不到文件系统、也发不了网络请求 —— 宿主没暴露，它就做不了。' }
          ]
        }
      ]
    };
  },

  action: function (id, host) {
    if (id === 'log') {
      host.log('来自 sysinfo_js 的一条日志');
      return { toast: '已写入宿主日志' };
    }
    return {};
  }
};
