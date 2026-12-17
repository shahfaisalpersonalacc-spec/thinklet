// Account rules shared by /api/login and /api/auth: email + password checks
// and the 6-digit email codes (verify email / reset password).
import { CODE_MINUTES, CODE_TRIES, hashCode, newCode, sameText } from './auth.js';
import { HttpError, str } from './http.js';
import { sendCode } from './mail.js';

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const RESEND_SECONDS = 60;

export function emailOf(raw) {
  const email = str(raw, 'Email', 254, { required: true }).trim().toLowerCase();
  if (!EMAIL.test(email)) throw new HttpError(400, 'Enter a valid email address.');
  return email;
}

const USERNAME = /^[a-zA-Z0-9_.]{3,20}$/;

/** 3-20 letters, numbers, _ or . (no @, so it can't look like an email). */
export function usernameOf(raw) {
  const name = str(raw, 'Username', 40, { required: true }).trim();
  if (!USERNAME.test(name)) {
    throw new HttpError(400, 'Username: 3-20 letters, numbers, _ or . (no spaces).');
  }
  return name;
}

export function newPasswordOf(raw) {
  const password = str(raw, 'Password', 200, { required: true });
  if (password.length < 8) throw new HttpError(400, 'Use at least 8 characters for the password.');
  return password;
}

/**
 * Creates and emails a new code. A code asked for again within a minute
 * isn't resent: [quiet] skips silently, otherwise it's a 429.
 */
export async function issueCode(repo, email, purpose, { quiet = false } = {}) {
  const last = await repo.getCode(email, purpose);
  if (last && Date.now() - new Date(last.created_at).getTime() < RESEND_SECONDS * 1000) {
    if (quiet) return;
    throw new HttpError(429, 'We just sent a code. Wait a minute before asking again.');
  }
  const code = newCode();
  await repo.saveCode({
    email,
    purpose,
    code_hash: hashCode(email, code),
    expires_at: new Date(Date.now() + CODE_MINUTES * 60 * 1000),
  });
  await sendCode(email, code, purpose);
}

/** Checks a code; on success it's used up. Wrong guesses are counted. */
export async function useCode(repo, email, purpose, rawCode) {
  const code = str(rawCode, 'Code', 12, { required: true }).replace(/\s/g, '');
  const saved = await repo.getCode(email, purpose);
  if (!saved || new Date(saved.expires_at) < new Date() || saved.attempts >= CODE_TRIES) {
    throw new HttpError(400, 'That code has expired. Ask for a new one.', 'expired');
  }
  if (!sameText(hashCode(email, code), saved.code_hash)) {
    await repo.bumpCodeAttempts(email, purpose);
    throw new HttpError(400, 'Wrong code. Check the email and try again.');
  }
  await repo.deleteCode(email, purpose);
}
