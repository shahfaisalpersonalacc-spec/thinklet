// GET  /api/realtime                          -> how to connect ({enabled:false} when off)
// POST /api/realtime {socket_id, channel_name} -> {auth} to join the private channel
import { requireAuth } from '../lib/auth.js';
import { HttpError, body, route, str } from '../lib/http.js';
import { CHANNEL, channelAuth, clientConfig, realtimeEnabled } from '../lib/realtime.js';

export default route({
  GET: async (req) => {
    requireAuth(req);
    return clientConfig();
  },

  POST: async (req) => {
    requireAuth(req);
    if (!realtimeEnabled()) throw new HttpError(404, 'Live sync is not set up.');
    const b = body(req);
    const socketId = str(b.socket_id, 'Socket id', 50, { required: true });
    if (!/^\d+\.\d+$/.test(socketId)) throw new HttpError(400, 'Bad socket id.');
    if (b.channel_name !== CHANNEL) throw new HttpError(403, 'Not your channel.');
    return { auth: channelAuth(socketId, CHANNEL) };
  },
});
