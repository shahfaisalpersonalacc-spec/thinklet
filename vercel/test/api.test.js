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
const planner = (await import('../api/planner.js')).default;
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

// A signed-in user (tokens carry the user's id).
const UID = '11111111-1111-4111-8111-111111111111';
const token = (uid = UID) => signToken(uid).token;

test('login: the original login becomes an account and keeps the old data', async () => {
  // Data from before accounts has no owner.
  repo.notes.push({ id: 'n-old', user_id: null, title: 'Old note', body: '', tags: [], deleted_at: null, archived: false, pinned: false, updated_at: new Date(), created_at: new Date() });
  const r = await call(login, { method: 'POST', body: { username: 'me', password: 'pa55word' } });
  assert.equal(r.status, 200);
  const uid = verifyToken(r.body.token);
  assert.equal(repo.users.single?.id ?? repo.users[0].id, uid);
  assert.ok(r.body.expiresAt > Date.now());
  assert.equal(repo.notes[0].user_id, uid); // claimed
  // Next time it's a normal account (password hashed, not stored as is).
  assert.notEqual(repo.users[0].password_hash, 'pa55word');
  const again = await call(login, { method: 'POST', body: { email: 'me', password: 'pa55word' } });
  assert.equal(verifyToken(again.body.token), uid);
  assert.equal(repo.users.length, 1);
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
  const { token: t } = signToken(UID, Date.now());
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
    [planner, 'GET'],
    [planner, 'POST'],
    [planner, 'PATCH'],
    [planner, 'DELETE'],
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
    assert.deepEqual(cfg, { enabled: true, key: docKeys.key, cluster: 'ap2', channel: `private-thinklet-${UID}`, feed: 'private-thinklet-feed' });
    assert.equal(JSON.stringify(cfg).includes(docKeys.secret), false); // never the secret
    const ok = await call(realtime, { method: 'POST', token: t, body: { socket_id: '1234.1234', channel_name: `private-thinklet-${UID}` } });
    assert.equal(ok.body.auth, rt.channelAuth('1234.1234', `private-thinklet-${UID}`, docKeys));
    // The shared Home wall channel is open to every signed-in user.
    const feed = await call(realtime, { method: 'POST', token: t, body: { socket_id: '1234.1234', channel_name: 'private-thinklet-feed' } });
    assert.equal(feed.body.auth, rt.channelAuth('1234.1234', 'private-thinklet-feed', docKeys));
    // Someone else's channel is refused.
    const other = await call(realtime, { method: 'POST', token: t, body: { socket_id: '1234.1234', channel_name: 'private-thinklet-22222222-2222-4222-8222-222222222222' } });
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
    assert.deepEqual(sent[0].body, { name: 'notes', channels: [`private-thinklet-${UID}`], data: '{}', socket_id: '55.66' });
    await call(history, { method: 'POST', token: t, body: { kind: 'Corrected', before: 'a', after: 'b' } });
    assert.equal(sent[1].body.name, 'history');
    assert.equal(sent[1].body.socket_id, undefined); // no socket: tell everyone
  } finally {
    globalThis.fetch = realFetch;
    for (const k of ['PUSHER_APP_ID', 'PUSHER_KEY', 'PUSHER_SECRET', 'PUSHER_CLUSTER']) delete process.env[k];
  }
});

// -------------------------------------------------------------- accounts

const auth = (await import('../api/auth.js')).default;
const { setMailSender } = await import('../lib/mail.js');

/** Captures emailed codes instead of sending them. */
function mailbox() {
  const sent = [];
  setMailSender(async (m) => sent.push(m));
  return {
    sent,
    last: (email, purpose) => sent.filter((m) => m.email === email && m.purpose === purpose).at(-1)?.code,
  };
}
// Sign-up needs a username; tests that don't care get one from the email.
const act = (action, body) => {
  if (action === 'register' && body.username === undefined && typeof body.email === 'string') {
    body = { ...body, username: `${body.email.trim().split('@')[0].replace(/[^\w.]/g, '')}_u`.slice(0, 20) };
  }
  return call(auth, { method: 'POST', query: { action }, body });
};

