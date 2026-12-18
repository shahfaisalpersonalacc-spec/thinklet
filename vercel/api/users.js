// GET /api/users?q=sa -> {users: [{username}]}  usernames starting with q,
// for the @mention list (8 at most; you aren't listed).
import { requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, route } from '../lib/http.js';

export default route({
  GET: async (req) => {
    const uid = requireAuth(req);
    const q = String(req.query?.q ?? '').trim().replace(/^@/, '');
    if (!/^[A-Za-z0-9_.]{0,20}$/.test(q)) throw new HttpError(400, 'Bad search.');
    const users = await getRepo().searchUsers(q, uid, 8);
    return { users: users.map((u) => ({ username: u.username })) };
  },
});
