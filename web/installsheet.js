// installsheet.js — "Install app / Cancel" sheet shown as soon as SafeDox opens in a browser.
// Install  -> browser's native install dialog (Android / desktop Chrome, Edge)
// iPhone   -> short Add-to-Home-Screen instructions (Safari has no install button)
// Cancel   -> keep using the web app; we ask again after 7 days.
import { onInstallState, promptInstall } from './pwa.js';

const KEY = 'safedox-install-sheet-at';
const SNOOZE_MS = 7 * 86400 * 1000;
const isIos = /iphone|ipad|ipod/i.test(navigator.userAgent) && !window.MSStream;
let sheet = null;

function snoozed() {
  try { return Date.now() - Number(localStorage.getItem(KEY) || 0) < SNOOZE_MS; } catch (_) { return false; }
}
function snooze() { try { localStorage.setItem(KEY, String(Date.now())); } catch (_) {} }
function hide() {
  if (!sheet) return;
  sheet.classList.remove('show');
  const s = sheet; sheet = null;
  setTimeout(() => s.remove(), 250);
}

function show(mode) {
  if (sheet) return;
  const manual = mode === 'manual';
  sheet = document.createElement('div');
  sheet.className = 'install-sheet';
  sheet.setAttribute('role', 'dialog');
  sheet.setAttribute('aria-label', 'Install SafeDox');
  sheet.innerHTML = `
    <div class="install-backdrop"></div>
    <div class="install-panel">
      <img class="install-icon" src="icons/icon-192.png" alt="" width="56" height="56" />
      <h2>Install SafeDox</h2>
      <p>${manual ? 'Your browser has not offered a one-tap install. Open its menu (⋮ or Share) and choose <b>Install app</b> or <b>Add to Home Screen</b>.' : 'Get the full-screen app with its own icon. Documents you save stay available offline.'}</p>
      ${mode === 'ios'
        ? `<ol class="install-steps"><li>Tap the <b>Share</b> button in Safari</li><li>Choose <b>Add to Home Screen</b></li><li>Tap <b>Add</b></li></ol>`
        : ''}
      <div class="install-actions">
        ${mode === 'prompt' ? '<button class="btn primary" id="is-install">Install app</button>' : ''}
        <button class="btn secondary" id="is-cancel">${mode === 'prompt' ? 'Cancel — use in browser' : 'Got it'}</button>
      </div>
    </div>`;
  document.body.appendChild(sheet);
  requestAnimationFrame(() => sheet && sheet.classList.add('show'));
  sheet.querySelector('#is-cancel').onclick = () => { snooze(); hide(); };
  sheet.querySelector('.install-backdrop').onclick = () => { snooze(); hide(); };
  const inst = sheet.querySelector('#is-install');
  if (inst) inst.onclick = async () => { const ok = await promptInstall(); if (ok) hide(); else { snooze(); hide(); } };
}

let canInstallNow = false;
/** Always-available entry point: the "Install app" buttons in the top bar and on the login screen. */
export function openInstallSheet() {
  hide();
  setTimeout(() => show(canInstallNow ? 'prompt' : isIos ? 'ios' : 'manual'), sheet ? 260 : 0);
}
document.addEventListener('click', (e) => { if (e.target.closest('[data-install-open]')) openInstallSheet(); });

onInstallState((st) => {
  canInstallNow = st.canInstall;
  document.querySelectorAll('[data-install-open]').forEach((b) => { b.hidden = st.installed; });
  if (st.installed) return hide();
  if (snoozed()) return;
  if (st.canInstall && !document.getElementById('landing')) show('prompt'); // the tour has its own install step
});
if (isIos && !window.navigator.standalone && !snoozed()) setTimeout(() => show('ios'), 900);
window.addEventListener('appinstalled', hide);
