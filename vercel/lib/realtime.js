// Live sync through Pusher Channels (a hosted WebSocket service; Vercel
// functions can't hold sockets open themselves). The server announces
// "something changed" on the user's own private channel; their open apps
// reload that part.
// Without the PUSHER_* env vars it's simply off and the app works as before.
//
// Protocol: https://pusher.com/docs/channels/library_auth_reference/
import { createHash, createHmac } from 'node:crypto';
import { requireAuth } from './auth.js';

/** Each user's own private channel. */
export const channelFor = (uid) => `private-thinklet-${uid}`;

/** The Home wall: every signed-in user listens here for new posts. */
export const FEED_CHANNEL = 'private-thinklet-feed';

function env() {
  const { PUSHER_APP_ID: appId, PUSHER_KEY: key, PUSHER_SECRET: secret } = process.env;
  const cluster = process.env.PUSHER_CLUSTER || 'mt1';
  return appId && key && secret ? { appId, key, secret, cluster } : null;
}

export const realtimeEnabled = () => env() !== null;

/** What the app needs to open the socket (never the secret). */
export function clientConfig(uid) {
  const e = env();
  return e
    ? {
        enabled: true,
        key: e.key,
        cluster: e.cluster,
        channel: channelFor(uid),
        feed: FEED_CHANNEL,
      }
    : { enabled: false };
}

const hmac = (secret, text) => createHmac('sha256', secret).update(text).digest('hex');

/** "key:signature" that lets [socketId] join a private channel. */
export function channelAuth(socketId, channel, e = env()) {
  return `${e.key}:${hmac(e.secret, `${socketId}:${channel}`)}`;
}

/** Signed query string for POST /apps/:id/events (Pusher REST auth 1.0). */
export function signedEventsQuery(body, timestamp, e = env()) {
  const params = {
    auth_key: e.key,
    auth_timestamp: String(timestamp),
    auth_version: '1.0',
    body_md5: createHash('md5').update(body).digest('hex'),
  };
  const query = Object.keys(params)
    .sort()
    .map((k) => `${k}=${params[k]}`)
    .join('&');
  const signature = hmac(e.secret, `POST\n/apps/${e.appId}/events\n${query}`);
  return `${query}&auth_signature=${signature}`;
}

/**
 * Tells the apps listening on [channel] that [event] happened ("notes",
 * "history", "posts"). [socketId]: the app that made the change, which
 * already knows. Never throws: a missed live update must not fail the save.
 */
export async function announce(event, socketId, channel, { fetchImpl = fetch } = {}) {
  const e = env();
  if (!e) return;
  const payload = { name: event, channels: [channel], data: '{}' };
  if (typeof socketId === 'string' && /^\d+\.\d+$/.test(socketId)) {
    payload.socket_id = socketId;
  }
  const body = JSON.stringify(payload);
  const query = signedEventsQuery(body, Math.floor(Date.now() / 1000), e);
  try {
    await fetchImpl(`https://api-${e.cluster}.pusher.com/apps/${e.appId}/events?${query}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body,
    });
  } catch (err) {
    console.error('realtime announce failed', err);
  }
}

/** The app's socket id, sent as X-Socket-Id on its API calls. */
export const socketIdOf = (req) => req.headers?.['x-socket-id'];

/**
 * Wraps a route's handlers so every successful change (anything but GET)
 * announces [event]: to the user's own apps, or with [feed] to everyone.
 */
export function announcing(event, methods, { feed = false } = {}) {
  return Object.fromEntries(
    Object.entries(methods).map(([method, fn]) => [
      method,
      method === 'GET'
        ? fn
        : async (req, res) => {
            const out = await fn(req, res);
            const channel = feed ? FEED_CHANNEL : channelFor(requireAuth(req));
            await announce(event, socketIdOf(req), channel);
            return out;
          },
    ]),
  );
}
