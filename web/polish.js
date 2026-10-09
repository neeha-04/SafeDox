/* SafeDox polish layer: scroll progress, reveal-on-scroll, count-up numbers, tap ripples, pointer glow,
   back-to-top, pull-to-refresh, "/" to search. Everything here is cosmetic; if it fails the app still works. */
(() => {
  'use strict';
  try {
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const finePointer = matchMedia('(hover: hover) and (pointer: fine)').matches;
    const $ = (s, r = document) => r.querySelector(s);
    const buzz = (ms) => { try { if (navigator.vibrate) navigator.vibrate(ms); } catch (_) { /* not supported */ } };

    /* ---------- progress bar, top bar depth, back-to-top ---------- */
    const bar = document.createElement('div');
    bar.id = 'sd-progress';
    bar.setAttribute('aria-hidden', 'true');
    const topBtn = document.createElement('button');
    topBtn.id = 'sd-top';
    topBtn.type = 'button';
    topBtn.setAttribute('aria-label', 'Back to top');
    topBtn.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 19V5M5 12l7-7 7 7"/></svg>';
    document.body.append(bar, topBtn);

    let ticking = false;
    const onScroll = () => {
      if (ticking) return;
      ticking = true;
      requestAnimationFrame(() => {
        ticking = false;
        const y = window.scrollY || document.documentElement.scrollTop || 0;
        const h = document.documentElement.scrollHeight - window.innerHeight;
        bar.style.transform = 'scaleX(' + (h > 0 ? Math.min(1, y / h) : 0) + ')';
        const tb = $('.topbar');
        if (tb) tb.classList.toggle('scrolled', y > 8);
        topBtn.classList.toggle('show', y > 520);
      });
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', onScroll);
    onScroll();
    topBtn.addEventListener('click', () => window.scrollTo({ top: 0, behavior: reduce ? 'auto' : 'smooth' }));

    /* ---------- reveal on scroll ---------- */
    const SEL = '.doc-card, .stat, .card, .rec-row, .security-card, .empty-state, .status-card, .install-card';
    const SKIP = '.modal, .sheet, .viewer, .install-sheet, .lp, .dropdown, [hidden]';
    const seen = new WeakSet();
    let io = null;
    if ('IntersectionObserver' in window && !reduce) {
      io = new IntersectionObserver((entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          const el = e.target;
          io.unobserve(el);
          const idx = el.parentElement ? Array.prototype.indexOf.call(el.parentElement.children, el) : 0;
          const delay = Math.min(Math.max(idx, 0), 8) * 45;
          el.style.transitionDelay = delay + 'ms';
          requestAnimationFrame(() => el.classList.add('in'));
          // hand the element back to its normal styles once the entrance has finished
          setTimeout(() => { el.classList.remove('rv', 'in'); el.style.transitionDelay = ''; }, 900 + delay);
        }
      }, { threshold: 0.08, rootMargin: '0px 0px -4% 0px' });
    }

    const countUp = (el) => {
      if (el.dataset.sdCount || el.children.length) return;
      const txt = el.textContent.trim();
      if (!/^\d{1,4}$/.test(txt)) return;
      el.dataset.sdCount = '1';
      const end = Number(txt);
      if (end === 0 || reduce) return;
      const t0 = performance.now();
      const dur = 650;
      let last = '0';
      el.textContent = last;
      const step = (now) => {
        if (!el.isConnected || el.textContent !== last) return; // the app changed it meanwhile: stop
        const p = Math.min(1, (now - t0) / dur);
        last = String(p < 1 ? Math.round(end * (1 - Math.pow(1 - p, 3))) : end);
        el.textContent = last;
        if (p < 1) requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
    };

    const prep = (root) => {
      if (!root || root.nodeType !== 1) return;
      const list = [];
      if (root.matches && root.matches(SEL)) list.push(root);
      if (root.querySelectorAll) root.querySelectorAll(SEL).forEach((n) => list.push(n));
      if (io) {
        for (const el of list) {
          if (seen.has(el) || el.closest(SKIP)) continue;
          seen.add(el);
          el.classList.add('rv');
          io.observe(el);
        }
      }
      if (root.matches && root.matches('.s-num')) countUp(root);
      if (root.querySelectorAll) root.querySelectorAll('.s-num').forEach(countUp);
    };

    // safety net: never leave something invisible if the observer misbehaves
    const rescue = () => {
      document.querySelectorAll('.rv:not(.in)').forEach((el) => {
        if (el.offsetParent !== null) { el.classList.add('in'); setTimeout(() => el.classList.remove('rv', 'in'), 700); }
      });
    };
    let rescueTimer = 0;
    let pending = [];
    let scheduled = false;
    new MutationObserver((muts) => {
      for (const m of muts) m.addedNodes.forEach((n) => { if (n.nodeType === 1) pending.push(n); });
      if (scheduled || !pending.length) return;
      scheduled = true;
      requestAnimationFrame(() => {
        scheduled = false;
        const batch = pending;
        pending = [];
        batch.forEach(prep);
        clearTimeout(rescueTimer);
        rescueTimer = setTimeout(rescue, 2200);
      });
    }).observe(document.body, { childList: true, subtree: true });
    prep(document.body);
    rescueTimer = setTimeout(rescue, 2200);

    /* ---------- tap ripple ---------- */
    if (!reduce) {
      document.addEventListener('pointerdown', (e) => {
        const b = e.target.closest && e.target.closest('.btn, .chip, .seg-opt');
        if (!b || b.disabled) return;
        const r = b.getBoundingClientRect();
        const s = Math.max(r.width, r.height) * 2;
        const d = document.createElement('span');
        d.className = 'sd-ripple';
        d.style.width = d.style.height = s + 'px';
        d.style.left = (e.clientX - r.left - s / 2) + 'px';
        d.style.top = (e.clientY - r.top - s / 2) + 'px';
        b.appendChild(d);
        setTimeout(() => d.remove(), 650);
      }, { passive: true });
    }

    /* ---------- pointer glow ---------- */
    if (finePointer) {
      window.addEventListener('pointermove', (e) => {
        const c = e.target.closest && e.target.closest('.stat, .quick, .doc-card.clickable, .rec-row');
        if (!c) return;
        const r = c.getBoundingClientRect();
        c.style.setProperty('--mx', (e.clientX - r.left) + 'px');
        c.style.setProperty('--my', (e.clientY - r.top) + 'px');
      }, { passive: true });
    }

    /* ---------- switching tabs: back to the top, tiny buzz on phones ---------- */
    document.addEventListener('click', (e) => {
      if (e.target.closest && e.target.closest('.nav-item')) {
        window.scrollTo({ top: 0, behavior: reduce ? 'auto' : 'smooth' });
        buzz(6);
      }
    });

    /* ---------- "/" jumps to search ---------- */
    document.addEventListener('keydown', (e) => {
      if (e.key !== '/' || e.ctrlKey || e.metaKey || e.altKey) return;
      const t = e.target;
      if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable)) return;
      const s = $('#inbox-search');
      if (s && s.offsetParent !== null) { e.preventDefault(); s.focus(); }
    });

    /* ---------- pull to refresh on Inbox / Sent (touch screens) ---------- */
    const ptr = document.createElement('div');
    ptr.id = 'sd-ptr';
    ptr.setAttribute('aria-hidden', 'true');
    ptr.innerHTML = '<span class="sd-ptr-spin"></span><span class="sd-ptr-text">Pull to refresh</span>';
    document.body.appendChild(ptr);
    const ptrText = ptr.querySelector('.sd-ptr-text');
    const refreshButton = () => {
      const p = $('.panel.active');
      if (!p) return null;
      if (p.id === 'panel-inbox') return $('#refresh-inbox');
      if (p.id === 'panel-sent') return $('#refresh-sent');
      return null;
    };
    let startY = 0;
    let pull = 0;
    let pulling = false;
    window.addEventListener('touchstart', (e) => {
      pulling = false;
      pull = 0;
      const can = !!refreshButton();
      document.documentElement.classList.toggle('sd-ptr-on', can);
      if (!can || e.touches.length !== 1 || (window.scrollY || 0) > 0) return;
      if (e.target.closest && e.target.closest('input, textarea, .modal, .sheet, .viewer, .dropdown')) return;
      startY = e.touches[0].clientY;
      pulling = true;
    }, { passive: true });
    window.addEventListener('touchmove', (e) => {
      if (!pulling) return;
      pull = e.touches[0].clientY - startY;
      if (pull <= 8) { ptr.classList.remove('show', 'ready'); return; }
      const d = Math.min(pull, 130);
      ptr.classList.add('show');
      ptr.style.transform = 'translate(-50%, ' + (d * 0.55 - 36) + 'px)';
      const ready = pull > 85;
      ptr.classList.toggle('ready', ready);
      ptrText.textContent = ready ? 'Release to refresh' : 'Pull to refresh';
    }, { passive: true });
    window.addEventListener('touchend', () => {
      if (!pulling) return;
      pulling = false;
      const go = pull > 85;
      ptr.classList.remove('show', 'ready');
      ptr.style.transform = '';
      pull = 0;
      if (go) {
        const b = refreshButton();
        if (b) { b.click(); buzz(10); }
      }
    });
  } catch (err) {
    if (window.console) console.warn('SafeDox polish layer disabled:', err);
  }
})();
