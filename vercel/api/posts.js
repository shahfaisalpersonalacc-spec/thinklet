// The Home wall: short text posts every signed-in user can see.
// GET    /api/posts?before=<iso>   newest first, 50 at a time (last 30 days only)
//        &search=text              only posts whose text or author has it
// POST   /api/posts {body}         share a post, up to 5000 chars (1 per 10 s)
// DELETE /api/posts?id=…           your own post (the owner can delete any)
// New and deleted posts are announced live to everyone ("posts").
import { legacyAccount, requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, id, route, str } from '../lib/http.js';
import { mentionsIn, preview } from '../lib/mentions.js';
import { announce, announcing, channelFor, socketIdOf } from '../lib/realtime.js';

const MAX_LENGTH = 5000; // room for code and curl commands
const WAIT_SECONDS = 10;

/** Shown as the author: the username, else the part of the email before "@"
 *  (never the whole address, so other users don't see anyone's email). */
const authorOf = (user) => user.username || user.email.split('@')[0] || 'someone';

/** The app's owner (the original login) may delete any post. */
function isOwner(user) {
  const legacy = legacyAccount();
  if (!legacy || !user) return false;
  const email = user.email.toLowerCase();
  return email === legacy.username.toLowerCase() || email === legacy.email;
}

/** Each user @mentioned in the post (not the author) gets a notification. */
async function notifyMentioned(repo, req, uid, post, text) {
  const names = mentionsIn(text).slice(0, 20);
  if (!names.length) return;
  const body = preview(text);
  for (const u of await repo.findUsersByUsernames(names)) {
    if (u.id === uid) continue;
    await repo.addNotification(u.id, { actor: post.author, post_id: post.id, body });
    await announce('notifications', socketIdOf(req), channelFor(u.id));
  }
}

export default route(
  announcing(
    'posts',
    {
      GET: async (req) => {
        const uid = requireAuth(req);
        const repo = getRepo();
        const before = req.query?.before;
        if (before !== undefined && Number.isNaN(Date.parse(before))) {
          throw new HttpError(400, 'Bad date.');
        }
        const search = str(req.query?.search ?? '', 'Search', 100).trim();
        await repo.purgeOldPosts(); // the wall keeps 30 days of posts
        const owner = isOwner(await repo.getUser(uid));
        const posts = await repo.listPosts(50, before, search);
        return {
          posts: posts.map(({ user_id, ...p }) => ({
            ...p,
            mine: user_id === uid,
            can_delete: user_id === uid || owner,
          })),
        };
      },

      POST: async (req) => {
        const uid = requireAuth(req);
        const repo = getRepo();
        const raw = str(body(req).body, 'Post', MAX_LENGTH, { required: true });
        // One line: trimmed. Several (code, curl): indentation is kept; only
        // blank lines before and spaces after are dropped.
        const text = raw.includes('\n') ? raw.replace(/^(\s*\n)+/, '').trimEnd() : raw.trim();
        if (!text.trim()) throw new HttpError(400, 'Write something to share.');
        const last = await repo.lastPost(uid);
        if (last && Date.now() - new Date(last.created_at).getTime() < WAIT_SECONDS * 1000) {
          throw new HttpError(429, 'Wait a few seconds before posting again.');
        }
        const user = await repo.getUser(uid);
        if (!user) throw new HttpError(401, 'Please sign in again.');
        const { user_id: _, ...post } = await repo.createPost(uid, authorOf(user), text);
        await notifyMentioned(repo, req, uid, post, text);
        return { post: { ...post, mine: true, can_delete: true } };
      },

      DELETE: async (req) => {
        const uid = requireAuth(req);
        const repo = getRepo();
        const anyone = isOwner(await repo.getUser(uid));
        if (!(await repo.deletePost(uid, id(req.query?.id), { anyone }))) {
          throw new HttpError(404, 'Post not found.');
        }
        return { ok: true };
      },
    },
    { feed: true },
  ),
);
