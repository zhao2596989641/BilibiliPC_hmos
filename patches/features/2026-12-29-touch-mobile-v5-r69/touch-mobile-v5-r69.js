// ===== fix(touch-mobile v5.2, 2026-12-29 / r69): 平板四项反馈 =====
// 1) 主页卡片长按不再触发 hover 自动播放：v5/r68 已去掉对 .bili-video-card__image--wrap 的合成 mouseenter（该事件会启动
//    B 站 inline-player 的 hover 预览）；这里补 CSS，让长按态 .bpc-longpress-hover 仍显示「稍后再看」并隐藏统计遮罩。
// 2) PiP 返回全屏播放窗仍无视频/反暂停：leavepictureinpicture 时向主进程发 window/isVisible 带 "__bpcPipRecover" 标记；
//    主进程除补发 window/visibleChange {data:true} 外，还向 playerWindow 补发 window/playerWindowRecover。
//    原因：PiP 期间系统把主窗 hide → 主进程 syncSurfacesVisible 发 visibleChange {data:false} → B 站播放页 Sa() 把
//    store.isVisible 置 false、paused 置 true；返回后主窗 show 事件未触发同步（r68 日志），只补 visibleChange true
//    不会把 store.isVisible 恢复，Player_Play 处理器仍会执行 le.pause()（Ue.value=false 分支）。
// 关闭：localStorage.__bpc_touch5_off='1' 后重载。
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    function tlog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[touch5] ' + String(msg)); } } catch (e0) {}
    }
    var off = false;
    try { off = !!(window.localStorage && window.localStorage.getItem('__bpc_touch5_off') === '1'); } catch (e1) {}
    if (off) { return; }

    var STYLE_ID = 'bpc-touch5-r69-style';
    function ensureStyle() {
      try {
        if (document.getElementById(STYLE_ID)) { return true; }
        var host = document.head || document.documentElement;
        if (!host) { return false; }
        var st = document.createElement('style');
        st.id = STYLE_ID;
        st.textContent =
          'html.bpc-touch-input .app_home--video-item.bpc-longpress-hover .bili-watch-later{display:flex!important}' +
          'html.bpc-touch-input .app_home--video-item.bpc-longpress-hover .bili-video-card__mask{visibility:hidden!important;opacity:0!important}';
        host.appendChild(st);
        return true;
      } catch (e2) { return false; }
    }
    ensureStyle();
    try {
      document.addEventListener('DOMContentLoaded', ensureStyle);
      window.addEventListener('load', ensureStyle);
      setTimeout(ensureStyle, 300);
      setTimeout(ensureStyle, 1200);
      setTimeout(ensureStyle, 3000);
    } catch (e3) {}

    // 3) 播放器控制区保护：触控点点清晰度/倍速等按钮时若兼容 mouseenter 未到达（如 Chromium 未派发），click 兜底补发
    //    合成 mouseenter（带 __bpcAllow 绕过 v5 屏蔽）打开 B 站 hover 二级菜单；点播放器控制区外时给已展开的
    //    控制项补发 mouseleave 收起（v4 对视频区 pointerdown preventDefault，原生 mouseleave 可能不来）。
    var r69LastTouchAt = 0;
    try {
      window.addEventListener('pointerdown', function (e) {
        try {
          if (!e || (e.pointerType !== 'touch' && e.pointerType !== 'pen')) { return; }
          r69LastTouchAt = Date.now();
          var t = e.target;
          if (t && t.closest && t.closest('.bpx-player-control-wrap, .bpx-player-control-bottom, .bpx-player-control-top, .bpx-player-ctrl-btn, .bpx-player-ctrl-quality, .bpx-player-ctrl-playbackrate, .bpx-player-ctrl-subtitle, .bpx-player-ctrl-setting, .bpx-player-ctrl-volume, .bpx-player-ctrl-eplist, .bpx-player-ctrl-viewpoint')) { return; }
          var opened = document.querySelectorAll('.bpx-player-ctrl-quality.bpx-state-show, .bpx-player-ctrl-playbackrate.bpx-state-show, .bpx-player-ctrl-subtitle.bpx-state-show, .bpx-player-ctrl-setting.bpx-state-show, .bpx-player-ctrl-volume.bpx-state-show, .bpx-player-ctrl-eplist.bpx-state-show, .bpx-player-ctrl-viewpoint.bpx-state-show');
          for (var oi = 0; oi < opened.length; oi++) {
            try {
              var lv = new MouseEvent('mouseleave', { bubbles: false, cancelable: false, view: window });
              lv.__bpcAllow = true;
              opened[oi].dispatchEvent(lv);
            } catch (eOl) {}
          }
        } catch (ePd) {}
      }, true);
      window.addEventListener('click', function (e) {
        try {
          if (!e || !e.isTrusted) { return; }
          if ((Date.now() - r69LastTouchAt) > 800) { return; }
          var t = e.target;
          if (!t || !t.closest) { return; }
          if (t.closest('li')) { return; }
          var btn = t.closest('.bpx-player-ctrl-quality, .bpx-player-ctrl-playbackrate');
          if (!btn) { return; }
          var ev = new MouseEvent('mouseenter', { bubbles: false, cancelable: false, view: window });
          ev.__bpcAllow = true;
          btn.dispatchEvent(ev);
          tlog('ctrl click -> synth mouseenter');
        } catch (eCl) {}
      }, true);
    } catch (eCtrl) {}

    var locPath = '';
    try { locPath = String((location && location.pathname) || ''); } catch (e4) {}
    if (locPath.indexOf('player.html') >= 0) {
      function sendPipRecover(why) {
        try {
          if (ipc && typeof ipc.sendSync === 'function') {
            var r = ipc.sendSync('window/isVisible', '__bpcPipRecover');
            tlog('pip recover marker(' + why + ') vis=' + String(r));
          }
        } catch (e5) {}
      }
      try {
        document.addEventListener('leavepictureinpicture', function () {
          tlog('pip leave event -> marker');
          sendPipRecover('leave');
          setTimeout(function () { sendPipRecover('t150'); }, 150);
          setTimeout(function () { sendPipRecover('t450'); }, 450);
        }, true);
      } catch (e6) {}
    }
  } catch (eAll) {}
})();
