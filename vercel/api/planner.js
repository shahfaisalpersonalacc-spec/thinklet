// The planner: tasks, events, habits, goals, lists and focus sessions. One
// route for all of them, told apart by `kind` (see lib/planner.js).
//
// GET    /api/planner                      everything the user has
// POST   /api/planner {items: [{id?, kind, …}]}   create, up to 50 at once
// PATCH  /api/planner?id=… {…}             change fields; null removes one
// DELETE /api/planner?id=…
import { randomUUID } from 'node:crypto';
import { requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, id, route } from '../lib/http.js';
import { checkItem } from '../lib/planner.js';
import { announcing } from '../lib/realtime.js';

const BATCH = 50;
/** Far above real use; these stop a runaway script filling the database. */
const MAX_SENT = 5000;
const MAX_TOTAL = 20000; // with what's too old to be sent (see db.js)

const out = (row) => ({
  ...row.data,
  id: row.id,
  kind: row.kind,
  created_at: row.created_at,
  updated_at: row.updated_at,
});

// Changes are announced live ("planner") to the user's other open apps.
export default route(announcing('planner', {
  GET: async (req) => {
    const uid = requireAuth(req);
    return { items: (await getRepo().listPlanner(uid)).map(out) };
  },

  POST: async (req) => {
    const uid = requireAuth(req);
    const { items } = body(req);
    if (!Array.isArray(items) || items.length === 0) {
      throw new HttpError(400, 'Nothing to add.');
    }
    if (items.length > BATCH) throw new HttpError(400, `Add at most ${BATCH} at a time.`);
    // Everything is checked before anything is saved: all of it or none of it.
    const rows = items.map((item) => {
      if (item === null || typeof item !== 'object') throw new HttpError(400, 'Nothing to add.');
      const { id: given, kind, ...data } = item;
      return { id: given === undefined ? randomUUID() : id(given), kind, data: checkItem(kind, data) };
    });
    const repo = getRepo();
    const { total, sent } = await repo.countPlanner(uid);
    if (sent + rows.length > MAX_SENT || total + rows.length > MAX_TOTAL) {
      throw new HttpError(409, 'Your planner is full. Delete some old things first.');
    }
    return { items: (await repo.addPlanner(uid, rows)).map(out) };
  },

  PATCH: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    const itemId = id(req.query?.id);
    const row = await repo.getPlanner(uid, itemId);
    if (!row) throw new HttpError(404, 'That was deleted.');
    const patch = checkItem(row.kind, body(req), { patch: true });
    const saved = await repo.updatePlanner(uid, itemId, patch);
    if (!saved) throw new HttpError(404, 'That was deleted.');
    return { item: out(saved) };
  },

  DELETE: async (req) => {
    const uid = requireAuth(req);
    if (!(await getRepo().deletePlanner(uid, id(req.query?.id)))) {
      throw new HttpError(404, 'That was already deleted.');
    }
    return { ok: true };
  },
}));
