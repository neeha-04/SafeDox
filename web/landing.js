// landing.js — first-open product tour: how it works, features, live demo, then Install / Continue in browser.
import { ico, hydrateIcons } from './icons.js';
import { openInstallSheet } from './installsheet.js';
import { onInstallState } from './pwa.js';

const SEEN = 'safedox-landing-seen';
const standalone = matchMedia('(display-mode: standalone)').matches || navigator.standalone;
let seen = false; try { seen = !!localStorage.getItem(SEEN); } catch (_) {}
if (standalone || seen || location.hash === '#app') { /* installed app or returning visitor: straight to login */ }
else build();

function leave(msg) {
  try { localStorage.setItem(SEEN, '1'); } catch (_) {}
  const el = document.getElementById('landing');
  if (!el) return;
  el.classList.add('out'); document.body.classList.remove('lp-open');
  setTimeout(() => el.remove(), 350);
}

function build() {
  const steps = [
    ['lock', 'Sealed on your device', 'Your file is encrypted with AES-256 inside your browser before it goes anywhere. The server never sees the readable document or the key.'],
    ['database', 'Stored on IPFS', 'Only the scrambled file is stored on decentralized IPFS. Its fingerprint (CID) changes if even one bit is altered, so tampering is caught.'],
    ['link', 'Rules on the blockchain', 'Who may open it, how many times and revocation are recorded on an Ethereum smart contract that nobody can quietly edit.'],
    ['eye', 'Opened with limits', 'The receiver gets the key only while views remain. They read it in the secure viewer, or keep an offline copy inside the app.'],
  ];
  const feats = [
    ['shield', 'End-to-end encrypted', 'AES-256 and ECC keys that never leave your device.'],
    ['eye', 'View limits', 'Choose 1 to 5 views. When they run out, access closes for good.'],
    ['clock', 'Expiry up to 7 days', 'Live countdown on every document so nothing lingers.'],
    ['ban', 'Revoke any time', 'Withdraw access or erase the stored file in one tap.'],
    ['download', 'Offline in-app copies', 'Save documents inside SafeDox and read them without internet.'],
    ['fingerprint', 'Tamper detection', 'Every file is checked against its on-chain fingerprint.'],
    ['layers', 'Secure viewer', 'View-only reader with a watermark and no save or copy.'],
    ['smartphone', 'Installable app', 'One tap to install on your phone, like any other app.'],
  ];
  const el = document.createElement('div');
  el.id = 'landing'; el.className = 'lp';
  el.innerHTML = `
  <header class="lp-nav"><div class="lp-brand"><img src="icons/icon-192.png" alt="" width="30" height="30"/>SafeDox</div>
    <button class="lp-link" data-lp-continue>Skip tour ${ico('arrow')}</button><i class="lp-prog2" id="lp-prog2"></i></header>
  <div class="lp-sticky" id="lp-sticky"><button class="btn primary" id="lp-st-install">${ico('smartphone')} Install app</button><button class="btn secondary" data-lp-continue>Continue in browser</button></div>

  <section class="lp-hero lp-reveal">
    <div class="lp-phone"><div class="lp-notch"></div><div class="lp-scr"><div class="lp-sh"><img src="icons/icon-192.png" alt="" width="22" height="22"/>Inbox</div>
      ${[['Contract_Draft.pdf','@esha','2 views left'],['Meeting_Notes.docx','@neeha','⏱ 23:59:12'],['Offer_Letter.pdf','@jeevan','Saved offline']].map((r) => `<div class="lp-prow"><div class="lp-pi">${ico('file')}</div><div><b>${r[0]}</b><small>from ${r[1]}</small></div><em>${r[2]}</em></div>`).join('')}
      <div class="lp-pnav"><i class="on"></i><i></i><i></i><i></i></div></div>
      <span class="lp-badge b1">${ico('lock')} AES-256</span><span class="lp-badge b2">${ico('link')} Rules on-chain</span><span class="lp-badge b3">${ico('database')} IPFS</span></div>
    <h1>Share documents that can't be copied away.</h1>
    <p>Encrypted on your device, stored on IPFS, and controlled by a smart contract. You decide who reads, how often, and for how long.</p>
    <div class="lp-cta"><a class="btn primary" href="#lp-how" data-lp-scroll>See how it works</a>
      <button class="btn secondary" data-lp-go-install>Get the app</button></div>
    <div class="lp-scroll">${ico('arrow')}</div>
  </section>

  <div class="lp-trust lp-reveal"><span>${ico('lock')} AES-256-GCM</span><span>${ico('database')} IPFS storage</span><span>${ico('link')} Ethereum smart contract</span><span>${ico('eye')} Zero plaintext on server</span></div>

  <section class="lp-sec lp-reveal" id="lp-how"><h2>How SafeDox works</h2><p class="lp-sub">Four steps, all automatic. Tap a step.</p>
    <div class="lp-steps" role="tablist">${steps.map((s, i) => `<button role="tab" class="lp-step${i ? '' : ' on'}" data-i="${i}"><b>${i + 1}</b><span>${s[1]}</span></button>`).join('')}</div>
    <div class="lp-panel" id="lp-panel"><div class="lp-picon" id="lp-picon">${ico(steps[0][0])}</div><div><h3 id="lp-ptitle">${steps[0][1]}</h3><p id="lp-ptext">${steps[0][2]}</p></div></div>
    <div class="lp-bar"><span id="lp-prog"></span></div>
  </section>

  <section class="lp-sec lp-reveal" id="lp-live"><h2>Watch it get locked</h2><p class="lp-sub">Type anything. This runs real AES-256 encryption in your browser, right now.</p>
    <div class="lp-lab"><label>Your document</label><textarea id="lp-in" rows="2" maxlength="120">Salary offer: ₹18 LPA, confidential.</textarea>
      <label>What the server and IPFS can see</label><code id="lp-out">…</code>
      <div class="lp-lrow"><button class="btn primary" id="lp-ok">Unlock with the right key</button><button class="btn secondary" id="lp-bad">Try a wrong key</button></div>
      <p class="lp-res" id="lp-res"></p></div>
  </section>

  <section class="lp-sec lp-reveal"><h2>Everything you need</h2><p class="lp-sub">Built for sensitive documents, designed to feel simple.</p>
    <div class="lp-grid">${feats.map((f) => `<div class="lp-card"><div class="lp-ci">${ico(f[0])}</div><h4>${f[1]}</h4><p>${f[2]}</p></div>`).join('')}</div>
  </section>

  <section class="lp-sec lp-reveal"><h2>Try it yourself</h2><p class="lp-sub">This is how a shared document behaves. Tap Open.</p>
    <div class="lp-demo"><div class="lp-drow"><div class="lp-ci">${ico('file')}</div><div class="lp-dinfo"><b>Contract_Draft.pdf</b><span>from <u>@esha</u> · <em id="lp-cd">⏱ 23:59:59 left</em></span></div></div>
      <div class="lp-pips" id="lp-pips"><i class="on"></i><i class="on"></i><i class="on"></i></div>
      <p class="lp-dmsg" id="lp-dmsg">3 views left</p>
      <button class="btn primary" id="lp-open">Open document (uses 1 view)</button>
      <button class="lp-link" id="lp-reset" hidden>Reset demo</button></div>
  </section>

  <section class="lp-sec lp-reveal"><h2>Why not just email it?</h2><p class="lp-sub">Normal sharing hands over a copy. SafeDox keeps control with you.</p>
    <div class="lp-cmp"><div class="lp-ch"><span></span><b>Email / chat</b><b class="us">SafeDox</b></div>
      ${[['Only you can read it, not the server', '✕', '✓'], ['Limit how many times it opens', '✕', '✓'], ['Expires automatically', '✕', '✓'], ['Revoke after sending', '✕', '✓'], ['Detects tampering', '✕', '✓'], ['Read offline, safely', '✕', '✓']].map((r, i) => `<div class="lp-cr"><span>${r[0]}</span><b class="no">${r[1]}</b><b class="us yes">${r[2]}</b></div>`).join('')}</div>
  </section>

  <section class="lp-sec lp-reveal"><h2>Questions</h2><div class="lp-faq">
    <details><summary>Do I need a crypto wallet?</summary><p>No. Sign up with a username and password. SafeDox handles the blockchain part for you.</p></details>
    <details><summary>Can SafeDox read my documents?</summary><p>No. Files are encrypted on your device and only the scrambled version ever leaves it.</p></details>
    <details><summary>What happens when views run out?</summary><p>The key is withheld, so the document can no longer be opened. If you saved an offline copy, it stays readable until it expires.</p></details>
    <details><summary>Which files can I send?</summary><p>PDF and Word documents (.doc, .docx).</p></details></div>
  </section>

  <section class="lp-sec lp-install lp-reveal" id="lp-install"><h2>Get SafeDox on your phone</h2>
    <p class="lp-sub">Install it like any app for full-screen use and offline documents, or carry on in your browser. Both give you the same account.</p>
    <div class="lp-cta col"><button class="btn primary" id="lp-do-install">${ico('smartphone')} Install app</button>
      <button class="btn secondary" data-lp-continue>Continue in browser</button></div>
    <p class="lp-note">iPhone: tap Share, then Add to Home Screen. After installing, open SafeDox from your home screen to register or log in.</p>
  </section>`;
  document.body.appendChild(el); document.body.classList.add('lp-open'); hydrateIcons(el);

  el.addEventListener('click', (e) => {
    if (e.target.closest('[data-lp-continue]')) leave();
    const a = e.target.closest('[data-lp-scroll]'); if (a) { e.preventDefault(); document.getElementById('lp-how').scrollIntoView({ behavior: 'smooth' }); }
    if (e.target.closest('[data-lp-go-install]')) document.getElementById('lp-install').scrollIntoView({ behavior: 'smooth' });
  });
  el.querySelector('#lp-do-install').onclick = () => openInstallSheet();
  onInstallState((st) => { if (st.installed) leave(); });

  // reveal on scroll
  const io = new IntersectionObserver((es) => es.forEach((x) => x.isIntersecting && x.target.classList.add('in')), { root: el, threshold: 0.12 });
  el.querySelectorAll('.lp-reveal').forEach((s) => io.observe(s));

  // interactive stepper (auto-advances until the visitor taps)
  let cur = 0, auto = true, t0 = Date.now(); const prog = el.querySelector('#lp-prog');
  function pick(i) {
    cur = i; el.querySelectorAll('.lp-step').forEach((b, k) => b.classList.toggle('on', k === i));
    const p = el.querySelector('#lp-panel'); p.classList.remove('swap'); void p.offsetWidth; p.classList.add('swap');
    el.querySelector('#lp-picon').innerHTML = ico(steps[i][0]); el.querySelector('#lp-ptitle').textContent = steps[i][1]; el.querySelector('#lp-ptext').textContent = steps[i][2]; t0 = Date.now();
  }
  el.querySelectorAll('.lp-step').forEach((b) => b.onclick = () => { auto = false; prog.style.width = '0'; pick(+b.dataset.i); });
  setInterval(() => { if (!auto || !document.getElementById('landing')) return; const f = (Date.now() - t0) / 4500; prog.style.width = Math.min(f, 1) * 100 + '%'; if (f >= 1) pick((cur + 1) % steps.length); }, 100);

  // live demo
  let left = 3; const pips = el.querySelector('#lp-pips'), msg = el.querySelector('#lp-dmsg'), openB = el.querySelector('#lp-open'), rs = el.querySelector('#lp-reset');
  function paint() { [...pips.children].forEach((p, k) => p.classList.toggle('on', k < left)); msg.textContent = left ? `${left} view${left === 1 ? '' : 's'} left` : 'No views left — access closed for good'; msg.classList.toggle('bad', !left); openB.disabled = !left; rs.hidden = !!left; }
  openB.onclick = () => { if (!left) return; left--; msg.textContent = left ? `Opened. ${left} view${left === 1 ? '' : 's'} left` : 'Last view used — now locked'; [...pips.children].forEach((p, k) => p.classList.toggle('on', k < left)); msg.classList.toggle('bad', !left); openB.disabled = !left; rs.hidden = !!left; };
  rs.onclick = () => { left = 3; paint(); };
  const end = Date.now() + 86399000; setInterval(() => { const s = Math.max(0, Math.floor((end - Date.now()) / 1000)), p = (n) => String(n).padStart(2, '0'); const c = el.querySelector('#lp-cd'); if (c) c.textContent = `⏱ ${p(Math.floor(s / 3600))}:${p(Math.floor(s % 3600 / 60))}:${p(s % 60)} left`; }, 1000);
}

