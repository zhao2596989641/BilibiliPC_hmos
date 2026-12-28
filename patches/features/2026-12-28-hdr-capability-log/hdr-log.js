// ===== feat(hdr v1, 2026-12-28 / r61): HDR 能力自检日志（诊断用，不改任何行为）=====
// 参考：B 站 player SDK 以 MediaSource.isTypeSupported + canPlayType 探测 HEVC/HDR10/DV 能力；
//       本脚本只打印 MSE 对若干 HEVC/HDR codec 串的探测结果 + video.canPlayType + UA，便于平板验证 HDR 时对照 hilog：
//       [hdr] mse HEVC_main=.. HEVC_main10=.. HEVC_HDR10=.. HEVC_DV=.. AV1_10bit=.. video.canPlayType=.. ua=..
(function () {
  try {
    var electron = require('electron');
    var ipc = electron && electron.ipcRenderer;
    function hlog(msg) {
      try { if (ipc && typeof ipc.send === 'function') { ipc.send('bpc/log', '[hdr] ' + String(msg)); } } catch (eL) {}
    }
    function probe() {
      try {
        var MS = window.MediaSource;
        var probes = [
          ['HEVC_main', 'video/mp4; codecs="hev1.1.6.L120.90"'],
          ['HEVC_main10', 'video/mp4; codecs="hev1.1.6.L153.B0"'],
          ['HEVC_HDR10', 'video/mp4; codecs="hev1.05.4.L150.90"'],
          ['HEVC_DV', 'video/mp4; codecs="dvhe.05.07"'],
          ['AV1_10bit', 'video/mp4; codecs="av01.0.08M.10"']
        ];
        var parts = [];
        for (var i = 0; i < probes.length; i++) {
          var ok = false;
          try {
            ok = !!(MS && typeof MS.isTypeSupported === 'function' && MS.isTypeSupported(probes[i][1]));
          } catch (e1) {}
          parts.push(probes[i][0] + '=' + (ok ? 1 : 0));
        }
        var can = 'na';
        try {
          var v = document.createElement('video');
          can = String(v.canPlayType('video/mp4; codecs="hev1.1.6.L120.90"'));
        } catch (e2) {}
        hlog('mse ' + parts.join(' ') + ' video.canPlayType(hev1)=' + JSON.stringify(can) +
          ' path=' + String((location && location.pathname) || '') +
          ' ua=' + String(navigator.userAgent || '').slice(0, 96));
      } catch (e0) {}
    }
    try {
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', function () { setTimeout(probe, 600); });
      } else {
        setTimeout(probe, 600);
      }
    } catch (eD) {
      setTimeout(probe, 1500);
    }
  } catch (eAll) {}
})();
