// Backend tests: run with `npm test` in thinklet/vercel. No database needed;
// the routes run against the in-memory repository.
import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';

process.env.APP_USERNAME = 'me';
process.env.APP_PASSWORD = 'pa55word';
process.env.AUTH_SECRET = 'test-secret-that-is-long-enough';

const { signToken, verifyToken } = await import('../lib/auth.js');
const { setRepo } = await import('../lib/db.js');
const { memoryRepo } = await import('../lib/memory-repo.js');
const login = (await import('../api/login.js')).default;
const history = (await import('../api/history.js')).default;
const notes = (await import('../api/notes.js')).default;
const claude = (await import('../api/claude.js')).default;
const folders = (await import('../api/folders.js')).default;
const { randomUUID } = await import('node:crypto');

let repo;
let clock;
beforeEach(() => {
  clock = Date.parse('2026-11-20T10:00:00Z');
  repo = memoryRepo({ now: () => new Date((clock += 1000)) });
  setRepo(repo);
});

/** Calls a route like Vercel would; resolves to {status, body}. */
async function call(handler, { method = 'GET', query = {}, body, token, headers = {} } = {}) {
  const res = {
    statusCode: 200,
    headers: {},
    headersSent: false,
    status(c) {
      this.statusCode = c;
      return this;
    },
    setHeader(k, v) {
      this.headers[k] = v;
    },
    json(b) {
      this.body = b;
      this.headersSent = true;
      return this;
    },
    send(b) {
      this.body = b;
      this.headersSent = true;
      return this;
    },
    end() {
      this.headersSent = true;
      return this;
    },
  };
  const auth = token ? { authorization: `Bearer ${token}` } : {};
  await handler({ method, query, body, headers: { ...auth, ...headers } }, res);
  return { status: res.statusCode, body: res.body, headers: res.headers };
}

const token = () => signToken('me').token;

test('login: right password gives a working token', async () => {
  const r = await call(login, { method: 'POST', body: { username: 'me', password: 'pa55word' } });
  assert.equal(r.status, 200);
  assert.equal(verifyToken(r.body.token), 'me');
  assert.ok(r.body.expiresAt > Date.now());
});

test('login: wrong password or username is refused', async () => {
  for (const body of [
    { username: 'me', password: 'nope' },
    { username: 'you', password: 'pa55word' },
  ]) {
    const r = await call(login, { method: 'POST', body });
    assert.equal(r.status, 401);
    assert.match(r.body.error.message, /wrong/i);
  }
});

test('tokens: tampered or expired ones are rejected', () => {
  const { token: t } = signToken('me', Date.now());
  const [p, m] = t.split('.');
  const forged = Buffer.from(JSON.stringify({ sub: 'me', exp: 9e15 })).toString('base64url');
  assert.equal(verifyToken(`${forged}.${m}`), null);
  assert.equal(verifyToken(`${p}.${m}x`), null);
  assert.equal(verifyToken(t, Date.now() + 31 * 24 * 3600 * 1000), null);
  assert.equal(verifyToken('garbage'), null);
});

test('every route except login needs a token', async () => {
  for (const [h, method] of [
    [history, 'GET'],
    [notes, 'GET'],
    [notes, 'POST'],
    [claude, 'POST'],
  ]) {
    assert.equal((await call(h, { method })).status, 401);
    assert.equal((await call(h, { method, token: 'bad.token' })).status, 401);
  }
});

test('history: add, list newest first, delete one, clear', async () => {
  const t = token();
  for (const kind of ['Corrected', 'Urdu']) {
    const r = await call(history, { method: 'POST', token: t, body: { kind, before: 'b', after: 'a' } });
    assert.equal(r.status, 200);
  }
  let list = (await call(history, { token: t })).body.history;
  assert.deepEqual(list.map((h) => h.kind), ['Urdu', 'Corrected']);

  await call(history, { method: 'DELETE', token: t, query: { id: list[0].id } });
  list = (await call(history, { token: t })).body.history;
  assert.equal(list.length, 1);

  await call(history, { method: 'DELETE', token: t, query: { all: '1' } });
  assert.equal((await call(history, { token: t })).body.history.length, 0);
});

test('history: bad input is a 400, not a crash', async () => {
  const r = await call(history, { method: 'POST', token: token(), body: { kind: 'x' } });
  assert.equal(r.status, 400);
  const d = await call(history, { method: 'DELETE', token: token(), query: { id: 'nope' } });
  assert.equal(d.status, 400);
});

