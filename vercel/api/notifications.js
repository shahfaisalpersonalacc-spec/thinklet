// The signed-in user's notifications (someone mentioned them in a post).
// Each one is deleted 24 hours after it arrives.
// GET  /api/notifications              -> {notifications, unread}
// POST /api/notifications?action=read  mark all as read
import { requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, route } from '../lib/http.js';

export default route({
  GET: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    await repo.purgeOldNotifications();
    const list = await repo.listNotifications(uid);
    return {
      notifications: list.map(({ user_id, ...n }) => n),
      unread: list.filter((n) => !n.read).length,
    };
  },

  POST: async (req) => {
    const uid = requireAuth(req);
    if (req.query?.action !== 'read') throw new HttpError(400, 'Unknown action.');
    await getRepo().markNotificationsRead(uid);
    return { ok: true };
  },
});
