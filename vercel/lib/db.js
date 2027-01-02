// Storage for accounts, history, notes and folders. Every note, folder and
// history entry belongs to one user (user_id); queries are always scoped to
// the signed-in user. Routes use the repository returned by getRepo(); tests
// swap in the in-memory one (memory-repo.js) via setRepo().

import { neon } from '@neondatabase/serverless';
import { HttpError } from './http.js';

/** Columns a client may change on a note (whitelist for UPDATE). */
export const NOTE_FIELDS = [
  'title',
  'body',
  'color',
  'tags',
  'pinned',
  'archived',
  'checklist',
  'source',
  'source_key',
  'folder_id',
];

export const TRASH_DAYS = 30;
/** History entries older than this are deleted. */
export const HISTORY_DAYS = 30;
/** Home wall posts older than this are deleted. */
export const POST_DAYS = 30;
/** Notifications older than this are deleted. */
export const NOTIFY_HOURS = 24;
/** Tasks finished and focus sessions logged longer ago are not sent any more. */
export const PLANNER_DAYS = 200;

let repo;

export function getRepo() {
  if (!repo) {
    const url = process.env.DATABASE_URL;
    if (!url) throw new HttpError(500, 'Server has no database (DATABASE_URL).');
    repo = sqlRepo(neon(url));
  }
  return repo;
}

export function setRepo(r) {
  repo = r;
}

// Idempotent: runs on the first query of each server instance.
const SCHEMA = [
  `create table if not exists users (
     id uuid primary key default gen_random_uuid(),
     email text not null,
     password_hash text not null,
     verified boolean not null default false,
     created_at timestamptz not null default now())`,
  `create unique index if not exists users_email on users (lower(email))`,
  // Chosen at sign-up; signs in like the email. Older accounts may have none.
  `alter table users add column if not exists username text`,
  `create unique index if not exists users_username on users (lower(username))`,
  // One live code per email and purpose ('verify' | 'reset'), stored hashed.
  `create table if not exists auth_codes (
     email text not null,
     purpose text not null,
     code_hash text not null,
     expires_at timestamptz not null,
     attempts int not null default 0,
     created_at timestamptz not null default now(),
     primary key (email, purpose))`,
  `create table if not exists folders (
     id uuid primary key default gen_random_uuid(),
     name text not null,
     created_at timestamptz not null default now())`,
  `create table if not exists history (
     id uuid primary key default gen_random_uuid(),
     kind text not null,
     before text not null,
     after text not null,
     created_at timestamptz not null default now())`,
  `create table if not exists notes (
     id uuid primary key default gen_random_uuid(),
     title text not null default '',
     body text not null default '',
     color text not null default 'none',
     tags text[] not null default '{}',
     pinned boolean not null default false,
     archived boolean not null default false,
     checklist boolean not null default false,
     source text,
     source_key text,
     created_at timestamptz not null default now(),
     updated_at timestamptz not null default now(),
     deleted_at timestamptz)`,
  `create index if not exists notes_updated on notes (updated_at desc)`,
  // A note's folder (none = null). Deleting a folder keeps its notes.
  `alter table notes add column if not exists folder_id uuid
     references folders(id) on delete set null`,
  // Accounts: rows from before accounts have no owner until the original
  // login claims them (claimLegacy). Deleting a user deletes their data.
  `alter table notes add column if not exists user_id uuid references users(id) on delete cascade`,
  `alter table folders add column if not exists user_id uuid references users(id) on delete cascade`,
  `alter table history add column if not exists user_id uuid references users(id) on delete cascade`,
  `create index if not exists notes_user on notes (user_id, updated_at desc)`,
  `create index if not exists history_user on history (user_id, created_at desc)`,
  // Uniqueness is per user now (was global).
  `alter table notes drop constraint if exists notes_source_key_key`,
  `create unique index if not exists notes_user_source on notes (user_id, source_key)`,
  `drop index if exists folders_name`,
  `create unique index if not exists folders_user_name on folders (user_id, lower(name))`,
  // The Home wall: short text posts every signed-in user can see.
  `create table if not exists posts (
     id uuid primary key default gen_random_uuid(),
     user_id uuid not null references users(id) on delete cascade,
     author text not null,
     body text not null,
     created_at timestamptz not null default now())`,
  `create index if not exists posts_created on posts (created_at desc)`,
  // "sara mentioned you": deleted after a day (NOTIFY_HOURS).
  `create table if not exists notifications (
     id uuid primary key default gen_random_uuid(),
     user_id uuid not null references users(id) on delete cascade,
     actor text not null,
     post_id uuid references posts(id) on delete cascade,
     body text not null,
     read boolean not null default false,
     created_at timestamptz not null default now())`,
  `create index if not exists notifications_user on notifications (user_id, created_at desc)`,
  // The planner: tasks, events, habits, goals, lists and focus sessions. What
  // each kind holds in data is checked in lib/planner.js.
  `create table if not exists planner (
     id uuid primary key,
     user_id uuid not null references users(id) on delete cascade,
     kind text not null,
     data jsonb not null default '{}',
     created_at timestamptz not null default now(),
     updated_at timestamptz not null default now())`,
  `create index if not exists planner_user on planner (user_id, created_at)`,
];

