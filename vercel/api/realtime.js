// GET  /api/realtime                          -> how to connect ({enabled:false} when off)
// POST /api/realtime {socket_id, channel_name} -> {auth} to join the private channel
import { requireAuth } from '../lib/auth.js';
import { HttpError, body, route, str } from '../lib/http.js';
import {
  FEED_CHANNEL,
  channelAuth,
  channelFor,
  clientConfig,
  realtimeEnabled,
} from '../lib/realtime.js';

export default route({
  GET: async (req) => {
    return clientConfig(requireAuth(req));
  },

  POST: async (req) => {
    const uid = requireAuth(req);
    if (!realtimeEnabled()) throw new HttpError(404, 'Live sync is not set up.');
    const b = body(req);
    const socketId = str(b.socket_id, 'Socket id', 50, { required: true });
    if (!/^\d+\.\d+$/.test(socketId)) throw new HttpError(400, 'Bad socket id.');
    // Your own channel, or the shared Home wall; never someone else's.
    const channel = b.channel_name;
    if (channel !== channelFor(uid) && channel !== FEED_CHANNEL) {
      throw new HttpError(403, 'Not your channel.');
    }
    return { auth: channelAuth(socketId, channel) };
  },
});
