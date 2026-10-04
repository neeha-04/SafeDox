// about.js — the "How SafeDox works" experience (used inside the app's Learn
// tab and, before login, as a full-screen sheet).

import { ico, hydrateIcons } from './icons.js';

const STEPS = [
  {
    icon: 'lock',
    title: 'Sealed on your device',
    short: 'Encrypt',
    body: 'When you pick a file, your browser creates a random one-time key and scrambles the file with AES-256. That key is then locked for the receiver using their public key. All of this happens locally — the original file and the key never leave your device unprotected.',
    facts: ['AES-256-GCM encryption', 'Unique key for every document', 'Plain file never uploaded'],
  },
  {
    icon: 'database',
    title: 'Stored as scrambled data',
    short: 'Store',
    body: 'Only the scrambled version is uploaded to IPFS, a decentralised file network. Its address (a "CID") is a fingerprint of the exact bytes — change a single bit and the fingerprint no longer matches. IPFS holds data it cannot read.',
    facts: ['Content-addressed (CID fingerprint)', 'Unreadable without the key', 'Tampering is detectable'],
  },
  {
    icon: 'hash',
    title: 'Rules written on-chain',
    short: 'Enforce',
    body: 'The sender, receiver, fingerprint and view limit are recorded in a smart contract on the Ethereum Sepolia network. Every open counts down the allowance, and revoking is permanent. Nobody — including SafeDox — can quietly give someone an extra view.',
    facts: ['View limit enforced by contract', 'Instant, permanent revoke', 'Public audit trail'],
  },
  {
    icon: 'eye',
    title: 'Opened view-only',
    short: 'View',
    body: 'The receiver opens the document inside SafeDox. It is unlocked in memory, checked against the on-chain fingerprint, and drawn on screen with no download button, with copy and print shortcuts blocked and their username watermarked across the page.',
    facts: ['Tamper check before opening', 'No download unless sender allows', 'Watermarked with viewer’s name'],
  },
];

const SEES = [
  { who: 'You (sender)', icon: 'user', file: 'yes', key: 'yes', meta: 'yes', note: 'You choose the rules' },
  { who: 'Receiver', icon: 'users', file: 'rules', key: 'yes', meta: 'yes', note: 'Only within your limits' },
  { who: 'SafeDox server', icon: 'server', file: 'no', key: 'no', meta: 'part', note: 'Relays sealed data; sees usernames & file names' },
  { who: 'IPFS network', icon: 'globe', file: 'no', key: 'no', meta: 'no', note: 'Holds unreadable bytes' },
  { who: 'Blockchain', icon: 'hash', file: 'no', key: 'no', meta: 'yes', note: 'Records fingerprint, parties, limits' },
];

const CELL = {
  yes: '<span class="cell yes">Yes</span>',
  no: '<span class="cell no">No</span>',
  rules: '<span class="cell part">Within rules</span>',
  part: '<span class="cell part">Partly</span>',
};

const FEATURES = [
  ['shield', 'End-to-end encryption', 'AES-256 sealing happens in your browser. Even SafeDox’s own server can’t read your files.'],
  ['eye', 'View-only by default', 'Documents open inside the app with no download. Senders can opt in to downloads per document.'],
  ['hash', 'View limits on-chain', 'A smart contract counts every open. When the allowance hits zero, the document is locked for good.'],
  ['ban', 'Instant revoke', 'Changed your mind? Revoke from the Sent tab and access ends immediately.'],
  ['trash', 'Right to erasure', 'Senders can erase the encrypted file from IPFS at any time. The on-chain record stays as a permanent audit trail.'],
  ['fingerprint', 'Tamper detection', 'Every document is checked against its on-chain fingerprint before it opens.'],
  ['at', 'Send to @usernames', 'No long addresses. Pick a username once; people send to it forever.'],
  ['smartphone', 'Installable app', 'Add SafeDox to your home screen or desktop. It opens full-screen and works offline for the interface.'],
];

const FAQ = [
  ['What happens if I forget my password?', 'Your password protects your account login, and for now there is no self-service reset. Your encryption key is created and kept on your device — SafeDox can’t recover it for you — so keep your password somewhere safe.'],
  ['Can SafeDox read my documents?', 'No. Files are encrypted in your browser before upload, and the key that unlocks them is wrapped for the receiver only. The server and IPFS only ever handle scrambled data. The server does see usernames, file names and timing, since it routes them.'],
  ['Can the sender see when I open a document?', 'The view count is public on-chain and the sender sees how many views have been used in their Sent tab. The document’s contents are never shared back.'],
  ['Why can’t I download some documents?', 'Senders decide. By default a document is view-only — you can read it in SafeDox but not save it. If the sender turned downloads on, you’ll see a Download button in the viewer.'],
  ['Can someone still take a screenshot?', 'Yes, honestly. No website can stop screenshots or a phone camera. SafeDox blocks easy copying (save, print, copy, right-click) and watermarks every page with the viewer’s username so any leak can be traced back.'],
  ['Does closing the viewer give my view back?', 'No. Opening a document uses one view, and that is recorded permanently on-chain. That’s what makes the limit trustworthy.'],
  ['What if I log in on a new device?', 'Your encryption key lives in the browser where you signed up. On a new device you can set up a fresh key, but documents sent to your old key can only be opened on the original device.'],
  ['What happens when a sender erases a file?', 'The encrypted file is unpinned from IPFS, so it stops being available and can no longer be opened. The blockchain keeps the record that it was shared — who sent it, who received it, and how many views were used — as a permanent audit trail. That record contains no document content.'],
  ['Which files can be viewed?', 'PDFs, images (PNG, JPG, GIF, WebP), text-based files and Word (.docx). Other types can only be sent if the sender allows downloading.'],
];