/** What's still sent of the planner ($2 is the first day that counts): not the
 *  tasks finished and focus sessions logged before that. A task that repeats
 *  or belongs to a goal stays, as it still counts there. */
const SENT = `not (kind = 'task' and coalesce(data->>'done_at', '9999') < $2
      and coalesce(data->>'repeat', 'none') = 'none' and data->>'goal_id' is null)
    and not (kind = 'focus' and data->>'day' < $2)`;

/** The day [n] days before [now], "2027-01-02". */
export const daysAgo = (n, now = Date.now()) =>
  new Date(now - n * 24 * 60 * 60 * 1000).toISOString().slice(0, 10);

/** Escape LIKE wildcards so a search for "50%" means the text "50%". */
const likeText = (q) => `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;

function sqlRepo(sql) {
  let ready;
  const q = async (text, params = []) => {
    ready ??= (async () => {
      for (const s of SCHEMA) {
        await sql.query(s).catch((e) => {
          // Two servers started at once: the other one has just made it.
          if (!/already exists|duplicate key/.test(e.message)) throw e;
        });
      }
    })().catch((e) => {
      ready = undefined; // retry on the next request
      throw e;
    });
    await ready;
    return sql.query(text, params);
  };
  const one = async (text, params) => (await q(text, params))[0] ?? null;

  return {
    // ------------------------------------------------------------- users
    findUserByEmail: (email) => one('select * from users where lower(email) = lower($1)', [email]),

    findUserByUsername: (name) =>
      one('select * from users where lower(username) = lower($1)', [name]),

    getUser: (id) => one('select * from users where id = $1', [id]),

    createUser: ({ email, password_hash, verified, username = null }) =>
      one(
        `insert into users (email, password_hash, verified, username)
         values ($1, $2, $3, $4) returning *`,
        [email, password_hash, verified, username],
      ),

    updateUser: (id, { password_hash, verified, email, username }) =>
      one(
        `update users set password_hash = coalesce($2, password_hash),
                          verified = coalesce($3, verified),
                          email = coalesce($4, email),
                          username = coalesce($5, username)
         where id = $1 returning *`,
        [id, password_hash ?? null, verified ?? null, email ?? null, username ?? null],
      ),

    /** Gives data from before accounts (no owner) to [uid]. */
    claimLegacy: async (uid) => {
      for (const t of ['notes', 'folders', 'history']) {
        await q(`update ${t} set user_id = $1 where user_id is null`, [uid]);
      }
    },

    // ------------------------------------------------------------- codes
    saveCode: ({ email, purpose, code_hash, expires_at }) =>
      q(
        `insert into auth_codes (email, purpose, code_hash, expires_at)
         values (lower($1), $2, $3, $4)
         on conflict (email, purpose) do update
           set code_hash = excluded.code_hash, expires_at = excluded.expires_at,
               attempts = 0, created_at = now()`,
        [email, purpose, code_hash, expires_at],
      ),

    getCode: (email, purpose) =>
      one('select * from auth_codes where email = lower($1) and purpose = $2', [email, purpose]),

    bumpCodeAttempts: (email, purpose) =>
      q('update auth_codes set attempts = attempts + 1 where email = lower($1) and purpose = $2', [
        email,
        purpose,
      ]),

    deleteCode: (email, purpose) =>
      q('delete from auth_codes where email = lower($1) and purpose = $2', [email, purpose]),

    // ----------------------------------------------------------- history
    listHistory: (uid, limit) =>
      q('select * from history where user_id = $1 order by created_at desc limit $2', [uid, limit]),

    addHistory: (uid, { kind, before, after }) =>
      one(
        'insert into history (user_id, kind, before, after) values ($1, $2, $3, $4) returning *',
        [uid, kind, before, after],
      ),

    deleteHistory: async (uid, id) =>
      (await q('delete from history where id = $1 and user_id = $2 returning id', [id, uid]))
        .length > 0,

    clearHistory: (uid) => q('delete from history where user_id = $1', [uid]),

    // ------------------------------------------------------------- notes
    listNotes: (uid, { view, tag, folder, q: text, sort }) => {
      const where = {
        trash: 'deleted_at is not null',
        archive: 'deleted_at is null and archived',
        pinned: 'deleted_at is null and pinned and not archived',
        all: 'deleted_at is null and not archived',
      }[view];
      const params = [uid];
      let cond = `user_id = $1 and ${where}`;
      if (tag) {
        params.push(tag);
        cond += ` and $${params.length} = any(tags)`;
      }
      if (folder) {
        params.push(folder);
        cond += ` and folder_id = $${params.length}`;
      }
      if (text) {
        params.push(likeText(text));
        cond += ` and (title ilike $${params.length} or body ilike $${params.length})`;
      }
      const by = view === 'trash' ? 'deleted_at' : sort === 'created' ? 'created_at' : 'updated_at';
      const pinFirst = view === 'all' ? 'pinned desc, ' : '';
      return q(`select * from notes where ${cond} order by ${pinFirst}${by} desc limit 500`, params);
    },

    findNoteBySourceKey: (uid, key) =>
      one('select * from notes where user_id = $1 and source_key = $2', [uid, key]),

    createNote: (uid, fields) => {
      const cols = NOTE_FIELDS.filter((c) => fields[c] !== undefined);
      const vals = cols.map((c) => fields[c]);
      return one(
        `insert into notes (user_id${cols.map((c) => `, ${c}`).join('')})
         values ($1${cols.map((_, i) => `, $${i + 2}`).join('')}) returning *`,
        [uid, ...vals],
      );
    },

    updateNote: (uid, id, patch) => {
      const cols = NOTE_FIELDS.filter((c) => patch[c] !== undefined);
      const sets = cols.map((c, i) => `${c} = $${i + 3}`);
      sets.push('updated_at = now()');
      return one(
        `update notes set ${sets.join(', ')} where id = $1 and user_id = $2 returning *`,
        [id, uid, ...cols.map((c) => patch[c])],
      );
    },

    setTrashed: (uid, id, trashed) =>
      one(
        `update notes set deleted_at = ${trashed ? 'now()' : 'null'}
         where id = $1 and user_id = $2 returning *`,
        [id, uid],
      ),

    purgeNote: async (uid, id) =>
      (
        await q(
          'delete from notes where id = $1 and user_id = $2 and deleted_at is not null returning id',
          [id, uid],
        )
      ).length > 0,

    purgeOldHistory: () =>
      q(`delete from history where created_at < now() - interval '${HISTORY_DAYS} days'`),

    purgeOldTrash: () =>
      q(`delete from notes where deleted_at < now() - interval '${TRASH_DAYS} days'`),

    // ------------------------------------------------------------- posts
    /** Newest first; [before]: only posts older than that (for "load more"). */
    // [search]: text or author contains it, any capitals.
    listPosts: (limit, before, search) => {
      const values = [limit];
      const where = [];
      if (before) where.push(`created_at < $${values.push(before)}`);
      if (search) {
        // %, _ and \ are typed text here, not wildcards.
        const n = values.push(`%${search.replace(/[\\%_]/g, '\\$&')}%`);
        where.push(`(body ilike $${n} or author ilike $${n})`);
      }
      const filter = where.length ? `where ${where.join(' and ')}` : '';
      return q(`select * from posts ${filter} order by created_at desc limit $1`, values);
    },

    createPost: (uid, author, text) =>
      one('insert into posts (user_id, author, body) values ($1, $2, $3) returning *', [
        uid,
        author,
        text,
      ]),

    purgeOldPosts: () =>
      q(`delete from posts where created_at < now() - interval '${POST_DAYS} days'`),

    // ----------------------------------------------------- mentions
    /** Up to [limit] confirmed users whose username starts with [prefix]. */
    searchUsers: (prefix, exceptId, limit) =>
      q(
        `select username from users
         where username is not null and verified and id <> $1
           and left(lower(username), length($2)) = lower($2)
         order by lower(username) limit $3`,
        [exceptId, prefix, limit],
      ),

    /** Users with these (lower-cased) usernames. */
    findUsersByUsernames: (names) =>
      q('select id, username from users where lower(username) = any($1)', [names]),

    addNotification: (uid, { actor, post_id, body }) =>
      q('insert into notifications (user_id, actor, post_id, body) values ($1, $2, $3, $4)', [
        uid,
        actor,
        post_id,
        body,
      ]),

    listNotifications: (uid) =>
      q(
        'select * from notifications where user_id = $1 order by created_at desc limit 50',
        [uid],
      ),

    markNotificationsRead: (uid) =>
      q('update notifications set read = true where user_id = $1 and not read', [uid]),

    purgeOldNotifications: () =>
      q(
        `delete from notifications where created_at < now() - interval '${NOTIFY_HOURS} hours'`,
      ),

    /** The user's newest post (for the posting rate limit). */
    lastPost: (uid) =>
      one('select * from posts where user_id = $1 order by created_at desc limit 1', [uid]),

    /** Deletes [id]; [anyone]: the owner may delete other people's posts. */
    /** After a username change: the user's posts show the new name. */
    renamePostAuthor: (uid, author) =>
      q('update posts set author = $2 where user_id = $1', [uid, author]),

    deletePost: async (uid, id, { anyone = false } = {}) =>
      (
        await q(
          anyone
            ? 'delete from posts where id = $1 returning id'
            : 'delete from posts where id = $1 and user_id = $2 returning id',
          anyone ? [id] : [id, uid],
        )
      ).length > 0,

    // ----------------------------------------------------------- planner
    listPlanner: (uid) =>
      q(`select * from planner where user_id = $1 and ${SENT} order by created_at`, [
        uid,
        daysAgo(PLANNER_DAYS),
      ]),

    /** {total, sent}: how many items there are, and how many are still sent. */
    countPlanner: (uid) =>
      one(
        `select count(*)::int as total, (count(*) filter (where ${SENT}))::int as sent
         from planner where user_id = $1`,
        [uid, daysAgo(PLANNER_DAYS)],
      ),

    getPlanner: (uid, id) => one('select * from planner where id = $1 and user_id = $2', [id, uid]),

    /** Adds [rows] ({id, kind, data}); one sent twice (a retry) is added once.
     *  A millisecond apart, so that things added together keep their order. */
    addPlanner: async (uid, rows) => {
      await q(
        `insert into planner (id, user_id, kind, data, created_at)
         select (x->>'id')::uuid, $1, x->>'kind', x->'data', now() + n * interval '1 ms'
         from jsonb_array_elements($2::jsonb) with ordinality as t(x, n)
         on conflict (id) do nothing`,
        [uid, JSON.stringify(rows)],
      );
      return q('select * from planner where user_id = $1 and id = any($2::uuid[])', [
        uid,
        rows.map((r) => r.id),
      ]);
    },

    /** Merges [patch] in one statement, so two devices can't undo each other:
     *  null removes a field, and `log` is merged day by day. */
    updatePlanner: (uid, id, patch) =>
      one(
        `update planner set updated_at = now(), data = jsonb_strip_nulls(
           data || $3::jsonb ||
           case when jsonb_typeof($3::jsonb->'log') = 'object'
             then jsonb_build_object('log', coalesce(data->'log', '{}') || ($3::jsonb->'log'))
             else '{}' end)
         where id = $1 and user_id = $2 returning *`,
        [id, uid, JSON.stringify(patch)],
      ),

    deletePlanner: async (uid, id) =>
      (await q('delete from planner where id = $1 and user_id = $2 returning id', [id, uid]))
        .length > 0,

    // ----------------------------------------------------------- folders
    listFolders: (uid) =>
      q(
        `select f.*, (select count(*)::int from notes n
           where n.folder_id = f.id and n.deleted_at is null and not n.archived) as count
         from folders f where f.user_id = $1 order by lower(f.name)`,
        [uid],
      ),

    getFolder: (uid, id) => one('select * from folders where id = $1 and user_id = $2', [id, uid]),

    findFolderByName: (uid, name) =>
      one('select * from folders where user_id = $1 and lower(name) = lower($2)', [uid, name]),

    createFolder: (uid, name) =>
      one('insert into folders (user_id, name) values ($1, $2) returning *', [uid, name]),

    renameFolder: (uid, id, name) =>
      one('update folders set name = $3 where id = $1 and user_id = $2 returning *', [
        id,
        uid,
        name,
      ]),

    deleteFolder: async (uid, id) =>
      (await q('delete from folders where id = $1 and user_id = $2 returning id', [id, uid]))
        .length > 0,
  };
}
