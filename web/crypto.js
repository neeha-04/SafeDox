// crypto.js — SafeDox web client, on-device encryption.
//
// Runs the same conceptual scheme as mobile/lib/services/crypto_service.dart
// and backend/encryption.py, but using the browser's native Web Crypto API
// (SubtleCrypto) instead of pointycastle/eciespy. Plaintext and private
// keys never leave this module / the browser.
//
// Differences from the Flutter version (documented, not a bug):
//   - Uses ECDH on curve P-256 instead of secp256k1, since browsers'
//     SubtleCrypto only implements P-256/P-384/P-521 for ECDH — there is
//     no native secp256k1 support in the Web Crypto API.
//   - Uses AES-256-GCM (authenticated encryption) directly for both the
//     key-wrapping step and the document itself, instead of a separate
//     HMAC pass — GCM already provides tamper-evidence, so a bolted-on
//     HMAC would be redundant here.
//   - "Addresses" are just random 20-byte hex identifiers (0x + 40 hex
//     chars), not derived from the key the way the mobile app derives an
//     Ethereum-style address. The smart contract only requires a
//     well-formed hex address — it doesn't verify where it came from —
//     so this is a valid simplification for the web client.
//
// Because of the P-256 vs secp256k1 difference, a document encrypted by
// this web client cannot currently be decrypted by the Flutter app's
// crypto_service.dart, or vice versa — both sides need to use the same
// client for now. Documented in web/README.md.

const EC_CURVE = 'P-256';
const HKDF_INFO = new TextEncoder().encode('SafeDox-ECIES-web-v1');

// ---------------------------------------------------------------------
// Identity: address + ECDH keypair
// ---------------------------------------------------------------------

/** Generates a random Ethereum-format address (0x + 40 hex chars). */
export function generateAddress() {
  const bytes = crypto.getRandomValues(new Uint8Array(20));
  return '0x' + toHex(bytes);
}

/** Generates a fresh ECDH (P-256) keypair for a new identity. */
export async function generateIdentityKeyPair() {
  const keyPair = await crypto.subtle.generateKey(
    { name: 'ECDH', namedCurve: EC_CURVE },
    true, // extractable, so we can persist it
    ['deriveBits'],
  );
  const publicKeyRaw = await crypto.subtle.exportKey('raw', keyPair.publicKey);
  const privateKeyJwk = await crypto.subtle.exportKey('jwk', keyPair.privateKey);
  return {
    publicKeyHex: '0x' + toHex(new Uint8Array(publicKeyRaw)),
    privateKeyJwk, // store this (as JSON) in IndexedDB; never send it anywhere
  };
}

async function importPublicKeyFromHex(publicKeyHex) {
  const raw = fromHex(publicKeyHex);
  return crypto.subtle.importKey('raw', raw, { name: 'ECDH', namedCurve: EC_CURVE }, true, []);
}

async function importPrivateKeyFromJwk(jwk) {
  return crypto.subtle.importKey('jwk', jwk, { name: 'ECDH', namedCurve: EC_CURVE }, true, [
    'deriveBits',
  ]);
}

// ---------------------------------------------------------------------
// AES session key + ECIES-style wrapping
// ---------------------------------------------------------------------

/** Generates a fresh random 256-bit AES key for one document. */
export function generateAesKeyBytes() {
  return crypto.getRandomValues(new Uint8Array(32));
}

async function deriveAesGcmKeyFromSharedSecret(sharedSecretBits) {
  const hkdfKey = await crypto.subtle.importKey('raw', sharedSecretBits, 'HKDF', false, [
    'deriveKey',
  ]);
  return crypto.subtle.deriveKey(
    { name: 'HKDF', hash: 'SHA-256', salt: new Uint8Array(0), info: HKDF_INFO },
    hkdfKey,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

/**
 * Wraps a raw AES key so only the holder of the receiver's ECDH private
 * key can recover it. Output layout:
 *   ephemeralPublicKey(65 bytes, uncompressed P-256) || iv(12) || ciphertext+tag
 */
export async function wrapAesKey(aesKeyBytes, receiverPublicKeyHex) {
  const receiverPublicKey = await importPublicKeyFromHex(receiverPublicKeyHex);

  const ephemeral = await crypto.subtle.generateKey(
    { name: 'ECDH', namedCurve: EC_CURVE },
    true,
    ['deriveBits'],
  );
  const ephemeralPublicRaw = new Uint8Array(
    await crypto.subtle.exportKey('raw', ephemeral.publicKey),
  );

  const sharedBits = await crypto.subtle.deriveBits(
    { name: 'ECDH', public: receiverPublicKey },
    ephemeral.privateKey,
    256,
  );
  const aesGcmKey = await deriveAesGcmKeyFromSharedSecret(sharedBits);

  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, aesGcmKey, aesKeyBytes),
  );

  return concatBytes([ephemeralPublicRaw, iv, ciphertext]);
}

