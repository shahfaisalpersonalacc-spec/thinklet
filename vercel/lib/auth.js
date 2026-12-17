// Accounts: scrypt password hashes, 6-digit email codes, and signed tokens.
// A token is base64url(JSON {sub, exp}) + "." + base64url(HMAC-SHA256),
// keyed with AUTH_SECRET; sub is the user's id. No database needed to check one.

import {
  createHash,
  createHmac,
  randomBytes,
  randomInt,
  scryptSync,
  timingSafeEqual,
} from 'node:crypto';
import { HttpError } from './http.js';

export const TOKEN_DAYS = 30;

function secret() {
  const s = process.env.AUTH_SECRET;
  if (!s || s.length < 16) {
    throw new HttpError(500, 'Server login is not configured (AUTH_SECRET).');
  }
  return s;
}

const b64 = (buf) => Buffer.from(buf).toString('base64url');
const sign = (data) => createHmac('sha256', secret()).update(data).digest();

/** Equal-time string compare, so timing can't reveal how much matched.
 *  Hashing first makes both sides the same length. */
export function sameText(a, b) {
  const h = (s) => createHash('sha256').update(String(s)).digest();
  return timingSafeEqual(h(a), h(b));
}

export function signToken(sub, now = Date.now()) {
  const exp = now + TOKEN_DAYS * 24 * 60 * 60 * 1000;
  const payload = b64(JSON.stringify({ sub, exp }));
  return { token: `${payload}.${b64(sign(payload))}`, expiresAt: exp };
}

/** The token's user, or null if it's malformed, tampered or expired. */
export function verifyToken(token, now = Date.now()) {
  if (typeof token !== 'string') return null;
  const [payload, mac, extra] = token.split('.');
  if (!payload || !mac || extra !== undefined) return null;
  const expected = sign(payload);
  const given = Buffer.from(mac, 'base64url');
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) {
    return null;
  }
  try {
    const { sub, exp } = JSON.parse(Buffer.from(payload, 'base64url').toString());
    return typeof sub === 'string' && typeof exp === 'number' && exp > now ? sub : null;
  } catch {
    return null;
  }
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** The signed-in user's id; throws 401 unless the request carries a valid
 *  "Bearer <token>" (tokens from before accounts don't name a user id). */
export function requireAuth(req) {
  const h = req.headers?.authorization ?? '';
  const user = h.startsWith('Bearer ') ? verifyToken(h.slice(7)) : null;
  if (!user || !UUID.test(user)) throw new HttpError(401, 'Please sign in again.');
  return user;
}

/** The original one-account login from before accounts (APP_USERNAME /
 *  APP_PASSWORD), or null. Signing in with it the first time makes it a real
 *  account that keeps all the old notes and history. */
export function legacyAccount() {
  const username = process.env.APP_USERNAME;
  const password = process.env.APP_PASSWORD;
  // APP_EMAIL: the owner's real email; their account signs in with it.
  const email = process.env.APP_EMAIL?.trim().toLowerCase() || null;
  return username && password ? { username, password, email } : null;
}

// ---------------------------------------------------------------- passwords

const SCRYPT = { N: 16384, r: 8, p: 1 };

/** "scrypt$<salt>$<hash>" (base64url). */
export function hashPassword(password) {
  const salt = randomBytes(16);
  const hash = scryptSync(password, salt, 32, SCRYPT);
  return ['scrypt', b64(salt), b64(hash)].join('$');
}

export function checkPassword(password, stored) {
  const [kind, salt, hash] = String(stored).split('$');
  if (kind !== 'scrypt' || !salt || !hash) return false;
  const want = Buffer.from(hash, 'base64url');
  const got = scryptSync(password, Buffer.from(salt, 'base64url'), want.length, SCRYPT);
  return timingSafeEqual(got, want);
}

// -------------------------------------------------------------- email codes

export const CODE_MINUTES = 15;
export const CODE_TRIES = 5;

/** A random 6-digit code (leading zeros kept). */
export const newCode = () => String(randomInt(0, 1_000_000)).padStart(6, '0');

/** Codes are stored hashed (with the email), like passwords. */
export const hashCode = (email, code) =>
  createHmac('sha256', secret()).update(`${String(email).toLowerCase()}:${code}`).digest('hex');