test('accounts: sign up, confirm email with the code, then sign in', async () => {
  const box = mailbox();
  const r = await act('register', { email: ' Ali@Example.com ', password: 'longpassword' });
  assert.deepEqual(r.body, { ok: true });
  assert.equal(repo.users[0].email, 'ali@example.com'); // trimmed, lower-cased
  assert.notEqual(repo.users[0].password_hash, 'longpassword');
  const code = box.last('ali@example.com', 'verify');
  assert.match(code, /^\d{6}$/);

  // Not confirmed yet: sign-in says so (code 'unverified').
  const early = await call(login, { method: 'POST', body: { email: 'ali@example.com', password: 'longpassword' } });
  assert.equal(early.status, 403);
  assert.equal(early.body.error.code, 'unverified');

  const wrong = await act('verify', { email: 'ali@example.com', code: code === '000000' ? '111111' : '000000' });
  assert.equal(wrong.status, 400);
  const ok = await act('verify', { email: 'ali@example.com', code });
  assert.equal(verifyToken(ok.body.token), repo.users[0].id);
  assert.equal((await act('verify', { email: 'ali@example.com', code })).status, 400); // used up

  const signIn = await call(login, { method: 'POST', body: { email: 'ALI@example.com', password: 'longpassword' } });
  assert.equal(signIn.status, 200);
  const bad = await call(login, { method: 'POST', body: { email: 'ali@example.com', password: 'nope-nope' } });
  assert.equal(bad.status, 401);
  setMailSender(null);
});

test('accounts: bad input, taken email, too many wrong codes, resend wait', async () => {
  const box = mailbox();
  assert.equal((await act('register', { email: 'not-an-email', password: 'longpassword' })).status, 400);
  assert.equal((await act('register', { email: 'a@b.co', password: 'short' })).status, 400);
  await act('register', { email: 'a@b.co', password: 'longpassword' });
  // Asking again right away: no second email, and resend says wait.
  await act('register', { email: 'a@b.co', password: 'longpassword' });
  assert.equal(box.sent.length, 1);
  assert.equal((await act('resend', { email: 'a@b.co', purpose: 'verify' })).status, 429);
  // 5 wrong tries use the code up.
  const code = box.last('a@b.co', 'verify');
  const wrongCode = code === '000000' ? '111111' : '000000';
  for (let i = 0; i < 5; i++) await act('verify', { email: 'a@b.co', code: wrongCode });
  const blocked = await act('verify', { email: 'a@b.co', code });
  assert.equal(blocked.body.error.code, 'expired');
  // Once confirmed, the email can't be registered again.
  clock += 61 * 1000;
  repo.codes.length = 0;
  await act('resend', { email: 'a@b.co', purpose: 'verify' });
  await act('verify', { email: 'a@b.co', code: box.last('a@b.co', 'verify') });
  assert.equal((await act('register', { email: 'a@b.co', password: 'longpassword' })).status, 409);
  assert.equal((await act('nope', {})).status, 400);
  setMailSender(null);
});

test('accounts: forgot password sends a code; reset sets a new password', async () => {
  const box = mailbox();
  await act('register', { email: 'sara@example.com', password: 'firstpassword' });
  await act('verify', { email: 'sara@example.com', code: box.last('sara@example.com', 'verify') });

  // Unknown emails get the same answer, and no email.
  assert.deepEqual((await act('forgot', { email: 'nobody@example.com' })).body, { ok: true });
  assert.equal(box.last('nobody@example.com', 'reset'), undefined);

  await act('forgot', { email: 'sara@example.com' });
  const code = box.last('sara@example.com', 'reset');
  assert.match(code, /^\d{6}$/);
  const r = await act('reset', { email: 'sara@example.com', code, password: 'secondpassword' });
  assert.equal(r.status, 200);
  assert.ok(verifyToken(r.body.token));
  const old = await call(login, { method: 'POST', body: { email: 'sara@example.com', password: 'firstpassword' } });
  assert.equal(old.status, 401);
  const now = await call(login, { method: 'POST', body: { email: 'sara@example.com', password: 'secondpassword' } });
  assert.equal(now.status, 200);
  setMailSender(null);
});

