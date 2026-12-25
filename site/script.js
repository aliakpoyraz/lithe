/* Lithe site script: demos, copy buttons, language switch, docs helpers.
   No libraries. Timing comes from the CSS tokens on :root. */
(() => {
  'use strict';

  const root = document.documentElement;
  const isTR = (root.lang || '').toLowerCase().startsWith('tr');
  const T = isTR
    ? { copy: 'Kopyala', copied: 'Kopyalandı', manual: '⌘C’ye bas', status: 'Panoya kopyalandı', done: 'Bitti', stars: (n) => `${n} yıldız` }
    : { copy: 'Copy', copied: 'Copied', manual: 'Press ⌘C', status: 'Copied to the clipboard', done: 'Done', stars: (n) => (n === 1 ? '1 star' : `${n} stars`) };

  const motion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const tokens = getComputedStyle(root);
  const time = (name) => {
    const raw = tokens.getPropertyValue(name).trim();
    const n = parseFloat(raw);
    if (Number.isNaN(n)) return 0;
    return raw.endsWith('ms') ? n : n * 1000;
  };
  const BEAT = time('--t-beat');
  const MOVE = time('--t-move');
  const GLIDE = time('--t-glide');
  const FAST = time('--t-fast');
  const LID = time('--t-lid');
  const TICK = time('--t-tick');
  const PUSH = time('--t-push');
  const TOAST = time('--t-toast');

  /* ---------- Copy buttons ---------- */

  function legacyCopy(text) {
    const area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.className = 'sr-only';
    document.body.append(area);
    area.select();
    let ok = false;
    try { ok = document.execCommand('copy'); } catch { ok = false; }
    area.remove();
    return ok;
  }

  document.querySelectorAll('[data-copy], .code__copy').forEach((button) => {
    let timer = 0;
    const status = button.parentElement.querySelector('[role="status"]');
    button.addEventListener('click', async () => {
      const source = button.dataset.copy
        ?? button.closest('.code')?.querySelector('pre')?.textContent?.trim()
        ?? '';
      let ok = false;
      try {
        await navigator.clipboard.writeText(source);
        ok = true;
      } catch {
        ok = legacyCopy(source);
      }
      button.textContent = ok ? T.copied : T.manual;
      button.toggleAttribute('data-done', ok);
      if (status) status.textContent = ok ? T.status : '';
      clearTimeout(timer);
      timer = setTimeout(() => {
        button.textContent = T.copy;
        button.removeAttribute('data-done');
        if (status) status.textContent = '';
      }, TOAST);
    });
  });

  /* ---------- GitHub stars (public API, cached for an hour) ---------- */

  const starLinks = document.querySelectorAll('[data-gh-stars]');
  if (starLinks.length) {
    const repo = new URL(starLinks[0].href).pathname.replace(/^\/+|\/+$/g, '');
    const key = `lithe-stars:${repo}`;
    const HOUR = 60 * 60 * 1000;
    const compact = new Intl.NumberFormat(isTR ? 'tr' : 'en', { notation: 'compact', maximumFractionDigits: 1 });
    const show = (n) => {
      starLinks.forEach((link) => {
        const box = link.querySelector('.gh__stars');
        const count = link.querySelector('.gh__count');
        if (!box || !count) return;
        count.textContent = compact.format(n);
        box.hidden = false;
        link.setAttribute('aria-label', `GitHub, ${T.stars(n)}`);
      });
    };
    let cached = null;
    try { cached = JSON.parse(localStorage.getItem(key) || 'null'); } catch { cached = null; }
    const known = cached && typeof cached.n === 'number';
    if (known) show(cached.n);
    if (!known || Date.now() - cached.at > HOUR) {
      fetch(`https://api.github.com/repos/${repo}`, { headers: { Accept: 'application/vnd.github+json' } })
        .then((res) => (res.ok ? res.json() : null))
        .then((data) => {
          const n = data && data.stargazers_count;
          if (typeof n !== 'number') return;
          show(n);
          try { localStorage.setItem(key, JSON.stringify({ n, at: Date.now() })); } catch { /* storage unavailable */ }
        })
        .catch(() => { /* offline or rate limited: the logo stays on its own */ });
    }
  }

  /* ---------- Language switch: keep the anchor, remember the choice ---------- */

  document.querySelectorAll('.lang a[hreflang]').forEach((link) => {
    link.addEventListener('click', () => {
      try { localStorage.setItem('lithe-lang', link.hreflang); } catch { /* storage unavailable */ }
      if (location.hash) link.href = link.href.split('#')[0] + location.hash;
    });
  });

  /* ---------- Docs: table of contents ---------- */

  const toc = document.querySelector('.toc');
  if (toc) {
    const narrow = window.matchMedia('(max-width: 720px)');
    const sync = () => { toc.open = !narrow.matches; };
    sync();
    narrow.addEventListener('change', sync);
    toc.addEventListener('click', (event) => {
      if (narrow.matches && event.target.closest('a')) toc.open = false;
    });

    const links = new Map();
    toc.querySelectorAll('a[href^="#"]').forEach((a) => links.set(a.getAttribute('href').slice(1), a));
    const heads = [...document.querySelectorAll('.doc h2[id], .doc h3[id]')].filter((h) => links.has(h.id));
    let current = null;
    const spy = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        const link = links.get(entry.target.id);
        if (current) current.removeAttribute('aria-current');
        link.setAttribute('aria-current', 'true');
        current = link;
      }
    }, { rootMargin: '0px 0px -70% 0px' });
    heads.forEach((h) => spy.observe(h));
  }

  /* ---------- Demo engine ---------- */

  const stopped = () => new DOMException('stopped', 'AbortError');
  const wait = (ms, signal) => new Promise((resolve, reject) => {
    if (signal.aborted) { reject(stopped()); return; }
    const onAbort = () => { clearTimeout(id); reject(stopped()); };
    const id = setTimeout(() => { signal.removeEventListener('abort', onAbort); resolve(); }, ms);
    signal.addEventListener('abort', onAbort, { once: true });
  });
  const tween = (ms, draw, signal) => new Promise((resolve, reject) => {
    if (signal.aborted) { reject(stopped()); return; }
    const start = performance.now();
    let frame = 0;
    const onAbort = () => { cancelAnimationFrame(frame); reject(stopped()); };
    signal.addEventListener('abort', onAbort, { once: true });
    const step = (now) => {
      const k = Math.min(1, (now - start) / ms);
      draw(k);
      if (k < 1) frame = requestAnimationFrame(step);
      else { signal.removeEventListener('abort', onAbort); resolve(); }
    };
    frame = requestAnimationFrame(step);
  });
  const set = (el, states) => { Object.entries(states).forEach(([k, v]) => { el.dataset[k] = v; }); };

  const demos = new Map();
  function register(el, play, still) {
    demos.set(el, { play, still, ctrl: null, visible: false });
  }
  function run(el) {
    const d = demos.get(el);
    if (!d || d.ctrl || motion.matches || document.hidden || !d.visible) return;
    d.ctrl = new AbortController();
    d.play(d.ctrl.signal).catch((error) => { if (error.name !== 'AbortError') throw error; });
  }
  function halt(el) {
    const d = demos.get(el);
    if (!d || !d.ctrl) return;
    d.ctrl.abort();
    d.ctrl = null;
  }
  function restart(el) {
    const d = demos.get(el);
    if (!d) return;
    halt(el);
    if (motion.matches) d.still();
    else run(el);
  }

  /* ---------- Showcase controller (radio list beside a stage) ---------- */

  function showcase(stage, key, cycles, stills) {
    const group = document.querySelector(`[data-controls="${stage.id}"]`);
    if (!group) return;
    const radios = [...group.querySelectorAll('[role="radio"]')];
    const order = radios.map((r) => r.dataset.value);
    let auto = true;

    const mark = (value) => {
      radios.forEach((r) => {
        const on = r.dataset.value === value;
        r.setAttribute('aria-checked', String(on));
        r.tabIndex = on ? 0 : -1;
      });
      stage.dataset[key] = value;
    };

    async function play(signal) {
      for (;;) {
        await cycles[stage.dataset[key]](signal);
        if (auto) mark(order[(order.indexOf(stage.dataset[key]) + 1) % order.length]);
      }
    }
    const still = () => stills[stage.dataset[key]]();
    register(stage, play, still);

    const choose = (radio, focus) => {
      auto = false;
      mark(radio.dataset.value);
      if (focus) radio.focus();
      restart(stage);
    };
    group.addEventListener('click', (event) => {
      const radio = event.target.closest('[role="radio"]');
      if (radio) choose(radio, false);
    });
    group.addEventListener('keydown', (event) => {
      const i = radios.indexOf(document.activeElement);
      if (i < 0) return;
      const last = radios.length - 1;
      const next = { ArrowDown: i + 1, ArrowRight: i + 1, ArrowUp: i - 1, ArrowLeft: i - 1, Home: 0, End: last }[event.key];
      if (next === undefined) return;
      event.preventDefault();
      choose(radios[(next + radios.length) % radios.length], true);
    });
    mark(stage.dataset[key]);
  }

  /* ---------- HiDPI: magnifier ---------- */

  function paintLoupe(loupe) {
    const size = loupe.clientWidth;
    if (!size) return;
    const dpr = Math.min(3, window.devicePixelRatio || 1);
    const css = getComputedStyle(loupe);
    const ink = css.getPropertyValue('--c-ink').trim();
    const paper = css.getPropertyValue('--c-surface').trim();
    const gridColor = css.getPropertyValue('--c-line-2').trim();
    const family = css.getPropertyValue('--font-sans').trim();
    const full = Math.round(size * dpr);

    const draw = (g, px) => {
      g.fillStyle = paper;
      g.fillRect(0, 0, px, px);
      g.fillStyle = ink;
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.font = `600 ${Math.round(px * 0.46)}px ${family}`;
      g.fillText('Aa', px / 2, px * 0.53);
    };

    loupe.querySelectorAll('canvas').forEach((canvas) => {
      canvas.width = full;
      canvas.height = full;
      const ctx = canvas.getContext('2d');
      const q = canvas.dataset.q;
      if (q === 'sharp') { draw(ctx, full); return; }
      const low = Math.max(8, Math.round(size / (q === 'pixel' ? 4.8 : 3.2)));
      const off = document.createElement('canvas');
      off.width = low;
      off.height = low;
      draw(off.getContext('2d'), low);
      ctx.imageSmoothingEnabled = q !== 'pixel';
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(off, 0, 0, full, full);
      if (q === 'pixel') {
        ctx.strokeStyle = gridColor;
        ctx.globalAlpha = parseFloat(css.getPropertyValue('--pixel-grid-alpha')) || 0.6;
        ctx.lineWidth = 1;
        const step = full / low;
        ctx.beginPath();
        for (let i = 1; i < low; i += 1) {
          const p = Math.round(i * step) + 0.5;
          ctx.moveTo(p, 0); ctx.lineTo(p, full);
          ctx.moveTo(0, p); ctx.lineTo(full, p);
        }
        ctx.stroke();
        ctx.globalAlpha = 1;
      }
    });
  }

  function hidpiDemo(stage) {
    const loupe = stage.querySelector('.loupe');
    const wsCount = stage.querySelector('.count--ws .num');
    const toastN = stage.querySelector('.toast__n');
    const total = Number(wsCount?.textContent || 304);
    if (loupe) {
      paintLoupe(loupe);
      new ResizeObserver(() => paintLoupe(loupe)).observe(loupe);
    }

    async function confirm(signal) {
      toastN.textContent = '15';
      stage.dataset.toast = 'on';
      for (let n = 14; n >= 12; n -= 1) {
        await wait(TICK, signal);
        toastN.textContent = String(n);
      }
      await wait(TICK, signal);
      stage.dataset.toast = 'press';
      await wait(FAST * 1.5, signal);
      stage.dataset.toast = 'off';
    }

    const base = { toast: 'off', press: 'off' };
    const cycles = {
      async lid(signal) {
        set(stage, { ...base, lid: 'open', q: 'sharp', read: '1', count: '0', virt: 'off' });
        wsCount.textContent = String(total);
        await wait(BEAT * 1.6, signal);
        stage.dataset.lid = 'closed';
        await wait(LID, signal);
        set(stage, { q: 'pixel', read: '2', count: '1' });
        await wait(BEAT * 1.8, signal);
        wsCount.textContent = '0';
        stage.dataset.count = '2';
        await tween(BEAT * 0.9, (k) => { wsCount.textContent = String(Math.round(total * k)); }, signal);
        await wait(BEAT * 0.8, signal);
        set(stage, { q: 'sharp', read: '1' });
        await wait(BEAT * 0.6, signal);
        await confirm(signal);
        await wait(BEAT * 1.4, signal);
        stage.dataset.lid = 'open';
        await wait(LID * 0.6, signal);
      },
      async virtual(signal) {
        set(stage, { ...base, lid: 'open', q: 'soft', read: '3', count: '0', virt: 'off' });
        await wait(BEAT * 1.8, signal);
        stage.dataset.virt = 'big';
        await wait(BEAT * 1.6, signal);
        stage.dataset.virt = 'fit';
        await wait(GLIDE * 0.7, signal);
        set(stage, { q: 'sharp', read: '4' });
        await wait(BEAT * 0.8, signal);
        await confirm(signal);
        await wait(BEAT * 1.2, signal);
        stage.dataset.virt = 'off';
        await wait(BEAT, signal);
      },
      async labels(signal) {
        set(stage, { ...base, lid: 'open', q: 'soft', read: '5', count: '0', virt: 'off', sel: '2' });
        await wait(BEAT * 2.2, signal);
        stage.dataset.press = 'on';
        await wait(FAST * 1.5, signal);
        set(stage, { press: 'off', sel: '1', q: 'sharp', read: '6' });
        await wait(BEAT * 3.2, signal);
      },
    };
    const stills = {
      lid: () => { set(stage, { ...base, lid: 'closed', q: 'sharp', read: '1', count: '2', virt: 'off' }); wsCount.textContent = String(total); },
      virtual: () => set(stage, { ...base, lid: 'open', q: 'sharp', read: '4', count: '0', virt: 'fit' }),
      labels: () => set(stage, { ...base, lid: 'open', q: 'sharp', read: '6', count: '0', virt: 'off', sel: '1' }),
    };
    showcase(stage, 'tab', cycles, stills);
  }

  /* ---------- Dock ---------- */

  function dockDemo(stage) {
    const rig = stage.querySelector('.rig');
    const pointer = stage.querySelector('.pointer');
    const mon = stage.querySelector('.mon .scr');
    const lap = stage.querySelector('.lap .scr');
    let last = 'start';

    const point = (el, fx, fy, dy = 0) => {
      const r = rig.getBoundingClientRect();
      const b = el.getBoundingClientRect();
      return [b.left - r.left + b.width * fx, b.top - r.top + b.height * fy + dy];
    };
    const spots = {
      start: () => point(mon, 0.64, 0.34),
      lap: () => point(lap, 0.56, 0.42),
      edge: () => point(lap, 0.6, 1, -2),
      far: () => point(mon, 0.1, 1, -2),
    };
    const go = (name, instant = false) => {
      last = name;
      const [x, y] = spots[name]();
      if (instant) pointer.classList.add('is-instant');
      pointer.style.setProperty('--px', `${x.toFixed(1)}px`);
      pointer.style.setProperty('--py', `${y.toFixed(1)}px`);
      if (instant) {
        void pointer.offsetWidth;
        pointer.classList.remove('is-instant');
      }
    };
    go('start', true);
    new ResizeObserver(() => go(last, true)).observe(rig);

    async function push(signal) {
      stage.dataset.push = 'on';
      await wait(PUSH * 2, signal);
      stage.dataset.push = 'off';
      await wait(FAST, signal);
    }
    async function approach(signal) {
      set(stage, { dock: 'monitor', band: 'off', push: 'off' });
      if (last !== 'start') { go('start'); await wait(MOVE, signal); }
      await wait(BEAT * 0.8, signal);
      go('lap');
      await wait(MOVE, signal);
      go('edge');
      await wait(MOVE, signal);
    }
    async function home(signal) {
      go('start');
      await wait(MOVE + BEAT * 0.6, signal);
    }

    const cycles = {
      async off(signal) {
        await approach(signal);
        await push(signal);
        stage.dataset.dock = 'laptop';
        await wait(BEAT * 1.4, signal);
        go('far');
        await wait(MOVE * 1.3, signal);
        await push(signal);
        stage.dataset.dock = 'monitor';
        await wait(BEAT * 1.2, signal);
        await home(signal);
      },
      async main(signal) {
        await approach(signal);
        stage.dataset.band = 'on';
        await push(signal);
        await push(signal);
        await wait(BEAT * 0.8, signal);
        stage.dataset.band = 'off';
        await wait(BEAT * 0.4, signal);
        await home(signal);
      },
      async edge(signal) {
        await approach(signal);
        stage.dataset.dock = 'laptop';
        await wait(BEAT * 1.4, signal);
        go('far');
        await wait(MOVE * 1.3, signal);
        stage.dataset.dock = 'monitor';
        await wait(BEAT * 1.2, signal);
        await home(signal);
      },
    };
    const still = (dock, band) => () => { set(stage, { dock, band, push: 'off' }); go('edge', true); };
    const stills = { off: still('laptop', 'off'), main: still('monitor', 'on'), edge: still('laptop', 'off') };
    showcase(stage, 'mode', cycles, stills);
  }

  /* ---------- Tile demos ---------- */

  function briDemo(stage) {
    const path = [['zero', 0], ['floor', 1.4], ['mid', 0.4], ['full', 0], ['xdr', 1.6], ['mid', 0.8]];
    register(stage, async (signal) => {
      stage.dataset.level = 'mid';
      await wait(BEAT * 1.2, signal);
      for (;;) {
        for (const [level, hold] of path) {
          stage.dataset.level = level;
          await wait(GLIDE + BEAT * hold, signal);
        }
      }
    }, () => { stage.dataset.level = 'xdr'; });
  }

  function micDemo(stage) {
    register(stage, async (signal) => {
      stage.dataset.step = '0';
      await wait(BEAT * 1.6, signal);
      for (;;) {
        stage.dataset.step = '1';
        await wait(BEAT * 1.3, signal);
        stage.dataset.step = '2';
        await wait(BEAT * 1.7, signal);
        stage.dataset.step = '3';
        await wait(BEAT * 2.8, signal);
        stage.dataset.step = '0';
        await wait(BEAT * 1.6, signal);
      }
    }, () => { stage.dataset.step = '3'; });
  }

  function muteDemo(stage) {
    const press = async (signal) => {
      stage.dataset.press = 'on';
      await wait(FAST * 1.6, signal);
      stage.dataset.press = 'off';
    };
    register(stage, async (signal) => {
      set(stage, { muted: 'off', press: 'off' });
      await wait(BEAT * 1.6, signal);
      for (;;) {
        await press(signal);
        stage.dataset.muted = 'on';
        await wait(BEAT * 2.6, signal);
        await press(signal);
        stage.dataset.muted = 'off';
        await wait(BEAT * 2.2, signal);
      }
    }, () => set(stage, { muted: 'on', press: 'off' }));
  }

  function lidDemo(stage) {
    const battery = stage.querySelector('[data-out="battery"]');
    const exported = stage.querySelector('[data-out="export"]');
    const fill = stage.querySelector('.prog__fill');
    const show = (b, p) => {
      battery.textContent = `${Math.round(b)}%`;
      exported.textContent = p >= 1 ? T.done : `${Math.round(p * 100)}%`;
      fill.style.setProperty('--p', p.toFixed(3));
    };
    register(stage, async (signal) => {
      stage.dataset.lid = 'open';
      show(64, 0.18);
      await wait(BEAT * 1.4, signal);
      for (;;) {
        stage.dataset.lid = 'closed';
        await wait(LID, signal);
        await tween(BEAT * 4.2, (k) => show(64 - 7 * k, 0.18 + 0.82 * k), signal);
        await wait(BEAT * 2.2, signal);
        stage.dataset.lid = 'open';
        await wait(LID + BEAT * 0.4, signal);
        stage.dataset.fade = 'on';
        await wait(FAST * 2, signal);
        show(64, 0.18);
        stage.dataset.fade = 'off';
        await wait(BEAT * 1.2, signal);
      }
    }, () => { set(stage, { lid: 'closed', fade: 'off' }); show(57, 1); });
  }

  /* ---------- Hero tour: the panel, one feature at a time ---------- */

  function tourDemo(stage) {
    const pointer = stage.querySelector('.pointer');
    const glyph = stage.querySelector('.tour__glyph');
    const knob = stage.querySelector('.ps--bri .ps__knob');
    const bri = stage.querySelector('[data-out="bri"]');
    const query = stage.querySelector('[data-out="query"]');
    const placeholder = query.textContent;
    const typed = query.dataset.typed || '';
    const targets = [...stage.querySelectorAll('[data-k]')];
    const LEVEL = { floor: -40, mid: 62, xdr: 150 };
    const num = (name) => parseFloat(tokens.getPropertyValue(name));
    const P = { floor: num('--pb-floor'), zero: num('--pb-zero'), full: num('--pb-full'), xdr: num('--pb-xdr') };
    const G = { floor: num('--glow-floor'), mid: num('--glow-mid'), xdr: num('--glow-xdr') };
    const lerp = (a, b, k) => a + (b - a) * k;
    let value = LEVEL.mid;
    const deck = stage.querySelector('.deck');
    const pad = stage.querySelector('.tpad');
    const volRow = stage.querySelector('[data-vol]');
    const out = (name) => stage.querySelector(`[data-out="${name}"]`);
    const START = { volume: 44, keys: 10, second: 80 };
    const LENGTH = 240;

    const target = (f) => targets.find((el) => el.dataset.k === f);
    const aim = (el) => el.querySelector('[data-aim]') || el;
    const point = (el, instant = false) => {
      const box = stage.getBoundingClientRect();
      const r = el.getBoundingClientRect();
      if (!box.width || !r.width) return;
      if (instant) pointer.classList.add('is-instant');
      pointer.style.setProperty('--px', `${(r.left - box.left + r.width / 2).toFixed(1)}px`);
      pointer.style.setProperty('--py', `${(r.top - box.top + r.height / 2).toFixed(1)}px`);
      if (instant) {
        void pointer.offsetWidth;
        pointer.classList.remove('is-instant');
      }
    };
    // One brightness value drives the knob, the read-out and the wallpaper,
    // frame by frame, so the pointer can stay on the knob while it drags.
    const posFor = (v) => {
      if (v < 0) return lerp(P.zero, P.floor, v / LEVEL.floor);
      if (v <= 100) return lerp(P.zero, P.full, v / 100);
      return lerp(P.full, P.xdr, (v - 100) / (LEVEL.xdr - 100));
    };
    const glowFor = (v) => (v < LEVEL.mid
      ? lerp(G.mid, G.floor, (LEVEL.mid - v) / (LEVEL.mid - LEVEL.floor))
      : lerp(G.mid, G.xdr, (v - LEVEL.mid) / (LEVEL.xdr - LEVEL.mid)));
    const paint = (v) => {
      value = v;
      stage.style.setProperty('--pb', posFor(v).toFixed(4));
      stage.style.setProperty('--glow', glowFor(v).toFixed(3));
      stage.dataset.bri = v < 0 ? 'floor' : v > 100 ? 'xdr' : 'mid';
      const n = Math.round(v);
      bri.textContent = n < 0 ? `−${-n}` : String(n);
    };
    const ease = (k) => (k < 0.5 ? 4 * k * k * k : 1 - ((-2 * k + 2) ** 3) / 2);
    const glide = async (to, signal) => {
      const from = value;
      await tween(GLIDE, (k) => { paint(lerp(from, to, ease(k))); point(knob, true); }, signal);
    };

    /* The edges of the trackpad. `inset` keeps the finger inside the strip. */
    const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
    const inset = 0.09;
    const far = 0.16;
    const place = {
      top: (k) => [k, inset],
      bottom: (k) => [k, 1 - inset],
      left: (k) => [inset * 0.66, 1 - k],
      right: (k) => [1 - inset * 0.66, 1 - k],
    };
    const change = {
      top: (v) => { paint(v); out('e-top').textContent = String(Math.round(v)); return v / 100; },
      left: (v) => {
        stage.style.setProperty('--pb-vol', (v / 100).toFixed(4));
        out('vol').textContent = String(Math.round(v));
        out('e-left').textContent = String(Math.round(v));
        return v / 100;
      },
      right: (v) => {
        deck.style.setProperty('--kb', (v / 100).toFixed(3));
        out('e-right').textContent = String(Math.round(v));
        return v / 100;
      },
      // Rewinding goes in steps of five seconds, as in the app.
      bottom: (v) => {
        const s = Math.round(v / 5) * 5;
        out('e-bottom').textContent = clock(s);
        return s / LENGTH;
      },
    };
    const lay = (edge, k, v) => {
      const [x, y] = place[edge](k);
      pad.style.setProperty('--fx', x.toFixed(4));
      pad.style.setProperty('--fy', y.toFixed(4));
      pad.style.setProperty('--lv', change[edge](v).toFixed(4));
    };
    const lift = () => {
      set(stage, { edge: 'top', finger: 'off' });
      volRow.removeAttribute('data-cur');
      change.left(START.volume);
      change.right(START.keys);
      change.bottom(START.second);
      pad.style.setProperty('--lv', change.top(LEVEL.mid).toFixed(4));
    };
    const light = (edge) => {
      stage.dataset.edge = edge;
      target('bright').toggleAttribute('data-cur', edge === 'top');
      volRow.toggleAttribute('data-cur', edge === 'left');
    };
    // One finger: down, along through every stop, up. A stop is [place, level].
    const slide = async (edge, stops, signal) => {
      light(edge);
      let [from, level] = stops[0];
      lay(edge, from, level);
      await wait(BEAT * 0.3, signal);
      stage.dataset.finger = 'on';
      await wait(BEAT * 0.35, signal);
      for (const [to, next] of stops.slice(1)) {
        const [a, b] = [from, level];
        await tween(GLIDE * (0.45 + Math.abs(to - a) * 0.8), (k) => {
          const e = ease(k);
          lay(edge, lerp(a, to, e), lerp(b, next, e));
        }, signal);
        [from, level] = [to, next];
      }
      await wait(BEAT * 0.45, signal);
      stage.dataset.finger = 'off';
      await wait(BEAT * 0.35, signal);
    };
    const focus = (f) => {
      targets.forEach((el) => el.toggleAttribute('data-cur', el.dataset.k === f));
      set(stage, { on: 'off', click: 'off', found: 'off' });
      lift();
      if (value !== LEVEL.mid) paint(LEVEL.mid);
      query.textContent = placeholder;
    };
    const click = async (signal) => {
      stage.dataset.click = 'on';
      await wait(FAST, signal);
      stage.dataset.click = 'off';
    };
    const reach = async (f, signal) => {
      focus(f);
      point(aim(target(f)));
      await wait(MOVE, signal);
    };

    // How long each result stays on screen, in beats.
    const HOLD = { retina: 2.6, scroll: 3.4, dpi: 2.8, present: 2.8 };
    const toggle = (f) => async (signal) => {
      await reach(f, signal);
      await wait(BEAT * 0.4, signal);
      await click(signal);
      stage.dataset.on = 'on';
      await wait(BEAT * (HOLD[f] || 2.4), signal);
    };
    const cycles = {};
    targets.forEach((el) => { cycles[el.dataset.k] = toggle(el.dataset.k); });
    cycles.bright = async (signal) => {
      await reach('bright', signal);
      stage.dataset.click = 'on';
      await glide(LEVEL.xdr, signal);
      await wait(BEAT * 0.8, signal);
      await glide(LEVEL.floor, signal);
      await wait(BEAT * 0.8, signal);
      await glide(LEVEL.mid, signal);
      stage.dataset.click = 'off';
      await wait(BEAT * 0.6, signal);
    };
    // The pointer is left where it is: that is what the app does too.
    cycles.edges = async (signal) => {
      focus('edges');
      await slide('top', [[0.55, 62], [far, 12], [1 - far, 100]], signal);
      await slide('left', [[0.36, START.volume], [1 - far, 86]], signal);
      await slide('right', [[far, START.keys], [1 - far, 100]], signal);
      await slide('bottom', [[0.3, START.second], [1 - far, 165]], signal);
      await wait(BEAT * 0.4, signal);
    };
    cycles.palette = async (signal) => {
      await reach('palette', signal);
      await click(signal);
      query.textContent = '';
      stage.dataset.on = 'on';
      await wait(FAST * 2, signal);
      for (const ch of typed) {
        await wait(TICK * 0.3, signal);
        query.textContent += ch;
      }
      stage.dataset.found = 'on';
      await wait(BEAT * 2.2, signal);
    };

    const stills = {};
    targets.forEach((el) => {
      const f = el.dataset.k;
      stills[f] = () => {
        focus(f);
        if (f === 'edges') {
          light('top');
          lay('top', 1 - far, 100);
          stage.dataset.finger = 'on';
          return;
        }
        if (f === 'bright') paint(LEVEL.xdr);
        else stage.dataset.on = 'on';
        if (f === 'palette') { query.textContent = typed; stage.dataset.found = 'on'; }
        point(aim(el), true);
      };
    });

    showcase(stage, 'f', cycles, stills);
    focus(stage.dataset.f);
    requestAnimationFrame(() => point(glyph, true));

    const group = document.querySelector(`[data-controls="${stage.id}"]`);
    stage.addEventListener('click', (event) => {
      const k = event.target.closest('[data-k]')?.dataset.k;
      const radio = k && group && group.querySelector(`[data-value="${k}"]`);
      if (radio) radio.click();
    });
    // The line above the headline starts the tour at what it talks about.
    document.querySelectorAll('[data-pick]').forEach((link) => {
      link.addEventListener('click', () => group?.querySelector(`[data-value="${link.dataset.pick}"]`)?.click());
    });
  }

  /* ---------- Wire up ---------- */

  const builders = { hidpi: hidpiDemo, dock: dockDemo, bri: briDemo, mic: micDemo, mute: muteDemo, lid: lidDemo, tour: tourDemo };
  const stages = [...document.querySelectorAll('[data-demo]')];
  stages.forEach((stage) => builders[stage.dataset.demo]?.(stage));

  const observer = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      const el = entry.target;
      el.dataset.run = entry.isIntersecting ? 'on' : 'off';
      const d = demos.get(el);
      if (!d) continue;
      d.visible = entry.isIntersecting;
      if (d.visible) run(el);
      else halt(el);
    }
  }, { threshold: 0.25 });
  stages.forEach((stage) => observer.observe(stage));

  const applyMotion = () => {
    demos.forEach((d, el) => {
      halt(el);
      if (motion.matches) d.still();
      else run(el);
    });
  };
  if (motion.matches) applyMotion();
  motion.addEventListener('change', applyMotion);
  document.addEventListener('visibilitychange', () => {
    demos.forEach((d, el) => { if (document.hidden) halt(el); else run(el); });
  });
})();
