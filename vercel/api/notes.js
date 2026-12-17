// GET    /api/notes?view=all|pinned|archive|trash&tag=…&folder=<id>&q=…&sort=edited|created
// POST   /api/notes {fields}              create (same source_key -> existing note)
// POST   /api/notes?action=trash&id=…     move to trash
// POST   /api/notes?action=restore&id=…   back out of trash
// PATCH  /api/notes?id=… {fields}         change some fields
// DELETE /api/notes?id=…                  delete forever (only from trash)
import { requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, bool, id, route, str } from '../lib/http.js';
import { announcing } from '../lib/realtime.js';

export const COLORS = [
  'none', 'lime', 'mint', 'teal', 'blue', 'indigo', 'purple',
  'pink', 'red', 'orange', 'brown', 'gray',
];
const VIEWS = ['all', 'pinned', 'archive', 'trash'];

/** Client fields -> validated note fields (undefined = not given). */
function fields(b) {
  const f = {
    title: str(b.title, 'Title', 200),
    body: str(b.body, 'Note', 50000),
    color: str(b.color, 'Colour', 20),
    pinned: bool(b.pinned, 'Pinned'),
    archived: bool(b.archived, 'Archived'),
    checklist: bool(b.checklist, 'Checklist'),
    source: str(b.source, 'Source', 20),
    source_key: str(b.source_key, 'Source key', 100),
    // null takes the note out of its folder.
    folder_id:
      b.folder_id === undefined ? undefined : b.folder_id === null ? null : id(b.folder_id),
  };
  if (f.color !== undefined && !COLORS.includes(f.color)) {
    throw new HttpError(400, 'Unknown colour.');
  }
  if (f.source !== undefined && !['correct', 'translate'].includes(f.source)) {
    throw new HttpError(400, 'Unknown source.');
  }
  if (b.tags !== undefined) {
    if (!Array.isArray(b.tags) || b.tags.length > 20) {
      throw new HttpError(400, 'Tags must be a list of up to 20.');
    }
    const tags = b.tags.map((t) => str(t, 'Tag', 30)?.trim().toLowerCase()).filter(Boolean);
    f.tags = [...new Set(tags)];
  }
  return f;
}

/** A folder_id must name a folder that exists. */
async function checkFolder(repo, uid, f) {
  if (f.folder_id && !(await repo.getFolder(uid, f.folder_id))) {
    throw new HttpError(400, 'That folder no longer exists.');
  }
  return f;
}

function found(note) {
  if (!note) throw new HttpError(404, 'Note not found.');
  return { note };
}

// Changes are announced live ("notes") to the user's other open apps.
export default route(announcing('notes', {
  GET: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    const view = req.query?.view ?? 'all';
    if (!VIEWS.includes(view)) throw new HttpError(400, 'Unknown view.');
    await repo.purgeOldTrash();
    const notes = await repo.listNotes(uid, {
      view,
      tag: str(req.query?.tag, 'Tag', 30) || undefined,
      folder: req.query?.folder ? id(req.query.folder) : undefined,
      q: str(req.query?.q, 'Search', 200)?.trim() || undefined,
      sort: req.query?.sort === 'created' ? 'created' : 'edited',
    });
    return { notes };
  },

  POST: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    const action = req.query?.action;
    if (action === 'trash' || action === 'restore') {
      return found(await repo.setTrashed(uid, id(req.query?.id), action === 'trash'));
    }
    if (action) throw new HttpError(400, 'Unknown action.');
    const f = await checkFolder(repo, uid, fields(body(req)));
    if (f.source_key) {
      const existing = await repo.findNoteBySourceKey(uid, f.source_key);
      if (existing) return { note: existing, existing: true };
    }
    return { note: await repo.createNote(uid, f) };
  },

  PATCH: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    const f = await checkFolder(repo, uid, fields(body(req)));
    return found(await repo.updateNote(uid, id(req.query?.id), f));
  },

  DELETE: async (req) => {
    const uid = requireAuth(req);
    if (!(await getRepo().purgeNote(uid, id(req.query?.id)))) {
      throw new HttpError(404, 'Only notes in the trash can be deleted forever.');
    }
    return { ok: true };
  },
}));