test('notes: create, edit, views, search, tags, sort', async () => {
  const t = token();
  const make = async (b) => (await call(notes, { method: 'POST', token: t, body: b })).body.note;
  const a = await make({ title: 'Groceries', body: 'milk', tags: ['Home', 'home', ' list '] });
  const b = await make({ title: 'Work plan', body: '50% done', pinned: true });
  const c = await make({ title: 'Old', archived: true });

  assert.deepEqual(a.tags, ['home', 'list']); // trimmed, lower-cased, deduped

  const list = async (query) =>
    (await call(notes, { token: t, query })).body.notes.map((n) => n.title);
  assert.deepEqual(await list({}), ['Work plan', 'Groceries']); // pinned first
  assert.deepEqual(await list({ view: 'pinned' }), ['Work plan']);
  assert.deepEqual(await list({ view: 'archive' }), ['Old']);
  assert.deepEqual(await list({ tag: 'home' }), ['Groceries']);
  assert.deepEqual(await list({ q: 'MILK' }), ['Groceries']);
  assert.deepEqual(await list({ q: '50%' }), ['Work plan']);

  // Editing moves a note up the "last edited" order (among unpinned).
  const d = await make({ title: 'Newer' });
  assert.deepEqual(await list({}), ['Work plan', 'Newer', 'Groceries']);
  const p = await call(notes, { method: 'PATCH', token: t, query: { id: a.id }, body: { body: 'milk, eggs' } });
  assert.equal(p.body.note.body, 'milk, eggs');
  assert.deepEqual(await list({}), ['Work plan', 'Groceries', 'Newer']);
  assert.deepEqual(await list({ sort: 'created' }), ['Work plan', 'Newer', 'Groceries']);
  assert.ok(c && d);
});

test('notes: trash, restore, delete forever, auto-purge after 30 days', async () => {
  const t = token();
  const n = (await call(notes, { method: 'POST', token: t, body: { title: 'Bin me' } })).body.note;

  // Can't delete forever before it's in the trash.
  assert.equal((await call(notes, { method: 'DELETE', token: t, query: { id: n.id } })).status, 404);

  await call(notes, { method: 'POST', token: t, query: { action: 'trash', id: n.id } });
  const views = async (view) => (await call(notes, { token: t, query: { view } })).body.notes.length;
  assert.equal(await views('all'), 0);
  assert.equal(await views('trash'), 1);

  await call(notes, { method: 'POST', token: t, query: { action: 'restore', id: n.id } });
  assert.equal(await views('all'), 1);

  await call(notes, { method: 'POST', token: t, query: { action: 'trash', id: n.id } });
  assert.equal((await call(notes, { method: 'DELETE', token: t, query: { id: n.id } })).status, 200);
  assert.equal(await views('trash'), 0);

  // A note left in the trash for 31 days is gone on the next list.
  const old = (await call(notes, { method: 'POST', token: t, body: { title: 'Old' } })).body.note;
  await call(notes, { method: 'POST', token: t, query: { action: 'trash', id: old.id } });
  clock += 31 * 24 * 3600 * 1000;
  assert.equal(await views('trash'), 0);
});

test('notes: saving the same result twice returns the same note', async () => {
  const t = token();
  const body = { title: 'Correction', body: 'I have an apple.', source: 'correct', source_key: 'k1' };
  const first = await call(notes, { method: 'POST', token: t, body });
  const second = await call(notes, { method: 'POST', token: t, body });
  assert.equal(second.body.note.id, first.body.note.id);
  assert.equal(second.body.existing, true);
  assert.equal(repo.notes.length, 1);
});

test('notes: bad fields are refused', async () => {
  const t = token();
  for (const body of [{ color: 'rainbow' }, { tags: 'x' }, { pinned: 'yes' }, { title: 'x'.repeat(201) }]) {
    assert.equal((await call(notes, { method: 'POST', token: t, body })).status, 400);
  }
  assert.equal((await call(notes, { token: t, query: { view: 'bin' } })).status, 400);
});

test('folders: create, file notes, filter, counts, rename, delete', async () => {
  const t = token();
  const mk = async (name) => call(folders, { method: 'POST', token: t, body: { name } });
  const work = (await mk('  Work   stuff ')).body.folder;
  assert.equal(work.name, 'Work stuff'); // trimmed, spaces squeezed
  const home = (await mk('Home')).body.folder;
  assert.equal((await mk('home')).status, 409); // same name, any case
  assert.equal((await mk('   ')).status, 400);

  const note = async (b) => (await call(notes, { method: 'POST', token: t, body: b })).body.note;
  const a = await note({ title: 'Plan', folder_id: work.id });
  await note({ title: 'Loose' });
  assert.equal(a.folder_id, work.id);
  assert.equal(
    (await call(notes, { method: 'POST', token: t, body: { folder_id: randomUUID() } })).status,
    400, // no such folder
  );

  const titles = async (query) =>
    (await call(notes, { token: t, query })).body.notes.map((n) => n.title);
  assert.deepEqual(await titles({ folder: work.id }), ['Plan']);
  assert.deepEqual(await titles({ folder: home.id }), []);

  const list = async () => (await call(folders, { token: t })).body.folders;
  assert.deepEqual(
    (await list()).map((f) => [f.name, f.count]),
    [['Home', 0], ['Work stuff', 1]], // A-Z with counts
  );

  // Move it to Home, then out of any folder.
  const move = (folder_id) =>
    call(notes, { method: 'PATCH', token: t, query: { id: a.id }, body: { folder_id } });
  assert.equal((await move(home.id)).body.note.folder_id, home.id);
  assert.equal((await move(null)).body.note.folder_id, null);
  await move(work.id);

  // Rename: a free name works, a taken one doesn't.
  const ren = (id, name) => call(folders, { method: 'PATCH', token: t, query: { id }, body: { name } });
  assert.equal((await ren(work.id, 'Office')).body.folder.name, 'Office');
  assert.equal((await ren(work.id, 'HOME')).status, 409);
  assert.equal((await ren(work.id, 'office')).status, 200); // own name, new case

  // Delete the folder: the note stays, just outside any folder.
  assert.equal((await call(folders, { method: 'DELETE', token: t, query: { id: work.id } })).status, 200);
  assert.deepEqual((await list()).map((f) => f.name), ['Home']);
  assert.equal(repo.notes.find((n) => n.id === a.id).folder_id, null);
  assert.equal((await call(folders, { token: null })).status, 401);
});

