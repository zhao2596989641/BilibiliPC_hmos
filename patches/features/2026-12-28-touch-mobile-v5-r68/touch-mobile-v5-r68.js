// ===== fix(touch-mobile v5.1, 2026-12-28 / r68): 精选页搜索框间距 + 卡片长按直接打开三点菜单 =====
// 1) 精选页（非 bpc-pad-home）：搜索框 right=92px —— 小窗按钮右侧距右边界 30px（wrapper padding 40 + right-mini margin-right -10），
//    小窗按钮宽 32px；左右间距相等 → 搜索框右侧 30+32+30=92px。首页仍 right=28px；搜索激活态保持居中（覆盖 v5 的 !important）。
// 2) 主页视频卡片长按 420ms：打开 `.video_card--more` 并派发 `.more_dropdown` 的 mouseenter（B 站 MoreDropdown isHover 模式），
//    直接弹出三点菜单（不是只显示三点）；长按释放后的首击被吞，避免误点菜单项；点卡片外收起菜单。
// 关闭：localStorage.__bpc_touch5_off='1'。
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

    var STYLE_ID = 'bpc-touch5-r68-style';
    function ensureStyle() {
      try {
        var old = document.getElementById(STYLE_ID);
        if (old && old.parentNode) { old.parentNode.removeChild(old); }
        var host = document.head || document.documentElement;
        if (!host) { return false; }
        var st = document.createElement('style');
        st.id = STYLE_ID;
        st.textContent =
          'html.bpc-pad-ui .header_search.search_active .header_search--input{right:calc(50% - 247px)!important}' +
          'html.bpc-pad-ui:not(.bpc-pad-home) .header_search:not(.search_active) .header_search--input{right:92px!important}';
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

    var lastTouchAt = 0;
    var press = null;
    var menuCard = null;
    var suppressClick = false;
    var suppressTimer = null;
    function fromTouch(e) {
      try {
        if (e && e.sourceCapabilities && e.sourceCapabilities.firesTouchEvents) { return true; }
      } catch (e0) {}
      return (Date.now() - lastTouchAt) < 800;
    }
    function cardOf(t) {
      try {
        if (!t || !t.closest) { return null; }
        if (t.closest('.video_card--more, .more_dropdown, button, [role="button"], input, textarea, select, .bili-watch-later')) { return null; }
        return t.closest('.app_home--video-item');
      } catch (e0) { return null; }
    }
    function fireHover(el, type) {
      try {
        if (!el) { return; }
        var ev = new MouseEvent(type, { bubbles: false, cancelable: false, view: window });
        ev.__bpcAllow = true;
        el.dispatchEvent(ev);
      } catch (e0) {}
    }
    function moreMenu(card) {
      try { return card ? (card.querySelector('.video_card--more .more_dropdown') || card.querySelector('.more_dropdown')) : null; } catch (e0) { return null; }
    }
    function openMenu(card) {
      try {
        if (!card) { return; }
        card.classList.add('bpc-longpress-hover');
        var wrap = card.querySelector('.bili-video-card__image--wrap') || card.querySelector('.bili-video-card__image');
        fireHover(wrap, 'mouseenter');
        var md = moreMenu(card);
        if (md) { fireHover(md, 'mouseenter'); menuCard = card; tlog('card longpress menu open'); }
        else { tlog('card longpress no menu'); }
      } catch (e0) {}
    }
    function closeMenu(card) {
      if (!card) { return; }
      try { fireHover(moreMenu(card), 'mouseleave'); } catch (e0) {}
      if (menuCard === card) { menuCard = null; }
    }
    function armClickSuppress() {
      suppressClick = true;
      if (suppressTimer !== null) { clearTimeout(suppressTimer); }
      suppressTimer = setTimeout(function () { suppressClick = false; suppressTimer = null; }, 900);
    }
    function clearClickSuppress() {
      suppressClick = false;
      if (suppressTimer !== null) { clearTimeout(suppressTimer); suppressTimer = null; }
    }
    function cancelPress() {
      if (press) {
        if (press.timer !== null) { clearTimeout(press.timer); press.timer = null; }
        press = null;
      }
    }
    try {
      window.addEventListener('pointerdown', function (e) {
        try {
          if (!e || (e.pointerType !== 'touch' && e.pointerType !== 'pen')) { return; }
          lastTouchAt = Date.now();
          // 新一次按下：上一次长按若没产生 click（如被浏览器吞掉），清掉抑制，保证菜单项可点。
          clearClickSuppress();
          if (menuCard && !(e.target && menuCard.contains && menuCard.contains(e.target))) {
            closeMenu(menuCard);
          }
          cancelPress();
          var card = cardOf(e.target);
          if (!card) { return; }
          var p = { id: e.pointerId, sx: e.clientX, sy: e.clientY, moved: 0, t0: Date.now(), card: card, timer: null, long: false };
          p.timer = setTimeout(function () {
            try {
              p.timer = null;
              if (press !== p || p.moved > 10) { return; }
              p.long = true;
              openMenu(p.card);
              armClickSuppress();
            } catch (e0) {}
          }, 420);
          press = p;
        } catch (e0) {}
      }, { capture: true, passive: true });
      window.addEventListener('pointermove', function (e) {
        try {
          if (!press || e.pointerId !== press.id) { return; }
          var dx = e.clientX - press.sx, dy = e.clientY - press.sy;
          var mv = Math.max(Math.abs(dx), Math.abs(dy));
          if (mv > press.moved) { press.moved = mv; }
          if (press.moved > 10 && press.timer !== null) { clearTimeout(press.timer); press.timer = null; }
          if (press.long && press.moved > 28) { closeMenu(press.card); press.long = false; }
        } catch (e0) {}
      }, { capture: true, passive: true });
      window.addEventListener('pointerup', function (e) {
        try {
          if (press && e.pointerId === press.id) { cancelPress(); }
        } catch (e0) {}
      }, { capture: true, passive: true });
      window.addEventListener('pointercancel', function (e) {
        try {
          if (press && e.pointerId === press.id) { cancelPress(); }
        } catch (e0) {}
      }, true);
      // 该监听必须先于 v5 的 onMainClick 执行：吞掉长按释放后的首个触摸 click（即使落点正好在刚弹出的菜单项上）。
      window.addEventListener('click', function (e) {
        try {
          if (!suppressClick || !fromTouch(e)) { return; }
          clearClickSuppress();
          if (e.cancelable) { e.preventDefault(); }
          e.stopImmediatePropagation();
          tlog('click suppressed after longpress (r68)');
        } catch (e0) {}
      }, { capture: true, passive: false });
    } catch (eAll) {}
    tlog('touch-mobile r68 fix ready');
  } catch (eAll0) {}
})();
