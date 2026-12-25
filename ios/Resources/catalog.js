(() => {
  'use strict';
  if (window.__ctvCatalog || location.origin !== 'https://challenge.benesse.com.tw') return;

  const route = (anchor) => {
    if (!anchor || !anchor.hasAttribute('href')) return '';
    const value = anchor.getAttribute('href').trim();
    if (!value || value.startsWith('#')) return '';
    try {
      const u = new URL(value, location.href);
      if (u.origin !== location.origin || u.username || u.password) return '';
      return u.pathname + u.search;
    } catch (_) { return ''; }
  };
  const title = el => el && (el.textContent.trim() || el.querySelector('img')?.alt || '').replace(/\s+/g, ' ').trim().slice(0, 140);
  const pathMatch = (path, pattern) => Boolean(path) && pattern.test(path.split('?')[0]);
  const query = (css, root = document) => [...root.querySelectorAll(css)];
  const coverFor = (edition, month) => monthlyCovers[edition+'-'+month] || '';
  const annualCover = (edition, year) => coverFor(edition, year+'09');

  function imageUrl(raw) {
    if (!raw) return '';
    try {
      const url = new URL(raw, location.href);
      const official = url.hostname === location.hostname ||
        url.hostname === 'benesse-challenge-bucket.s3.ap-northeast-1.amazonaws.com';
      return official && url.protocol === 'https:' && !url.port && !url.username && !url.password &&
        /\.(jpg|jpeg|png|webp)$/i.test(url.pathname) ? url.href : '';
    } catch (_) { return ''; }
  }

  function thumb(element) {
    if (!element) return '';
    const tile = element.closest('.item-3,.item');
    const images = [
      ...query('img.default-img, picture img', element),
      ...query('img:not(.active-img)', element),
      ...(tile && tile !== element ? query('picture img', tile) : [])
    ];
    for (const img of new Set(images)) {
      // 官網 default placeholder（棕色圓）不是封面：跳過，寧可無圖顯示小圖示+大字
      const raw = (img.getAttribute('data-src') || img.currentSrc || img.getAttribute('src') || '').toLowerCase();
      if (img.classList.contains('default-img') || /default|placeholder|no[-_]?image|blank/.test(raw)) continue;
      const url = imageUrl(img.getAttribute('data-src')) ||
        imageUrl(img.currentSrc) || imageUrl(img.getAttribute('src'));
      if (url) return url;
    }
    return '';
  }

  function links(css, pattern, action, root = document) {
    return query(css, root).flatMap(el => {
      const path = route(el);
      const name = title(el);
      return name && pathMatch(path, pattern) ? [{name, action, value: path, image:thumb(el)}] : [];
    });
  }
  function episode(el, pattern) {
    const name = title(el);
    const path = route(el);
    if (!name) return null;
    const image = thumb(el);
    if (pathMatch(path, pattern)) return {name, action:'play', value:path, image};
    const target = el.getAttribute('data-bs-target') || el.getAttribute('data-target') || '';
    if (target === '#loginModal') return {name, action:'login', image};
    if (target) return {name, action:'blocked', image};
    return null;
  }
  function unique(items) {
    const seen = new Map();
    for (const item of items.filter(Boolean)) {
      const saved = seen.get(item.name);
      if (!saved) seen.set(item.name, item);
      else if (saved.action !== 'play' && item.action === 'play') seen.set(item.name, {...item, image:item.image || saved.image});
      else if (!saved.image && item.image) seen.set(item.name, {...saved, image:item.image});
    }
    return [...seen.values()].slice(0, 240);
  }
  function learnItems() {
    const pattern = /^\/monthly_learn\/month\/[1-5]\/\d{6}\/[a-z_]+\/\d+$/;
    return unique(query('a.book-name').map(el => episode(el, pattern)));
  }
  function audioIssues() {
    const pattern = /^\/monthly_audiobook\/[1-5]\/\d{4}\/detail\/\d+(?:\/\d+)?$/;
    return query('a.book-name').filter(el => /\d{4}年\d{1,2}月號/.test(title(el))).map(el => {
      const card = el.closest('.item');
      const cover = thumb(el);
      const issue = episode(el, pattern);
      const names = card ? query('a.booklist', card).map(a => episode(a, pattern)).filter(Boolean) : [];
      const start = card ? query('a.btn-unit, a.more', card).map(a => episode(a, pattern)).filter(Boolean) : [];
      const first = [issue, ...start].find(x => x?.action === 'play') || issue || start[0];
      const children = unique([...(first ? [{...first, name:'從頭播放', image:cover || first.image}] : []),
        ...names.filter(x => !/版\s*\/\s*\d{4}年/.test(x.name))
          .map(item => ({...item, image:item.image || cover}))]);
      return {name:title(el), action:'children', image:cover, children};
    }).filter(row => row.children.length);
  }
  function changeYear(year) {
    const pick = document.querySelector('select#year');
    if (!pick || !query('option', pick).some(el => el.value === year)) return false;
    if (pick.value !== year) {
      document.querySelectorAll('.sidebar-item a').forEach(a => a.dataset.ctvPrevious = '1');
      pick.value = year;
      pick.dispatchEvent(new Event('change', {bubbles:true}));
    }
    return true;
  }
  function read(kind) {
    const path = location.pathname;
    const edition = path.match(/^\/monthly_(?:learn\/month|audiobook)\/([1-5])(?:\/|$)/)?.[1];
    switch (kind) {
      case 'learn-years': {
        const image = thumb(document.querySelector('.age-item.active'));
        return query('select#year option').filter(el => /^\d{4}$/.test(el.value))
          .sort((a,b) => Number(b.value)-Number(a.value))
          .map(el => ({name:el.value+' 年度',action:'year',value:el.value,
            image:annualCover(edition,el.value) || image}));
      }
      case 'learn-months':
        return links('.sidebar-item a:not([data-ctv-previous])', /^\/monthly_learn\/month\/[1-5]\/\d{6}$/, 'month')
          .map(item => ({...item, image:coverFor(edition,item.value.match(/\/(\d{6})(?:\?|$)/)?.[1]) || item.image}))
          .reverse();
      case 'learn-items': return learnItems();
      case 'audio-years':
        return unique(links('.sidebar-item a[href]', /^\/monthly_audiobook\/[1-5]\/\d{4}$/, 'issues'))
          .map(item => ({...item, image:annualCover(edition,item.value.match(/\/(\d{4})(?:\?|$)/)?.[1]) || item.image}));
      case 'audio-issues': return audioIssues().reverse();
      case 'plus': {
        const groups = unique(links('.sidebar-item a[href]', /^\/benesse_plus\/\d+$/, 'plus'));
        return /^\/benesse_plus\/?$/.test(path) && groups.length ? groups :
          unique(query('a.book-name').map(el => episode(el, /^\/benesse_plus\/detail\/\d+$/)));
      }
      case 'kids': {
        const groups = unique(links('.sidebar-item a[href]', /^\/kidscool_video\/\d+$/, 'kids'));
        return /^\/kidscool_video\/?$/.test(path) && groups.length ? groups :
          unique(query('a.book-name').map(el => episode(el, /^\/kidscool_video\/(?:\d+\/)?detail\/\d+(?:\/\d+)?$/)));
      }
      case 'weekly':
        return unique(query('.theme-box > a:first-of-type').map(el => episode(el, /^\/(?:weekly_theme|monthly_learn|kidscool_video|benesse_plus)\/[\w/-]+$/)));
      default: return [];
    }
  }

  function openLogin() {
    const trigger = query('[data-bs-target="#loginModal"],[data-target="#loginModal"]').find(el => el.offsetWidth && el.offsetHeight)
      || document.querySelector('[data-bs-target="#loginModal"],[data-target="#loginModal"]');
    if (trigger) { trigger.click(); return true; }
    return false;
  }

  function holdBetweenClips(root) {
    if (root.querySelector('.ctv-held-frame')) return;
    const still = document.createElement('canvas');
    still.className = 'ctv-held-frame';
    still.setAttribute('aria-hidden', 'true');
    still.width = 1;
    still.height = 1;
    root.appendChild(still);

    const css = document.createElement('style');
    css.textContent = '.ctv-held-frame{position:absolute;inset:0;width:100%;height:100%;z-index:25;background:#050b08;object-fit:contain;pointer-events:none;visibility:hidden} .ctv-changing .ctv-held-frame{visibility:visible} .ctv-changing .vjs-poster,.ctv-changing .vjs-big-play-button,.ctv-changing .bufferingHint,.ctv-changing .vjs-loading-spinner{visibility:hidden!important;pointer-events:none!important}';
    document.head.appendChild(css);

    let previousVideo = null;
    let sourceReady = false;
    let frameReady = false;
    let heldAt = Number.NEGATIVE_INFINITY;
    let generation = 0;
    let timer = 0;

    const forVideo = el => el instanceof HTMLVideoElement && root.contains(el);
    function capture(el) {
      if (!sourceReady || el.readyState < 2 || !el.videoWidth || !el.videoHeight || el.seeking) return;
      if (el.currentTime - heldAt < .24 && el.currentTime >= heldAt) return;
      const scale = Math.min(1, 720 / el.videoWidth, 480 / el.videoHeight);
      still.width = Math.max(1, Math.round(el.videoWidth * scale));
      still.height = Math.max(1, Math.round(el.videoHeight * scale));
      try {
        const drawing = still.getContext('2d', {alpha:false});
        drawing.drawImage(el, 0, 0, still.width, still.height);
        frameReady = true;
        heldAt = el.currentTime;
      } catch (_) {
        frameReady = false;
      }
    }
    function end(reason) {
      if (!timer) return;
      clearTimeout(timer);
      timer = 0;
      root.classList.remove('ctv-changing');
      console.debug('CTV_HANDOFF '+reason);
    }
    function begin() {
      if (!sourceReady || timer) return;
      sourceReady = false;
      heldAt = Number.NEGATIVE_INFINITY;
      root.classList.add('ctv-changing');
      const sequence = ++generation;
      timer = setTimeout(() => {
        if (generation === sequence) end('timeout');
      }, 5500);
      console.debug('CTV_HANDOFF '+(frameReady ? 'holding-frame' : 'holding-neutral'));
    }
    function nextFrame(el) {
      if (!timer) {
        if (el.videoWidth && el.readyState >= 2) sourceReady = true;
        return;
      }
      const sequence = generation;
      const done = () => {
        if (sequence !== generation || !timer || el.paused || el.ended || el.readyState < 2) return;
        end('next-frame');
        sourceReady = true;
        previousVideo = el;
        frameReady = false;
        still.width = 1;
        still.height = 1;
      };
      if (typeof el.requestVideoFrameCallback === 'function') {
        el.requestVideoFrameCallback(done);
      } else requestAnimationFrame(() => requestAnimationFrame(done));
    }
    root.addEventListener('timeupdate', event => {
      const el = event.target;
      if (!forVideo(el) || el.paused || el.seeking || el.readyState < 2 || !el.videoWidth) return;
      if (timer && el.currentTime > .08) { nextFrame(el); return; }
      if (timer || el.currentTime <= 0) return;
      if (previousVideo !== el) {
        heldAt = Number.NEGATIVE_INFINITY;
        frameReady = false;
        previousVideo = el;
      }
      sourceReady = true;
      if (Number.isFinite(el.duration) && el.duration - el.currentTime <= .85) capture(el);
    }, true);
    root.addEventListener('ended', event => {
      if (!forVideo(event.target)) return;
      if (sourceReady) capture(event.target);
      begin();
    }, true);
    for (const type of ['emptied','loadstart']) {
      root.addEventListener(type, event => { if (forVideo(event.target)) begin(); }, true);
    }
    root.addEventListener('playing', event => {
      if (forVideo(event.target)) nextFrame(event.target);
    }, true);
    root.addEventListener('error', event => {
      if (forVideo(event.target)) end('player-error');
    }, true);
  }

  function preferBestQuality(root) {
    let lastChoice = '';
    const pick = () => {
      try {
        const player = window.videojs?.getPlayer?.('okVideo') || window.videojs?.players?.okVideo;
        if (!player) return;
        const levels = player.qualityLevels?.();
        let choices = [];
        if (levels?.length) {
          for (let i=0; i<levels.length; i++) {
            const level=levels[i];
            const height=Number(level.height), width=Number(level.width) || 0;
            if (Number.isFinite(height) && height>0) choices.push({
              id:String(level.id || i), height, width, rate:Number(level.bitrate) || 0,
              on:() => level.enabled !== false, set:enabled => { level.enabled=enabled; }
            });
          }
        } else {
          const vhs=player.tech?.({IWillNotUseThisInPlugins:true})?.vhs;
          choices=(vhs?.representations?.() || []).filter(rep =>
            Number.isFinite(rep.height) && rep.height>0 && typeof rep.enabled === 'function'
          ).map(rep => ({id:String(rep.id),height:rep.height,width:Number(rep.width) || 0,
            rate:Number(rep.bandwidth) || 0,on:() => rep.enabled(),set:enabled => rep.enabled(enabled)}));
        }
        const available=choices.filter(choice => choice.on()).sort((a,b) =>
          b.height-a.height || b.width-a.width || b.rate-a.rate);
        if (!available.length) return;
        const best=available[0];
        const key=choices.map(x => x.id+':'+x.height).join(',')+'|'+best.height;
        if (key===lastChoice || available.length<2) return;
        lastChoice=key;
        for (const choice of available) {
          if (choice.height<best.height || choice.width<best.width) choice.set(false);
        }
        console.debug('CTV_QUALITY '+best.height+'p');
      } catch (_) {
        // Leave the official player in its normal mode if no quality API is exposed.
      }
    };
    const retry = () => { setTimeout(pick,120); setTimeout(pick,660); setTimeout(pick,1400); };
    root.addEventListener('loadstart', () => { lastChoice=''; retry(); }, true);
    root.addEventListener('loadedmetadata', retry, true);
    retry();
  }

  function startFilm() {
    const root=document.querySelector('.ctv-film');
    if (!root) return false;
    const start = () => {
      if (document.querySelector('.modal.show,dialog[open]')) return;
      if (location.pathname.startsWith('/monthly_learn/')) {
        const continuous=root.querySelector('#videoLoopState_0');
        if (continuous && !continuous.checked && !continuous.disabled) continuous.click();
      }
      const video=root.querySelector('video');
      if (video && (!video.paused || video.currentTime>0)) return;
      const play=root.querySelector('.vjs-big-play-button');
      if (play && play.getBoundingClientRect().width && getComputedStyle(play).visibility==='visible') play.click();
    };
    setTimeout(start,450);
    setTimeout(start,1250);
    return true;
  }

  function filmFrameReady() {
    const video = document.querySelector('.ctv-film video');
    return Boolean(video && video.readyState >= 2 && video.videoWidth > 0 && video.currentTime > 0.04);
  }

  function compactPlayer() {
    if (document.querySelector('.ctv-player-root')) return true;
    const video = document.querySelector('#okVideo');
    const root = document.querySelector('.storyMeFrame') || (video && (video.closest('.contentShell') || video.closest('.video-container') || video.parentElement));
    if (!root) return false;
    const story = root.matches('.storyMeFrame');
    const style = document.createElement('style');
    style.textContent = 'html.ctv-player body{background:#050b08!important} .ctv-player-ancestor > :not(.ctv-player-ancestor,.ctv-player-root,.modal,.modal-backdrop){visibility:hidden!important;pointer-events:none!important} .ctv-player-root{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;min-height:100vh!important;max-width:none!important;max-height:none!important;margin:0!important;background:#050b08!important;z-index:900!important;transform:none!important;overflow:auto!important} .ctv-player-root.ctv-film{padding:0!important;overflow:hidden!important} .ctv-player-root.ctv-film .video-js,.ctv-player-root.ctv-film video{position:absolute!important;inset:0!important;width:100%!important;height:100%!important;max-width:none!important;max-height:none!important;padding-top:0!important;aspect-ratio:auto!important} .ctv-player-root.ctv-film video{object-fit:contain!important} .ctv-player-root.ctv-film > button[onclick*="logPaneShell"],.ctv-player-root.ctv-film .vjs-control-bar,.ctv-player-root.ctv-film .vjs-volume-panel,.ctv-player-root.ctv-film .playModeOption{display:none!important}';
    document.head.appendChild(style);
    document.documentElement.classList.add('ctv-player');
    root.classList.add('ctv-player-root');
    if (!story) {
      root.classList.add('ctv-film');
      holdBetweenClips(root);
      preferBestQuality(root);
    }
    const remember = (item) => {
      for (let el = item.parentElement; el; el = el.parentElement) el.classList.add('ctv-player-ancestor');
    };
    remember(root);
    query('.modal').forEach(remember);
    return true;
  }
  window.__ctvCatalog = Object.freeze({read, changeYear, openLogin, compactPlayer, startFilm, filmFrameReady});
})();
