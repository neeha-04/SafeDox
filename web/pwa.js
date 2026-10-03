// pwa.js — makes SafeDox installable and aware of connectivity.

let deferredPrompt = null;
const listeners = new Set();

/** Subscribe to "install is available / installed" changes. */
export function onInstallState(fn) {
  listeners.add(fn);
  fn(getInstallState());
  return () => listeners.delete(fn);
}

export function getInstallState() {
  const standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
  return { canInstall: !!deferredPrompt, installed: standalone };
}

function notify() {
  const state = getInstallState();
  listeners.forEach((fn) => fn(state));
}

export async function promptInstall() {
  if (!deferredPrompt) return false;
  deferredPrompt.prompt();
  const { outcome } = await deferredPrompt.userChoice;
  deferredPrompt = null;
  notify();
  return outcome === 'accepted';
}

export function initPwa() {
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault(); // we show our own install button
    deferredPrompt = e;
    notify();
  });
  window.addEventListener('appinstalled', () => {
    deferredPrompt = null;
    notify();
  });

  // Offline banner
  const bar = document.getElementById('offline-bar');
  const sync = () => { if (bar) bar.hidden = navigator.onLine; };
  window.addEventListener('online', sync);
  window.addEventListener('offline', sync);
  sync();

  // Service worker (needs https or localhost)
  if ('serviceWorker' in navigator) {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('/sw.js').catch(() => { /* not fatal */ });
    });
  }
}
