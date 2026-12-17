// The signed-in user's profile.
// GET   /api/me               -> {username, email}
// PATCH /api/me {username}    change the username (also renames their posts)
// A rename is announced on the wall's channel so everyone's wall refreshes.
import { usernameOf } from '../lib/accounts.js';
import { legacyAccount, requireAuth, sameText } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, route } from '../lib/http.js';
import { announcing } from '../lib/realtime.js';

const profile = (u) => ({ username: u.username ?? null, email: u.email });

async function me(req) {
  const user = await getRepo().getUser(requireAuth(req));
  if (!user) throw new HttpError(401, 'Sign in again.');
  return user;
}

export default route(
  announcing(
    'posts',
    {
      GET: async (req) => profile(await me(req)),

      PATCH: async (req) => {
        const user = await me(req);
        const username = usernameOf(body(req).username);
        const repo = getRepo();
        const taken = await repo.findUserByUsername(username);
        // The original login's name stays reserved for the owner.
        const legacy = legacyAccount();
        const owner =
          legacy &&
          (sameText(user.email, legacy.username) ||
            (legacy.email !== null && sameText(user.email.toLowerCase(), legacy.email)));
        const reserved = legacy && !owner && sameText(username, legacy.username);
        if ((taken && taken.id !== user.id) || reserved) {
          throw new HttpError(409, 'That username is taken. Try another.', 'username_taken');
        }
        const updated = await repo.updateUser(user.id, { username });
        await repo.renamePostAuthor(user.id, username);
        return profile(updated);
      },
    },
    { feed: true },
  ),
);
