// GET    /api/history?limit=100   newest first (entries over 30 days old are deleted)
// POST   /api/history {kind, before, after}
// DELETE /api/history?id=…        one entry
// DELETE /api/history?all=1       everything
import { requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, id, route, str } from '../lib/http.js';
import { announcing } from '../lib/realtime.js';

// Changes are announced live ("history") to the user's other open apps.
export default route(announcing('history', {
  GET: async (req) => {
    const uid = requireAuth(req);
    const limit = Math.min(Math.max(Number(req.query?.limit) || 100, 1), 500);
    const repo = getRepo();
    await repo.purgeOldHistory(); // history is kept for 30 days
    return { history: await repo.listHistory(uid, limit) };
  },

  POST: async (req) => {
    const uid = requireAuth(req);
    const b = body(req);
    const entry = await getRepo().addHistory(uid, {
      kind: str(b.kind, 'Kind', 100, { required: true }),
      before: str(b.before, 'Original text', 50000, { required: true }),
      after: str(b.after, 'Result', 50000, { required: true }),
    });
    return { entry };
  },

  DELETE: async (req) => {
    const uid = requireAuth(req);
    if (req.query?.all === '1') {
      await getRepo().clearHistory(uid);
      return { ok: true };
    }
    if (!(await getRepo().deleteHistory(uid, id(req.query?.id)))) {
      throw new HttpError(404, 'Entry not found.');
    }
    return { ok: true };
  },
}));