test("accounts: each user only sees and changes their own data", async () => {
  const A = token('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  const B = token('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
  const n = (await call(notes, { method: 'POST', token: A, body: { title: 'A secret' } })).body.note;
  await call(folders, { method: 'POST', token: A, body: { name: 'Work' } });
  await call(history, { method: 'POST', token: A, body: { kind: 'Corrected', before: 'x', after: 'y' } });

  assert.deepEqual((await call(notes, { token: B })).body.notes, []);
  assert.deepEqual((await call(folders, { token: B })).body.folders, []);
  assert.deepEqual((await call(history, { token: B })).body.history, []);
  // B can't change, trash or delete A's note, and can use the same folder name.
  assert.equal((await call(notes, { method: 'PATCH', token: B, query: { id: n.id }, body: { title: 'hacked' } })).status, 404);
  assert.equal((await call(notes, { method: 'POST', token: B, query: { action: 'trash', id: n.id } })).status, 404);
  assert.equal((await call(folders, { method: 'POST', token: B, body: { name: 'work' } })).status, 200);
  assert.equal(repo.notes.find((x) => x.id === n.id).title, 'A secret');
});

test("accounts: the original login's name can't be taken by sign-up", async () => {
  process.env.APP_USERNAME = 'owner@example.com';
  try {
    const box = mailbox();
    const r = await act('register', { email: 'Owner@Example.com', password: 'attackerpass' });
    assert.equal(r.status, 409);
    assert.equal(box.sent.length, 0);
  } finally {
    process.env.APP_USERNAME = 'me';
    setMailSender(null);
  }
});

test('accounts: APP_EMAIL moves the original account to an email login', async () => {
  // The owner signed in once with the old username (account made, data kept).
  const first = await call(login, { method: 'POST', body: { username: 'me', password: 'pa55word' } });
  const uid = verifyToken(first.body.token);
  process.env.APP_EMAIL = 'Owner@Example.com';
  try {
    const byEmail = await call(login, { method: 'POST', body: { email: 'owner@example.com', password: 'pa55word' } });
    assert.equal(byEmail.status, 200);
    assert.equal(verifyToken(byEmail.body.token), uid); // same account, same data
    assert.equal(repo.users.length, 1);
    assert.equal(repo.users[0].email, 'owner@example.com');
    // The old username still works, and the email can't be signed up.
    const byName = await call(login, { method: 'POST', body: { email: 'me', password: 'pa55word' } });
    assert.equal(verifyToken(byName.body.token), uid);
    assert.equal((await act('register', { email: 'owner@example.com', password: 'otherpassword' })).status, 409);
  } finally {
    delete process.env.APP_EMAIL;
    setMailSender(null);
  }
});

test('accounts: with APP_EMAIL from the start, the first sign-in can use the email', async () => {
  process.env.APP_EMAIL = 'owner@example.com';
  try {
    const r = await call(login, { method: 'POST', body: { email: 'owner@example.com', password: 'pa55word' } });
    assert.equal(r.status, 200);
    assert.equal(repo.users[0].email, 'owner@example.com');
  } finally {
    delete process.env.APP_EMAIL;
  }
});

test('history: entries older than 30 days are deleted', async () => {
  const t = token();
  await call(history, { method: 'POST', token: t, body: { kind: 'Corrected', before: 'old', after: 'old' } });
  clock += 31 * 24 * 3600 * 1000; // a month passes
  await call(history, { method: 'POST', token: t, body: { kind: 'Corrected', before: 'new', after: 'new' } });
  const list = (await call(history, { token: t })).body.history;
  assert.deepEqual(list.map((h) => h.before), ['new']);
});

// ------------------------------------------------------------- Home wall

const posts = (await import('../api/posts.js')).default;

async function userToken(email) {
  const u = await repo.createUser({ email, password_hash: 'x', verified: true });
  return { id: u.id, t: token(u.id) };
}

test('posts: everyone sees the wall; author is the name before @', async () => {
  const ali = await userToken('ali@example.com');
  const sara = await userToken('sara@example.com');
  const r = await call(posts, { method: 'POST', token: ali.t, body: { body: '  Hello everyone!  ' } });
  assert.equal(r.status, 200);
  assert.equal(r.body.post.body, 'Hello everyone!');
  assert.equal(r.body.post.author, 'ali');
  assert.equal(r.body.post.user_id, undefined); // no ids or emails leak

  const seen = (await call(posts, { token: sara.t })).body.posts;
  assert.equal(seen.length, 1);
  assert.equal(seen[0].author, 'ali');
  assert.equal(seen[0].mine, false);
  assert.equal(seen[0].can_delete, false);
  assert.equal(JSON.stringify(seen).includes('example.com'), false);

  // Only the author can delete it.
  assert.equal((await call(posts, { method: 'DELETE', token: sara.t, query: { id: seen[0].id } })).status, 404);
  assert.equal((await call(posts, { method: 'DELETE', token: ali.t, query: { id: seen[0].id } })).status, 200);
  assert.deepEqual((await call(posts, { token: sara.t })).body.posts, []);
});

test('posts: empty, too long and too fast are refused; owner can delete any', async () => {
  const ali = await userToken('ali@example.com');
  assert.equal((await call(posts, { method: 'POST', token: ali.t, body: { body: '   ' } })).status, 400);
  assert.equal((await call(posts, { method: 'POST', token: ali.t, body: { body: 'x'.repeat(5001) } })).status, 400);
  const first = await call(posts, { method: 'POST', token: ali.t, body: { body: 'one' } });
  assert.equal((await call(posts, { method: 'POST', token: ali.t, body: { body: 'two' } })).status, 429);
  assert.equal((await call(posts, { token: null })).status, 401);

  // The original login (APP_USERNAME 'me') is the owner and can remove spam.
  const owner = await userToken('me');
  const list = (await call(posts, { token: owner.t })).body.posts;
  assert.equal(list[0].can_delete, true);
  assert.equal((await call(posts, { method: 'DELETE', token: owner.t, query: { id: first.body.post.id } })).status, 200);
});

test('posts: code keeps its indentation; 5000 characters allowed', async () => {
  const ali = await userToken('ali@example.com');
  const code = '\n\nfunction hi() {\n    return 1;\n}\n   ';
  const r = await call(posts, { method: 'POST', token: ali.t, body: { body: code } });
  assert.equal(r.body.post.body, 'function hi() {\n    return 1;\n}');
  const sara = await userToken('sara@example.com');
  const long = await call(posts, { method: 'POST', token: sara.t, body: { body: 'y'.repeat(5000) } });
  assert.equal(long.status, 200);
});

test('posts: only the last 30 days stay on the wall', async () => {
  const ali = await userToken('ali@example.com');
  await call(posts, { method: 'POST', token: ali.t, body: { body: 'old news' } });
  repo.posts[0].created_at = new Date(Date.now() - 31 * 24 * 3600 * 1000); // a month ago
  const sara = await userToken('sara@example.com');
  await call(posts, { method: 'POST', token: sara.t, body: { body: 'fresh' } });
  const list = (await call(posts, { token: sara.t })).body.posts;
  assert.deepEqual(list.map((p) => p.body), ['fresh']);
  assert.equal(repo.posts.length, 1); // the old one is gone, not just hidden
});

test('accounts: username is required, unique, and signs in like the email', async () => {
  const box = mailbox();
  const missing = await call(auth, {
    method: 'POST',
    query: { action: 'register' },
    body: { email: 'zed@example.com', password: 'longpassword' },
  });
  assert.equal(missing.status, 400);
  assert.equal((await act('register', { username: 'no spaces', email: 'zed@example.com', password: 'longpassword' })).status, 400);
  assert.equal((await act('register', { username: 'a@b', email: 'zed@example.com', password: 'longpassword' })).status, 400);

  await act('register', { username: 'Zed_Dev', email: 'zed@example.com', password: 'longpassword' });
  await act('verify', { email: 'zed@example.com', code: box.last('zed@example.com', 'verify') });
  // Taken, whatever the capitals.
  const taken = await act('register', { username: 'zed_dev', email: 'other@example.com', password: 'longpassword' });
  assert.equal(taken.status, 409);
  assert.equal(taken.body.error.code, 'username_taken');

  // Sign in with the username (any capitals) or the email.
  for (const name of ['zed_dev', 'ZED_DEV', 'zed@example.com']) {
    const r = await call(login, { method: 'POST', body: { email: name, password: 'longpassword' } });
    assert.equal(r.status, 200, name);
  }
  const wrong = await call(login, { method: 'POST', body: { email: 'zed_dev', password: 'nope-nope' } });
  assert.equal(wrong.status, 401);

  // Posts show the username.
  const t = (await call(login, { method: 'POST', body: { email: 'zed_dev', password: 'longpassword' } })).body.token;
  const p = await call(posts, { method: 'POST', token: t, body: { body: 'hi' } });
  assert.equal(p.body.post.author, 'Zed_Dev');
});

test('accounts: the owner gets the old username, which sign-up cannot take', async () => {
  process.env.APP_USERNAME = 'boss_name';
  try {
    const r = await call(login, {
      method: 'POST',
      body: { email: 'boss_name', password: process.env.APP_PASSWORD },
    });
    assert.equal(r.status, 200);
    assert.equal(repo.users[0].username, 'boss_name');
    const taken = await act('register', {
      username: 'Boss_Name',
      email: 'someone@example.com',
      password: 'longpassword',
    });
    assert.equal(taken.status, 409);
  } finally {
    process.env.APP_USERNAME = 'me';
  }
});

const me = (await import('../api/me.js')).default;

test('me: read the profile and change the username (posts follow)', async () => {
  const ali = await userToken('ali@example.com');
  const r = await call(me, { token: ali.t });
  assert.deepEqual(r.body, { username: null, email: 'ali@example.com' });
  await call(posts, { method: 'POST', token: ali.t, body: { body: 'hello' } });

  assert.equal((await call(me, { method: 'PATCH', token: ali.t, body: { username: 'x' } })).status, 400);
  const ok = await call(me, { method: 'PATCH', token: ali.t, body: { username: 'Ali_Dev' } });
  assert.deepEqual(ok.body, { username: 'Ali_Dev', email: 'ali@example.com' });
  const wall = (await call(posts, { token: ali.t })).body.posts;
  assert.equal(wall[0].author, 'Ali_Dev'); // old post shows the new name

  const sara = await userToken('sara@example.com');
  const taken = await call(me, { method: 'PATCH', token: sara.t, body: { username: 'ali_dev' } });
  assert.equal(taken.status, 409);
  // The original login's name is reserved ('me' is too short anyway, so use one that fits).
  process.env.APP_USERNAME = 'boss_name';
  try {
    assert.equal((await call(me, { method: 'PATCH', token: sara.t, body: { username: 'boss_name' } })).status, 409);
  } finally {
    process.env.APP_USERNAME = 'me';
  }
  // Keeping your own name (any capitals) is fine.
  assert.equal((await call(me, { method: 'PATCH', token: ali.t, body: { username: 'ali_DEV' } })).status, 200);
  assert.equal((await call(me, {})).status, 401);
});

const users = (await import('../api/users.js')).default;
const notifications = (await import('../api/notifications.js')).default;
const { mentionsIn } = await import('../lib/mentions.js');

async function named(username, email) {
  const u = await repo.createUser({ email, username, password_hash: 'x', verified: true });
  return { id: u.id, t: token(u.id) };
}

test('mentions: words starting with @, not emails or code', () => {
  assert.deepEqual(mentionsIn('hi @Sara and @ali_dev. see @sara'), ['sara', 'ali_dev']);
  assert.deepEqual(mentionsIn('mail me@x.com or @ab'), []); // email; too short
  assert.deepEqual(mentionsIn('look:\n```java\n@Override\n```\n@zed'), ['zed']);
});

test('users: @ list finds usernames by prefix (not you)', async () => {
  const me = await named('sam_me', 'me1@example.com');
  await named('sara', 'sara@example.com');
  await named('Sarah.K', 'sarah@example.com');
  await named('ali', 'ali@example.com');
  const r = await call(users, { token: me.t, query: { q: '@SAR' } });
  assert.deepEqual(r.body.users.map((u) => u.username), ['sara', 'Sarah.K']);
  const self = await call(users, { token: me.t, query: { q: 'sam' } });
  assert.deepEqual(self.body.users, []);
  assert.equal((await call(users, { token: me.t, query: { q: 'a b' } })).status, 400);
  assert.equal((await call(users, { query: { q: 'a' } })).status, 401);
});

test('notifications: mentioned users get one; read; gone after 24 h', async () => {
  const sara = await named('sara', 'sara@example.com');
  const ali = await named('ali', 'ali@example.com');
  const p = await call(posts, {
    method: 'POST',
    token: sara.t,
    body: { body: 'Thanks @ali and @sara and @nobody! ```\n@ali\n```' },
  });
  assert.equal(p.status, 200);
  let r = await call(notifications, { token: ali.t });
  assert.equal(r.body.unread, 1);
  assert.equal(r.body.notifications[0].actor, 'sara');
  assert.equal(r.body.notifications[0].post_id, p.body.post.id);
  assert.match(r.body.notifications[0].body, /^Thanks @ali/);
  assert.equal(r.body.notifications[0].user_id, undefined);
  // Mentioning yourself doesn't notify.
  assert.equal((await call(notifications, { token: sara.t })).body.notifications.length, 0);

  await call(notifications, { method: 'POST', token: ali.t, query: { action: 'read' } });
  r = await call(notifications, { token: ali.t });
  assert.equal(r.body.unread, 0);
  assert.equal(r.body.notifications.length, 1);

  repo.notifications[0].created_at = new Date(Date.now() - 25 * 3600 * 1000);
  r = await call(notifications, { token: ali.t });
  assert.equal(r.body.notifications.length, 0); // older than a day
});

test('notifications: deleting the post removes them', async () => {
  const sara = await named('sara', 'sara@example.com');
  const ali = await named('ali', 'ali@example.com');
  const p = await call(posts, { method: 'POST', token: sara.t, body: { body: 'hey @ali' } });
  await call(posts, { method: 'DELETE', token: sara.t, query: { id: p.body.post.id } });
  assert.equal((await call(notifications, { token: ali.t })).body.notifications.length, 0);
});

test('posts: search matches text or author, any capitals, wildcards are literal', async () => {
  await repo.createPost('s1', 'zara', 'Deploy with CURL today');
  await repo.createPost('s2', 'omar', 'nothing special, 100% done');
  const token = (await call(login, {
    method: 'POST',
    body: { username: process.env.APP_USERNAME, password: process.env.APP_PASSWORD },
  })).body.token;
  const find = async (search) =>
    (await call(posts, { token, query: { search } })).body.posts.map((p) => p.author);
  assert.deepEqual(await find('curl'), ['zara']);
  assert.deepEqual(await find('OMAR'), ['omar']);
  assert.deepEqual(await find('100%'), ['omar']);
  assert.deepEqual(await find('zzz-not-there'), []);
});

// ---------------------------------------------------------------- planner

/** Adds [items] to the planner and returns the saved ones. */
async function plan(items, t = token()) {
  const r = await call(planner, { method: 'POST', token: t, body: { items } });
  assert.equal(r.status, 200, r.body.error?.message);
  return r.body.items;
}

const planned = async (t = token()) => (await call(planner, { token: t })).body.items;

test('claude: a key that is not accepted does not sign the user out', async (t) => {
  process.env.ANTHROPIC_API_KEY = 'wrong';
  t.after(() => delete process.env.ANTHROPIC_API_KEY);
  t.mock.method(globalThis, 'fetch', async () =>
    Response.json({ error: { message: 'invalid x-api-key' } }, { status: 401 }),
  );
  const r = await call(claude, {
    method: 'POST',
    token: token(),
    body: { system: 'Fix it.', messages: [{ role: 'user', content: 'I has' }] },
  });
  assert.equal(r.status, 500);
  assert.match(r.body.error.message, /ANTHROPIC_API_KEY/);
});

test('planner: every kind is saved and comes back as it was', async () => {
  const list = randomUUID();
  await plan([
    { kind: 'list', id: list, name: 'Work', emoji: '💼', color: 'sky' },
    {
      kind: 'task',
      title: '  Call the bank ',
      date: '2027-01-04',
      time: '17:30',
      minutes: 30,
      list_id: list,
      priority: 2,
      tags: ['#money', 'home'],
      repeat: 'weekly',
      days: [5, 1, 5],
      subtasks: [{ id: 'a', text: 'Find the card' }],
      remind: 10,
    },
    { kind: 'event', title: 'Dentist', date: '2027-01-05', start: '09:00', end: '09:45', color: 'pink' },
    { kind: 'habit', name: 'Read', emoji: '📚', color: 'mint', target: 1, log: { '2027-01-01': 1 } },
    { kind: 'goal', title: 'Learn to swim', steps: [{ text: 'Find a pool', done: true }] },
    { kind: 'focus', day: '2027-01-02', minutes: 25, label: 'Report' },
  ]);
  const items = await planned();
  assert.deepEqual(items.map((x) => x.kind), ['list', 'task', 'event', 'habit', 'goal', 'focus']);
  const task = items[1];
  assert.equal(task.title, 'Call the bank');
  assert.deepEqual(task.tags, ['money', 'home']);
  assert.deepEqual(task.days, [1, 5]); // in order, once each
  assert.deepEqual(task.subtasks, [{ id: 'a', text: 'Find the card', done: false }]);
  assert.equal(task.list_id, list);
  assert.ok(task.id && task.created_at);
});

test('planner: bad items are refused, and none of the batch is saved', async () => {
  const good = { kind: 'task', title: 'Fine' };
  for (const [item, why] of [
    [{ kind: 'task', title: '   ' }, /title is required/],
    [{ kind: 'task' }, /title is required/],
    [{ kind: 'event', title: 'No day' }, /date is required/],
    [{ kind: 'task', title: 'x', date: '2027-02-30' }, /date must be a date/],
    [{ kind: 'task', title: 'x', time: '25:00' }, /time must be a time/],
    [{ kind: 'task', title: 'x', priority: 9 }, /priority must be a whole number/],
    [{ kind: 'task', title: 'x', repeat: 'hourly' }, /repeat is not one/],
    [{ kind: 'task', title: 'x', user_id: UID }, /user_id isn't part of a task/],
    [{ kind: 'task', title: 'x'.repeat(301) }, /too long/],
    [{ kind: 'habit', name: 'x', log: { nonsense: 1 } }, /log must be a date/],
    [{ kind: 'habit', name: 'x', log: { '2027-01-01': -1 } }, /log must be a whole number/],
    [{ kind: 'robot', title: 'x' }, /Kind is not one/],
    [{ kind: 'constructor', title: 'x' }, /Kind is not one/],
    [{ kind: 'task', title: 'x', id: 'nope' }, /Bad id/],
    [null, /Nothing to add/],
  ]) {
    const r = await call(planner, { method: 'POST', token: token(), body: { items: [good, item] } });
    assert.equal(r.status, 400, JSON.stringify(item));
    assert.match(r.body.error.message, why);
  }
  for (const body of [{}, { items: [] }, { items: Array(51).fill(good) }]) {
    assert.equal((await call(planner, { method: 'POST', token: token(), body })).status, 400);
  }
  assert.equal(repo.planner.length, 0);
});

test('planner: the same item sent twice is added once', async () => {
  const item = { kind: 'task', id: randomUUID(), title: 'Once' };
  await plan([item]);
  const again = await plan([item]);
  assert.equal(again[0].id, item.id);
  assert.equal((await planned()).length, 1);
});

test('planner: changes merge, null removes, and days are merged one by one', async () => {
  const [habit] = await plan([{ kind: 'habit', name: 'Walk', unit: 'km', log: { '2027-01-01': 2 } }]);
  const patch = (body, query = { id: habit.id }) =>
    call(planner, { method: 'PATCH', token: token(), query, body });

  // Two devices tick different days: both stay.
  await patch({ log: { '2027-01-02': 1 } });
  const r = await patch({ log: { '2027-01-03': 4, '2027-01-01': 0 }, unit: null, name: 'Long walk' });
  assert.deepEqual(r.body.item.log, { '2027-01-01': 0, '2027-01-02': 1, '2027-01-03': 4 });
  assert.equal(r.body.item.name, 'Long walk');
  assert.equal('unit' in r.body.item, false);

  assert.equal((await patch({ name: null })).status, 400); // can't be without one
  assert.equal((await patch({ name: ' ' })).status, 400);
  assert.equal((await patch({ kind: 'task' })).status, 400); // stays what it is
  assert.equal((await patch({ name: 'x' }, { id: randomUUID() })).status, 404);
  assert.equal((await planned())[0].name, 'Long walk');
});

test('planner: people only see and change their own', async () => {
  const [mine] = await plan([{ kind: 'task', title: 'Mine' }]);
  const other = token('22222222-2222-4222-8222-222222222222');
  assert.deepEqual(await planned(other), []);
  const query = { id: mine.id };
  assert.equal(
    (await call(planner, { method: 'PATCH', token: other, query, body: { title: 'Yours' } })).status,
    404,
  );
  assert.equal((await call(planner, { method: 'DELETE', token: other, query })).status, 404);
  // Using someone else's id for a new item neither changes nor shows theirs.
  const r = await plan([{ kind: 'task', id: mine.id, title: 'Takeover' }], other);
  assert.deepEqual(r, []);
  assert.equal((await planned())[0].title, 'Mine');

  assert.equal((await call(planner, { method: 'DELETE', token: token(), query })).status, 200);
  assert.deepEqual(await planned(), []);
  assert.equal((await call(planner, { method: 'DELETE', token: token(), query })).status, 404);
});

test('planner: long-finished tasks and old focus sessions are not sent', async () => {
  // The test clock is at 20 November 2026.
  await plan([
    { kind: 'task', title: 'Done long ago', done_at: '2026-01-05T10:00:00Z' },
    { kind: 'task', title: 'Done last week', done_at: '2026-11-13T10:00:00Z' },
    { kind: 'task', title: 'Old but not done', date: '2026-01-05' },
    {
      kind: 'task',
      title: 'A step of a goal', // or the goal would go back to less done
      goal_id: randomUUID(),
      done_at: '2026-01-05T10:00:00Z',
    },
    { kind: 'focus', day: '2026-01-05', minutes: 25 },
    { kind: 'focus', day: '2026-11-19', minutes: 50 },
  ]);
  assert.deepEqual(
    (await planned()).map((x) => x.title ?? x.minutes),
    ['Done last week', 'Old but not done', 'A step of a goal', 50],
  );
});

test('planner: a full planner refuses more', async () => {
  const fill = (n, data) => {
    const row = { user_id: UID, kind: 'task', data: { title: 'x', ...data } };
    for (let i = 0; i < n; i++) repo.planner.push({ id: randomUUID(), ...row });
  };
  const more = async () => {
    const body = { items: [{ kind: 'task', title: 'One more' }] };
    return (await call(planner, { method: 'POST', token: token(), body })).status;
  };
  fill(4999);
  // What was finished long ago isn't shown, so nobody could delete it to
  // make room: it doesn't count.
  fill(3000, { done_at: '2025-01-05T10:00:00.000Z' });
  assert.equal(await more(), 200);
  assert.equal(await more(), 409);

  repo.planner.length = 0;
  fill(20000, { done_at: '2025-01-05T10:00:00.000Z' }); // there is an end, though
  assert.equal(await more(), 409);
});
