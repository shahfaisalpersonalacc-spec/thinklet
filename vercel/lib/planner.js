// What a planner item may contain. Each kind lists its fields and how to check
// them; anything else a client sends is refused, so bad data never gets in.
import { HttpError, bool, id, str } from './http.js';

const DAY = /^(\d{4})-(\d{2})-(\d{2})$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;
const COLORS = ['mint', 'butter', 'peach', 'pink', 'lilac', 'sky', 'lime'];
const REPEATS = ['none', 'daily', 'weekdays', 'weekly', 'monthly', 'yearly'];

const bad = (name, why) => new HttpError(400, `${name} ${why}`);

/** A real calendar day, "2027-01-02" (so not 31 February). */
function day(v, name) {
  const m = typeof v === 'string' && DAY.exec(v);
  if (m) {
    const d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3]));
    if (d.getUTCMonth() === +m[2] - 1 && d.getUTCDate() === +m[3]) return v;
  }
  throw bad(name, 'must be a date like 2027-01-31.');
}

const text = (max) => (v, name) => str(v, name, max);

/** Text that can't be blank. */
const title = (max) => (v, name) => {
  const s = str(v, name, max).trim();
  if (!s) throw bad(name, 'is required.');
  return s;
};

function time(v, name) {
  if (typeof v === 'string' && TIME.test(v)) return v;
  throw bad(name, 'must be a time like 17:30.');
}

const int = (min, max) => (v, name) => {
  if (Number.isInteger(v) && v >= min && v <= max) return v;
  throw bad(name, `must be a whole number from ${min} to ${max}.`);
};

const oneOf = (all) => (v, name) => {
  if (all.includes(v)) return v;
  throw bad(name, 'is not one of the choices.');
};

const list = (max, item) => (v, name) => {
  if (!Array.isArray(v)) throw bad(name, 'must be a list.');
  if (v.length > max) throw bad(name, `can have at most ${max} entries.`);
  return v.map((x) => item(x, name));
};

/** Days of the week, Monday = 1 … Sunday = 7. */
const weekdays = (v, name) =>
  [...new Set(list(7, int(1, 7))(v, name))].sort((a, b) => a - b);

/** A moment, kept as ISO text. */
function moment(v, name) {
  const t = typeof v === 'string' ? Date.parse(v) : NaN;
  if (Number.isNaN(t)) throw bad(name, 'must be a date and time.');
  return new Date(t).toISOString();
}

/** Day → how many times. A 0 stays, so un-ticking a day can be merged. */
function log(v, name) {
  if (v === null || typeof v !== 'object' || Array.isArray(v)) {
    throw bad(name, 'must be days with a number each.');
  }
  const days = Object.entries(v);
  if (days.length > 2000) throw bad(name, 'has too many days.');
  return Object.fromEntries(days.map(([d, n]) => [day(d, name), int(0, 1000)(n, name)]));
}

/** A subtask or a goal's step. */
function step(v, name) {
  if (v === null || typeof v !== 'object') throw bad(name, 'must be a list of steps.');
  return {
    ...(v.id === undefined ? {} : { id: str(v.id, name, 40) }),
    text: str(v.text, name, 300, { required: true }),
    done: bool(v.done, name) ?? false,
  };
}

const repeating = {
  repeat: oneOf(REPEATS),
  days: weekdays,
  until: day,
  skip: list(400, day),
};
const remind = int(0, 7 * 24 * 60); // minutes before
const tag = (v, name) => title(30)(v, name).replace(/^#/, '');

export const KINDS = {
  task: {
    title: title(300),
    notes: text(5000),
    date: day,
    time,
    minutes: int(1, 24 * 60),
    list_id: id,
    goal_id: id,
    priority: int(0, 3),
    tags: list(10, tag),
    ...repeating,
    subtasks: list(50, step),
    doing: bool, // "in progress" on the board
    done_at: moment,
    log,
    remind,
  },
  event: {
    title: title(300),
    notes: text(5000),
    place: text(200),
    date: day,
    end_date: day,
    start: time,
    end: time,
    color: oneOf(COLORS),
    ...repeating,
    remind,
  },
  habit: {
    name: title(80),
    emoji: text(16),
    color: oneOf(COLORS),
    target: int(1, 1000),
    unit: text(20),
    days: weekdays,
    time,
    log,
    archived: bool,
  },
  goal: {
    title: title(200),
    notes: text(5000),
    emoji: text(16),
    color: oneOf(COLORS),
    due: day,
    steps: list(50, step),
    done_at: moment,
  },
  list: { name: title(40), emoji: text(16), color: oneOf(COLORS) },
  focus: { day, minutes: int(1, 24 * 60), label: text(200), task_id: id },
};

/** Fields an item of each kind can't be without. */
const REQUIRED = {
  task: ['title'],
  event: ['title', 'date'],
  habit: ['name'],
  goal: ['title'],
  list: ['name'],
  focus: ['day', 'minutes'],
};

/** Checks [raw] against [kind]. [patch]: only some fields, null removes one. */
export function checkItem(kind, raw, { patch = false } = {}) {
  const fields = Object.hasOwn(KINDS, kind) ? KINDS[kind] : null;
  if (!fields) throw bad('Kind', 'is not one of the choices.');
  const out = {};
  for (const [name, value] of Object.entries(raw)) {
    if (!Object.hasOwn(fields, name)) throw bad(name, `isn't part of a ${kind}.`);
    if (value === undefined) continue;
    if (value !== null) out[name] = fields[name](value, name);
    else if (patch) out[name] = null;
  }
  for (const name of REQUIRED[kind]) {
    if (patch ? out[name] === null : out[name] === undefined) throw bad(name, 'is required.');
  }
  return out;
}
