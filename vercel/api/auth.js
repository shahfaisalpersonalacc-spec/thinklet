// Accounts, by action:
// POST /api/auth?action=register {username, email, password} -> {ok}  (emails a code)
// POST /api/auth?action=verify   {email, code}          -> {token, expiresAt}
// POST /api/auth?action=resend   {email, purpose}       -> {ok}  (verify | reset)
// POST /api/auth?action=forgot   {email}                -> {ok}  (emails a reset code)
// POST /api/auth?action=reset    {email, code, password} -> {token, expiresAt}
// "ok" answers don't say whether an email has an account.
import { emailOf, issueCode, newPasswordOf, useCode, usernameOf } from '../lib/accounts.js';
import { hashPassword, legacyAccount, sameText, signToken } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, route } from '../lib/http.js';

const actions = {
  async register(repo, b) {
    const username = usernameOf(b.username);
    const email = emailOf(b.email);
    const password_hash = hashPassword(newPasswordOf(b.password));
    const user = await repo.findUserByEmail(email);
    // The original login's name is reserved for it (it becomes an account
    // the first time it signs in).
    const legacy = legacyAccount();
    const reserved =
      legacy &&
      (sameText(email, legacy.username.toLowerCase()) ||
        (legacy.email !== null && sameText(email, legacy.email)));
    if (user?.verified || reserved) {
      throw new HttpError(409, 'There is already an account with this email. Sign in instead.');
    }
    const taken = await repo.findUserByUsername(username);
    if ((taken && taken.id !== user?.id) || (legacy && sameText(username, legacy.username))) {
      throw new HttpError(409, 'That username is taken. Try another.', 'username_taken');
    }
    if (user) {
      await repo.updateUser(user.id, { password_hash, username }); // signing up again
    } else {
      await repo.createUser({ email, username, password_hash, verified: false });
    }
    await issueCode(repo, email, 'verify', { quiet: true });
    return { ok: true };
  },

  async verify(repo, b) {
    const email = emailOf(b.email);
    const user = await repo.findUserByEmail(email);
    if (!user) throw new HttpError(400, 'That code has expired. Ask for a new one.', 'expired');
    await useCode(repo, email, 'verify', b.code);
    await repo.updateUser(user.id, { verified: true });
    return signToken(user.id);
  },

  async resend(repo, b) {
    const email = emailOf(b.email);
    const purpose = b.purpose === 'reset' ? 'reset' : 'verify';
    const user = await repo.findUserByEmail(email);
    if (user && (purpose === 'reset' || !user.verified)) {
      await issueCode(repo, email, purpose);
    }
    return { ok: true };
  },

  async forgot(repo, b) {
    const email = emailOf(b.email);
    const user = await repo.findUserByEmail(email);
    if (user) await issueCode(repo, email, 'reset', { quiet: true });
    return { ok: true };
  },

  async reset(repo, b) {
    const email = emailOf(b.email);
    const password = newPasswordOf(b.password);
    const user = await repo.findUserByEmail(email);
    if (!user) throw new HttpError(400, 'That code has expired. Ask for a new one.', 'expired');
    await useCode(repo, email, 'reset', b.code);
    // The code came to this inbox, so the email is confirmed too.
    await repo.updateUser(user.id, { password_hash: hashPassword(password), verified: true });
    return signToken(user.id);
  },
};

export default route({
  POST: async (req) => {
    const name = req.query?.action;
    const action = Object.hasOwn(actions, name ?? '') ? actions[name] : null;
    if (!action) throw new HttpError(400, 'Unknown action.');
    return action(getRepo(), body(req));
  },
});