/** options: { mode: 'app' | 'public', onSend?, onSignup? } */
export function renderAbout(container, options = {}) {
  const { mode = 'app', onSend, onSignup } = options;

  container.innerHTML = `
    <div class="about">
      <section class="about-hero">
        <span class="eyebrow">How SafeDox works</span>
        <h1>Documents that stay<br />exactly where you put them.</h1>
        <p>SafeDox combines on-device encryption, decentralised storage and a smart contract so you can share sensitive files and still stay in control of who sees them, how often, and for how long.</p>
        <div class="about-cta">
          ${mode === 'app'
            ? `<button class="btn primary" data-cta="send">${ico('send')}Send your first document</button>`
            : `<button class="btn primary" data-cta="signup">${ico('sparkle')}Create your vault</button>`}
        </div>
      </section>

      <section class="about-section">
        <h2>The journey of a document</h2>
        <p class="about-lead">Four steps, from your screen to theirs. Tap a step to see what happens.</p>
        <div class="journey" id="journey">
          <div class="journey-steps" role="tablist">
            ${STEPS.map((s, i) => `
              <button class="j-step${i === 0 ? ' active' : ''}" data-step="${i}" role="tab" aria-selected="${i === 0}">
                <span class="j-icon">${ico(s.icon)}</span>
                <span class="j-num">${i + 1}</span>
                <span class="j-label">${s.short}</span>
              </button>`).join('<span class="j-link"></span>')}
          </div>
          <div class="journey-detail" id="journey-detail"></div>
        </div>
      </section>

      <section class="about-section">
        <h2>Who can see what?</h2>
        <p class="about-lead">Trust is about knowing exactly where the limits are.</p>
        <div class="table-wrap">
          <table class="sees">
            <thead><tr><th>Who</th><th>File contents</th><th>Unlock key</th><th>Document details</th></tr></thead>
            <tbody>
              ${SEES.map((r) => `
                <tr>
                  <td><span class="who">${ico(r.icon)}<span><strong>${r.who}</strong><small>${r.note}</small></span></span></td>
                  <td>${CELL[r.file]}</td><td>${CELL[r.key]}</td><td>${CELL[r.meta]}</td>
                </tr>`).join('')}
            </tbody>
          </table>
        </div>
      </section>

      <section class="about-section">
        <h2>Everything in the box</h2>
        <div class="feature-grid">
          ${FEATURES.map(([icon, title, text]) => `
            <article class="feature-card">
              <span class="f-icon">${ico(icon === 'at' ? 'user' : icon)}</span>
              <h3>${title}</h3>
              <p>${text}</p>
            </article>`).join('')}
        </div>
      </section>

      <section class="about-section honest">
        <div class="honest-icon">${ico('camera')}</div>
        <div>
          <h2>What SafeDox can't do</h2>
          <p>A document that can be <em>seen</em> can always be photographed. SafeDox makes casual copying hard, makes every leak traceable with a watermark, and gives you hard controls — view limits and revoke — over who can open a document at all. It doesn't replace trust in the people you share with.</p>
        </div>
      </section>

      <section class="about-section">
        <h2>Questions, answered</h2>
        <div class="faq">
          ${FAQ.map(([q, a]) => `
            <details class="faq-item">
              <summary>${q}<span class="faq-chev">${ico('chevron')}</span></summary>
              <p>${a}</p>
            </details>`).join('')}
        </div>
      </section>
    </div>`;

  // Journey interaction
  const detail = container.querySelector('#journey-detail');
  const showStep = (i) => {
    const s = STEPS[i];
    container.querySelectorAll('.j-step').forEach((b, idx) => {
      b.classList.toggle('active', idx === i);
      b.classList.toggle('done', idx < i);
      b.setAttribute('aria-selected', idx === i);
    });
    detail.innerHTML = `
      <div class="jd-icon">${ico(s.icon)}</div>
      <div>
        <h3>${i + 1}. ${s.title}</h3>
        <p>${s.body}</p>
        <ul class="jd-facts">${s.facts.map((f) => `<li>${ico('check')}${f}</li>`).join('')}</ul>
      </div>`;
    hydrateIcons(detail);
    detail.classList.remove('pop'); void detail.offsetWidth; detail.classList.add('pop');
  };
  container.querySelectorAll('.j-step').forEach((b) => b.addEventListener('click', () => showStep(Number(b.dataset.step))));
  showStep(0);

  container.querySelector('[data-cta="send"]')?.addEventListener('click', () => onSend?.());
  container.querySelector('[data-cta="signup"]')?.addEventListener('click', () => onSignup?.());
  hydrateIcons(container);
}
