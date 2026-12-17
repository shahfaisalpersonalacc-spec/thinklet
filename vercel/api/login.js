// POST /api/login {email, password} -> {token, expiresAt}
// An unconfirmed account gets 403 {code: 'unverified'} and a fresh code.
// The original single login (APP_USERNAME / APP_PASSWORD) still works: the
// first time, it becomes a real account that keeps all the old data.
import { issueCode } from '../lib/accounts.js';
import { checkPassword, hashPassword, legacyAccount, sameText, signToken } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, route, str } from '../lib/http.js';

const WRONG_DELAY_MS = 800; // slows down password guessing
// Compared against when there's no such user, so both cases take as long.
const DUMMY_HASH = hashPassword('not-a-real-password');

export default route({
  POST: async (req) => {
    const b = body(req);
    const login = str(b.email ?? b.username, 'Email', 254, { required: true }).trim();
    const password = str(b.password, 'Password', 200, { required: true });
    const repo = getRepo();

    let user = await repo.findUserByEmail(login);
    if (!user) {
      const legacy = legacyAccount();
      if (legacy && sameText(login, legacy.username) && sameText(password, legacy.password)) {
        user = await repo.createUser({
          email: legacy.username,
          password_hash: hashPassword(password),
          verified: true,
        });
        await repo.claimLegacy(user.id);
      }
    }
    const ok = checkPassword(password, user?.password_hash ?? DUMMY_HASH) && user;
    if (!ok) {
      await new Promise((r) => setTimeout(r, WRONG_DELAY_MS));
      throw new HttpError(401, 'Wrong email or password.');
    }
    if (!user.verified) {
      await issueCode(repo, user.email, 'verify', { quiet: true });
      throw new HttpError(
        403,
        'Confirm your email first. We sent you a code.',
        'unverified',
      );
    }
    return signToken(user.id);
  },
});