// ---- extras: scroll progress, sticky install bar, live encryption lab
(function () {
  const el = document.getElementById('landing'); if (!el) return;
  const bar = el.querySelector('#lp-prog2'), st = el.querySelector('#lp-sticky'), inst = el.querySelector('#lp-install');
  el.addEventListener('scroll', () => {
    bar.style.width = (el.scrollTop / Math.max(1, el.scrollHeight - el.clientHeight)) * 100 + '%';
    const nearInstall = inst.getBoundingClientRect().top < el.clientHeight * 0.75;
    st.classList.toggle('show', el.scrollTop > 480 && !nearInstall);
  }, { passive: true });
  el.querySelector('#lp-st-install').onclick = () => openInstallSheet();
  if (!(window.crypto && crypto.subtle)) { el.querySelector('#lp-live').remove(); return; }
  const te = new TextEncoder(), td = new TextDecoder(), hex = (u) => [...u].map((b) => b.toString(16).padStart(2, '0')).join('');
  const inp = el.querySelector('#lp-in'), out = el.querySelector('#lp-out'), res = el.querySelector('#lp-res');
  let key, wrong, cur, t;
  const mk = () => crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
  async function run() {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    cur = { iv, ct: new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, te.encode(inp.value || ' '))) };
    const h = hex(cur.ct); out.textContent = h.length > 150 ? h.slice(0, 150) + '…' : h; res.textContent = ''; res.className = 'lp-res';
  }
  (async () => { key = await mk(); wrong = await mk(); run(); })();
  inp.addEventListener('input', () => { clearTimeout(t); t = setTimeout(run, 120); });
  async function tryKey(k, label) {
    try { const p = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: cur.iv }, k, cur.ct); res.textContent = '✓ Unlocked: ' + td.decode(p); res.className = 'lp-res good'; }
    catch (_) { res.textContent = '✕ Wrong key. Nothing readable. Without your key, this is all anyone gets.'; res.className = 'lp-res bad'; }
  }
  el.querySelector('#lp-ok').onclick = () => cur && tryKey(key);
  el.querySelector('#lp-bad').onclick = () => cur && tryKey(wrong);
})();
