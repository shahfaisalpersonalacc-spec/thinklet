// POST /api/login {email, password} -> {token, expiresAt}
// "email" may be the email or the username.
// An unconfirmed account gets 403 {code: 'unverified'} and a fresh code.
// The original single login (APP_USERNAME / APP_PASSWORD) still works: the
// first time, it becomes a real account that keeps all the old data.
import { issueCode, usernameOf } from '../lib/accounts.js';
import { checkPassword, hashPassword, legacyAccount, sameText, signToken } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, route, str } from '../lib/http.js';

const WRONG_DELAY_MS = 800; // slows down password guessing
// Compared against when there's no such user, so both cases take as long.
const DUMMY_HASH = hashPassword('not-a-real-password');

/**
 * APP_EMAIL set: the owner's account (made from the old username) signs in
 * with that email from now on, keeping its password and all its data.
 */
/** The owner's old username, if it's a valid username (else none). */
function ownerName(legacy) {
  try {
    return usernameOf(legacy.username);
  } catch {
    return null;
  }
}

/** Older owner account without a username: give it the old username. */
async function nameOwner(repo, legacy, user) {
  const name = ownerName(legacy);
  const owner =
    sameText(user.email, legacy.username) ||
    (legacy.email !== null && sameText(user.email.toLowerCase(), legacy.email));
  if (!name || !owner || user.username) return;
  if (await repo.findUserByUsername(name)) return;
  await repo.updateUser(user.id, { username: name });
}

async function moveOwnerToEmail(repo, legacy) {
  const old = await repo.findUserByEmail(legacy.username);
  if (!old || old.email.toLowerCase() === legacy.email) return;
  if (await repo.findUserByEmail(legacy.email)) return; // email already has an account
  await repo.updateUser(old.id, { email: legacy.email, verified: true });
}

export default route({
  POST: async (req) => {
    const b = body(req);
    const login = str(b.email ?? b.username, 'Email', 254, { required: true }).trim();
    const password = str(b.password, 'Password', 200, { required: true });
    const repo = getRepo();

    const legacy = legacyAccount();
    if (legacy?.email) await moveOwnerToEmail(repo, legacy);

    // No @: a username (older accounts may only have the email).
    let user = login.includes('@') ? null : await repo.findUserByUsername(login);
    user ??= await repo.findUserByEmail(login);
    // The old username still finds the owner's account once it has an email.
    if (!user && legacy?.email && sameText(login, legacy.username)) {
      user = await repo.findUserByEmail(legacy.email);
    }
    if (!user && legacy && sameText(password, legacy.password)) {
      const isOwner =
        sameText(login, legacy.username) ||
        (legacy.email !== null && sameText(login.toLowerCase(), legacy.email));
      if (isOwner) {
        user = await repo.createUser({
          email: legacy.email ?? legacy.username,
          username: ownerName(legacy),
          password_hash: hashPassword(password),
          verified: true,
        });
        await repo.claimLegacy(user.id);
      }
    }
    const ok = checkPassword(password, user?.password_hash ?? DUMMY_HASH) && user;
    if (!ok) {
      await new Promise((r) => setTimeout(r, WRONG_DELAY_MS));
      throw new HttpError(401, 'Wrong username, email or password.');
    }
    if (!user.verified) {
      await issueCode(repo, user.email, 'verify', { quiet: true });
      throw new HttpError(
        403,
        'Confirm your email first. We sent you a code.',
        'unverified',
        { email: user.email }, // signed in by username: where the code went
      );
    }
    if (legacy) await nameOwner(repo, legacy, user);
    return signToken(user.id);
  },
});
