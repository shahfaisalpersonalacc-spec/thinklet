// In-memory repository with the same behaviour as the SQL one in db.js.
// Used by the backend tests and the local dev server (no database needed).

import { randomUUID } from 'node:crypto';
import {
  HISTORY_DAYS,
  NOTE_FIELDS,
  NOTIFY_HOURS,
  PLANNER_DAYS,
  POST_DAYS,
  TRASH_DAYS,
  daysAgo,
} from './db.js';

export function memoryRepo({ now = () => new Date() } = {}) {
  const users = [];
  const codes = [];
  const history = [];
  const notes = [];
  const folders = [];
  const posts = [];
  const notifications = [];
  const planner = [];
  const copy = (n) => n && { ...n, tags: [...n.tags] };
  const lower = (s) => String(s).toLowerCase();
  const mine = (uid) => (x) => x.user_id === uid;
  /** Whether a planner item is still sent, see SENT in db.js. */
  const sent = () => {
    const cutoff = daysAgo(PLANNER_DAYS, now().getTime());
    return ({ kind, data }) =>
      kind === 'task'
        ? (data.done_at ?? '9999') >= cutoff ||
          (data.repeat ?? 'none') !== 'none' ||
          data.goal_id !== undefined
        : kind !== 'focus' || data.day >= cutoff;
  };

  return {
    users,
    codes,
    history,
    notes,
    folders,
    posts,
    notifications,
    planner,

    // ------------------------------------------------------------- users
    findUserByEmail: async (email) => {
      const u = users.find((x) => lower(x.email) === lower(email));
      return u ? { ...u } : null;
    },

    getUser: async (id) => {
      const u = users.find((x) => x.id === id);
      return u ? { ...u } : null;
    },

    findUserByUsername: async (name) => {
      const u = users.find((x) => x.username != null && lower(x.username) === lower(name));
      return u ? { ...u } : null;
    },

    createUser: async ({ email, password_hash, verified, username = null }) => {
      const u = { id: randomUUID(), email, username, password_hash, verified, created_at: now() };
      users.push(u);
      return { ...u };
    },

    updateUser: async (id, { password_hash, verified, email, username }) => {
      const u = users.find((x) => x.id === id);
      if (!u) return null;
      if (password_hash != null) u.password_hash = password_hash;
      if (verified != null) u.verified = verified;
      if (email != null) u.email = email;
      if (username != null) u.username = username;
      return { ...u };
    },

    claimLegacy: async (uid) => {
      for (const list of [notes, folders, history]) {
        for (const x of list) if (x.user_id == null) x.user_id = uid;
      }
    },

    // ------------------------------------------------------------- codes
    saveCode: async ({ email, purpose, code_hash, expires_at }) => {
      const i = codes.findIndex((c) => c.email === lower(email) && c.purpose === purpose);
      if (i >= 0) codes.splice(i, 1);
      // Real time (not the test clock): the resend wait compares with Date.now().
      codes.push({ email: lower(email), purpose, code_hash, expires_at, attempts: 0, created_at: new Date() });
    },

    getCode: async (email, purpose) => {
      const c = codes.find((x) => x.email === lower(email) && x.purpose === purpose);
      return c ? { ...c } : null;
    },

    bumpCodeAttempts: async (email, purpose) => {
      const c = codes.find((x) => x.email === lower(email) && x.purpose === purpose);
      if (c) c.attempts++;
    },

    deleteCode: async (email, purpose) => {
      const i = codes.findIndex((c) => c.email === lower(email) && c.purpose === purpose);
      if (i >= 0) codes.splice(i, 1);
    },

    // ----------------------------------------------------------- history
    listHistory: async (uid, limit) =>
      history
        .filter(mine(uid))
        .sort((a, b) => b.created_at - a.created_at)
        .slice(0, limit),

    addHistory: async (uid, { kind, before, after }) => {
      const h = { id: randomUUID(), user_id: uid, kind, before, after, created_at: now() };
      history.push(h);
      return h;
    },

    deleteHistory: async (uid, id) => {
      const i = history.findIndex((h) => h.id === id && h.user_id === uid);
      if (i >= 0) history.splice(i, 1);
      return i >= 0;
    },

    clearHistory: async (uid) => {
      for (let i = history.length - 1; i >= 0; i--) {
        if (history[i].user_id === uid) history.splice(i, 1);
      }
    },

    // ------------------------------------------------------------- notes
    listNotes: async (uid, { view, tag, folder, q, sort }) => {
      const match = {
        trash: (n) => n.deleted_at,
        archive: (n) => !n.deleted_at && n.archived,
        pinned: (n) => !n.deleted_at && n.pinned && !n.archived,
        all: (n) => !n.deleted_at && !n.archived,
      }[view];
      const text = q?.toLowerCase();
      const by = view === 'trash' ? 'deleted_at' : sort === 'created' ? 'created_at' : 'updated_at';
      return notes
        .filter(mine(uid))
        .filter(match)
        .filter((n) => !tag || n.tags.includes(tag))
        .filter((n) => !folder || n.folder_id === folder)
        .filter(
          (n) =>
            !text ||
            n.title.toLowerCase().includes(text) ||
            n.body.toLowerCase().includes(text),
        )
        .sort((a, b) => (view === 'all' ? b.pinned - a.pinned : 0) || b[by] - a[by])
        .map(copy);
    },

    findNoteBySourceKey: async (uid, key) =>
      copy(notes.find((n) => n.user_id === uid && n.source_key === key)) ?? null,

    createNote: async (uid, fields) => {
      const t = now();
      const n = {
        id: randomUUID(),
        user_id: uid,
        title: '',
        body: '',
        color: 'none',
        tags: [],
        pinned: false,
        archived: false,
        checklist: false,
        source: null,
        source_key: null,
        folder_id: null,
        created_at: t,
        updated_at: t,
        deleted_at: null,
      };
      for (const c of NOTE_FIELDS) if (fields[c] !== undefined) n[c] = fields[c];
      notes.push(n);
      return copy(n);
    },

    updateNote: async (uid, id, patch) => {
      const n = notes.find((x) => x.id === id && x.user_id === uid);
      if (!n) return null;
      for (const c of NOTE_FIELDS) if (patch[c] !== undefined) n[c] = patch[c];
      n.updated_at = now();
      return copy(n);
    },

    setTrashed: async (uid, id, trashed) => {
      const n = notes.find((x) => x.id === id && x.user_id === uid);
      if (!n) return null;
      n.deleted_at = trashed ? now() : null;
      return copy(n);
    },

    purgeNote: async (uid, id) => {
      const i = notes.findIndex((x) => x.id === id && x.user_id === uid && x.deleted_at);
      if (i >= 0) notes.splice(i, 1);
      return i >= 0;
    },

    purgeOldHistory: async () => {
      const cutoff = now() - HISTORY_DAYS * 24 * 60 * 60 * 1000;
      for (let i = history.length - 1; i >= 0; i--) {
        if (history[i].created_at < cutoff) history.splice(i, 1);
      }
    },

    purgeOldTrash: async () => {
      const cutoff = now() - TRASH_DAYS * 24 * 60 * 60 * 1000;
      for (let i = notes.length - 1; i >= 0; i--) {
        if (notes[i].deleted_at && notes[i].deleted_at < cutoff) notes.splice(i, 1);
      }
    },

    // ------------------------------------------------------------- posts
    listPosts: async (limit, before, search) =>
      posts
        .filter((p) => !before || p.created_at < new Date(before))
        .filter(
          (p) => !search || `${p.body}\n${p.author}`.toLowerCase().includes(search.toLowerCase()),
        )
        .sort((a, b) => b.created_at - a.created_at)
        .slice(0, limit)
        .map((p) => ({ ...p })),

    createPost: async (uid, author, text) => {
      // Real time (not the test clock): the posting wait compares with Date.now().
      const p = { id: randomUUID(), user_id: uid, author, body: text, created_at: new Date() };
      posts.push(p);
      return { ...p };
    },

    purgeOldPosts: async () => {
      const cutoff = Date.now() - POST_DAYS * 24 * 60 * 60 * 1000; // posts use real time
      for (let i = posts.length - 1; i >= 0; i--) {
        if (posts[i].created_at < cutoff) posts.splice(i, 1);
      }
    },

    lastPost: async (uid) => {
      const mine = posts.filter((p) => p.user_id === uid);
      return mine.length ? { ...mine.reduce((a, b) => (a.created_at > b.created_at ? a : b)) } : null;
    },

    renamePostAuthor: async (uid, author) => {
      for (const p of posts) if (p.user_id === uid) p.author = author;
    },

    deletePost: async (uid, id, { anyone = false } = {}) => {
      const i = posts.findIndex((p) => p.id === id && (anyone || p.user_id === uid));
      if (i >= 0) {
        posts.splice(i, 1);
        for (let j = notifications.length - 1; j >= 0; j--) {
          if (notifications[j].post_id === id) notifications.splice(j, 1); // cascade
        }
      }
      return i >= 0;
    },

    // ----------------------------------------------------- mentions
    searchUsers: async (prefix, exceptId, limit) =>
      users
        .filter(
          (u) =>
            u.username != null &&
            u.verified &&
            u.id !== exceptId &&
            lower(u.username).startsWith(lower(prefix)),
        )
        .sort((a, b) => lower(a.username).localeCompare(lower(b.username)))
        .slice(0, limit)
        .map((u) => ({ username: u.username })),

    findUsersByUsernames: async (names) =>
      users
        .filter((u) => u.username != null && names.includes(lower(u.username)))
        .map((u) => ({ id: u.id, username: u.username })),

    addNotification: async (uid, { actor, post_id, body }) => {
      // Real time, like posts (purge compares with Date.now()).
      notifications.push({ id: randomUUID(), user_id: uid, actor, post_id, body, read: false, created_at: new Date() });
    },

    listNotifications: async (uid) =>
      notifications
        .filter(mine(uid))
        .sort((a, b) => b.created_at - a.created_at)
        .slice(0, 50)
        .map((n) => ({ ...n })),

    markNotificationsRead: async (uid) => {
      for (const n of notifications) if (n.user_id === uid) n.read = true;
    },

    purgeOldNotifications: async () => {
      const cutoff = Date.now() - NOTIFY_HOURS * 3600 * 1000;
      for (let i = notifications.length - 1; i >= 0; i--) {
        if (notifications[i].created_at < cutoff) notifications.splice(i, 1);
      }
    },

    // ----------------------------------------------------------- planner
    listPlanner: async (uid) =>
      planner.filter(mine(uid)).filter(sent()).map((x) => structuredClone(x)),

    countPlanner: async (uid) => {
      const all = planner.filter(mine(uid));
      return { total: all.length, sent: all.filter(sent()).length };
    },

    getPlanner: async (uid, id) =>
      structuredClone(planner.find((x) => x.id === id && x.user_id === uid) ?? null),

    addPlanner: async (uid, rows) => {
      for (const { id, kind, data } of rows) {
        if (planner.some((x) => x.id === id)) continue;
        const t = now();
        planner.push({ id, user_id: uid, kind, data, created_at: t, updated_at: t });
      }
      const ids = rows.map((r) => r.id);
      return structuredClone(planner.filter((x) => x.user_id === uid && ids.includes(x.id)));
    },

    updatePlanner: async (uid, id, patch) => {
      const x = planner.find((p) => p.id === id && p.user_id === uid);
      if (!x) return null;
      const log = patch.log ? { ...x.data.log, ...patch.log } : patch.log;
      const data = { ...x.data, ...patch, ...(log === undefined ? {} : { log }) };
      x.data = Object.fromEntries(Object.entries(data).filter(([, v]) => v !== null));
      x.updated_at = now();
      return structuredClone(x);
    },

    deletePlanner: async (uid, id) => {
      const i = planner.findIndex((x) => x.id === id && x.user_id === uid);
      if (i >= 0) planner.splice(i, 1);
      return i >= 0;
    },

    // ----------------------------------------------------------- folders
    listFolders: async (uid) =>
      folders
        .filter(mine(uid))
        .sort((a, b) => lower(a.name).localeCompare(lower(b.name)))
        .map((f) => ({
          ...f,
          count: notes.filter((n) => n.folder_id === f.id && !n.deleted_at && !n.archived)
            .length,
        })),

    getFolder: async (uid, id) => {
      const f = folders.find((x) => x.id === id && x.user_id === uid);
      return f ? { ...f } : null;
    },

    findFolderByName: async (uid, name) => {
      const f = folders.find((x) => x.user_id === uid && lower(x.name) === lower(name));
      return f ? { ...f } : null;
    },

    createFolder: async (uid, name) => {
      const f = { id: randomUUID(), user_id: uid, name, created_at: now() };
      folders.push(f);
      return { ...f };
    },

    renameFolder: async (uid, id, name) => {
      const f = folders.find((x) => x.id === id && x.user_id === uid);
      if (!f) return null;
      f.name = name;
      return { ...f };
    },

    deleteFolder: async (uid, id) => {
      const i = folders.findIndex((x) => x.id === id && x.user_id === uid);
      if (i < 0) return false;
      folders.splice(i, 1);
      // Like "on delete set null": the notes stay, outside any folder.
      for (const n of notes) if (n.folder_id === id) n.folder_id = null;
      return true;
    },
  };
}
