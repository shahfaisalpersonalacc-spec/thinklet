// GET    /api/folders                 list, A-Z, each with its note count
// POST   /api/folders {name}          create
// PATCH  /api/folders?id=… {name}     rename
// DELETE /api/folders?id=…            delete (its notes stay, outside any folder)
import { requireAuth } from '../lib/auth.js';
import { getRepo } from '../lib/db.js';
import { HttpError, body, id, route, str } from '../lib/http.js';
import { announcing } from '../lib/realtime.js';

/** A trimmed, non-empty folder name that no other folder already has. */
async function freeName(repo, uid, raw, exceptId) {
  const name = str(raw, 'Folder name', 40, { required: true }).trim().replace(/\s+/g, ' ');
  if (!name) throw new HttpError(400, 'Give the folder a name.');
  const taken = await repo.findFolderByName(uid, name);
  if (taken && taken.id !== exceptId) {
    throw new HttpError(409, `You already have a folder called "${taken.name}".`);
  }
  return name;
}

// Changes are announced live ("notes") to the user's other open apps.
export default route(announcing('notes', {
  GET: async (req) => {
    const uid = requireAuth(req);
    return { folders: await getRepo().listFolders(uid) };
  },

  POST: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    return { folder: await repo.createFolder(uid, await freeName(repo, uid, body(req).name)) };
  },

  PATCH: async (req) => {
    const uid = requireAuth(req);
    const repo = getRepo();
    const folderId = id(req.query?.id);
    const folder = await repo.renameFolder(
      uid,
      folderId,
      await freeName(repo, uid, body(req).name, folderId),
    );
    if (!folder) throw new HttpError(404, 'Folder not found.');
    return { folder };
  },

  DELETE: async (req) => {
    const uid = requireAuth(req);
    if (!(await getRepo().deleteFolder(uid, id(req.query?.id)))) {
      throw new HttpError(404, 'Folder not found.');
    }
    return { ok: true };
  },
}));