test('CORS: local dev origins allowed, others not', async () => {
  const ok = await call(notes, { method: 'OPTIONS', headers: { origin: 'http://192.168.1.140:8080' } });
  assert.equal(ok.status, 204);
  assert.equal(ok.headers['access-control-allow-origin'], 'http://192.168.1.140:8080');
  const bad = await call(notes, { method: 'OPTIONS', headers: { origin: 'https://evil.example' } });
  assert.equal(bad.headers['access-control-allow-origin'], undefined);
});

// ------------------------------------------------------------- live sync

const realtime = (await import('../api/realtime.js')).default;
const rt = await import('../lib/realtime.js');
// Pusher's own worked examples (docs: auth-signatures, rest-api).
const docKeys = { appId: '3', key: '278d425bdf160c739803', secret: '7ad3773142a6692b25b8' };

test('realtime: signatures match Pusher worked examples', () => {
  assert.equal(
    rt.channelAuth('1234.1234', 'private-foobar', docKeys),
    '278d425bdf160c739803:58df8b0c36d6982b82c3ecf6b4662e34fe8c25bba48f5369f135bf843651c3a4',
  );
  const q = rt.signedEventsQuery(
    '{"name":"foo","channels":["project-3"],"data":"{\\"some\\":\\"data\\"}"}',
    1353088179,
    docKeys,
  );
  assert.match(q, /body_md5=ec365a775a4cd0599faeb73354201b6f/);
  assert.match(q, /auth_signature=da454824c97ba181a32ccc17a72625ba02771f50b50e1e7430e47a1f3f457e6c$/);
});

test('realtime: off without keys; with keys gives config and channel auth', async () => {
  const t = token();
  assert.deepEqual((await call(realtime, { token: t })).body, { enabled: false });
  Object.assign(process.env, { PUSHER_APP_ID: '3', PUSHER_KEY: docKeys.key, PUSHER_SECRET: docKeys.secret, PUSHER_CLUSTER: 'ap2' });
  try {
    const cfg = (await call(realtime, { token: t })).body;
    assert.deepEqual(cfg, { enabled: true, key: docKeys.key, cluster: 'ap2', channel: 'private-thinklet' });
    assert.equal(JSON.stringify(cfg).includes(docKeys.secret), false); // never the secret
    const ok = await call(realtime, { method: 'POST', token: t, body: { socket_id: '1234.1234', channel_name: 'private-thinklet' } });
    assert.equal(ok.body.auth, rt.channelAuth('1234.1234', 'private-thinklet', docKeys));
    const other = await call(realtime, { method: 'POST', token: t, body: { socket_id: '1234.1234', channel_name: 'private-other' } });
    assert.equal(other.status, 403);
    assert.equal((await call(realtime, { method: 'POST', body: { socket_id: '1.1', channel_name: 'private-thinklet' } })).status, 401);
  } finally {
    for (const k of ['PUSHER_APP_ID', 'PUSHER_KEY', 'PUSHER_SECRET', 'PUSHER_CLUSTER']) delete process.env[k];
  }
});

test('realtime: saving a note announces it, minus the app that saved', async () => {
  Object.assign(process.env, { PUSHER_APP_ID: '3', PUSHER_KEY: docKeys.key, PUSHER_SECRET: docKeys.secret, PUSHER_CLUSTER: 'ap2' });
  const sent = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    sent.push({ url, body: JSON.parse(init.body) });
    return new Response('{}');
  };
  try {
    const t = token();
    await call(notes, { method: 'POST', token: t, body: { title: 'Hi' }, headers: { 'x-socket-id': '55.66' } });
    await call(notes, { token: t }); // reading announces nothing
    assert.equal(sent.length, 1);
    assert.match(sent[0].url, /^https:\/\/api-ap2\.pusher\.com\/apps\/3\/events\?auth_key=/);
    assert.deepEqual(sent[0].body, { name: 'notes', channels: ['private-thinklet'], data: '{}', socket_id: '55.66' });
    await call(history, { method: 'POST', token: t, body: { kind: 'Corrected', before: 'a', after: 'b' } });
    assert.equal(sent[1].body.name, 'history');
    assert.equal(sent[1].body.socket_id, undefined); // no socket: tell everyone
  } finally {
    globalThis.fetch = realFetch;
    for (const k of ['PUSHER_APP_ID', 'PUSHER_KEY', 'PUSHER_SECRET', 'PUSHER_CLUSTER']) delete process.env[k];
  }
});