/** Reverses wrapAesKey using our own ECDH private key (as a JWK). */
export async function unwrapAesKey(wrappedBytes, ownPrivateKeyJwk) {
  if (wrappedBytes.length < 65 + 12 + 16) {
    throw new Error('Wrapped key payload is too short / corrupted.');
  }
  const ephemeralPublicRaw = wrappedBytes.slice(0, 65);
  const iv = wrappedBytes.slice(65, 65 + 12);
  const ciphertext = wrappedBytes.slice(65 + 12);

  const ephemeralPublicKey = await crypto.subtle.importKey(
    'raw',
    ephemeralPublicRaw,
    { name: 'ECDH', namedCurve: EC_CURVE },
    true,
    [],
  );
  const ownPrivateKey = await importPrivateKeyFromJwk(ownPrivateKeyJwk);

  const sharedBits = await crypto.subtle.deriveBits(
    { name: 'ECDH', public: ephemeralPublicKey },
    ownPrivateKey,
    256,
  );
  const aesGcmKey = await deriveAesGcmKeyFromSharedSecret(sharedBits);

  try {
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, aesGcmKey, ciphertext);
    return new Uint8Array(plain);
  } catch (e) {
    throw new Error('Key unwrap failed authentication — wrong key or tampered payload.');
  }
}

// ---------------------------------------------------------------------
// Document encryption — AES-256-GCM (authenticated)
// ---------------------------------------------------------------------

/** Encrypts document bytes. Output layout: iv(12) || ciphertext+tag. */
export async function encryptDocument(plaintextBytes, aesKeyBytes) {
  const key = await crypto.subtle.importKey('raw', aesKeyBytes, 'AES-GCM', false, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, plaintextBytes),
  );
  return concatBytes([iv, ciphertext]);
}

/**
 * Decrypts document bytes. Throws if the GCM authentication tag doesn't
 * verify — this is the tamper-detection check at the crypto layer (in
 * addition to the CID check the backend already does against the chain).
 */
export async function decryptDocument(payloadBytes, aesKeyBytes) {
  if (payloadBytes.length < 12 + 16) {
    throw new Error('Ciphertext payload is too short / corrupted.');
  }
  const iv = payloadBytes.slice(0, 12);
  const ciphertext = payloadBytes.slice(12);
  const key = await crypto.subtle.importKey('raw', aesKeyBytes, 'AES-GCM', false, ['decrypt']);
  try {
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, key, ciphertext);
    return new Uint8Array(plain);
  } catch (e) {
    throw new Error('Document decryption failed — ciphertext was tampered with or the key is wrong.');
  }
}

// ---------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------

function toHex(bytes) {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function fromHex(hex) {
  const clean = hex.startsWith('0x') ? hex.slice(2) : hex;
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(clean.substr(i * 2, 2), 16);
  }
  return out;
}

function concatBytes(chunks) {
  const total = chunks.reduce((sum, c) => sum + c.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.length;
  }
  return out;
}

export function bytesToBase64(bytes) {
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

export function base64ToBytes(base64) {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

// ---------------------------------------------------------------------
// Key backup: the private key, encrypted with a key derived from the
// user's password (PBKDF2 → AES-256-GCM). Encrypted here in the browser;
// the server only ever stores the opaque blob and can't read it.
// ---------------------------------------------------------------------

const BACKUP_ITERATIONS = 310000;

async function deriveBackupKey(password, salt, iterations) {
  const material = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveKey']);
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', salt, iterations, hash: 'SHA-256' },
    material,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

export async function encryptKeyBackup(privateKeyJwk, password) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await deriveBackupKey(password, salt, BACKUP_ITERATIONS);
  const ct = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(JSON.stringify(privateKeyJwk))),
  );
  return JSON.stringify({ v: 1, iter: BACKUP_ITERATIONS, salt: bytesToBase64(salt), iv: bytesToBase64(iv), ct: bytesToBase64(ct) });
}

/** Returns the private key JWK, or throws if the password is wrong. */
export async function decryptKeyBackup(blob, password) {
  const b = JSON.parse(blob);
  const key = await deriveBackupKey(password, base64ToBytes(b.salt), b.iter);
  const pt = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: base64ToBytes(b.iv) }, key, base64ToBytes(b.ct));
  return JSON.parse(new TextDecoder().decode(pt));
}
