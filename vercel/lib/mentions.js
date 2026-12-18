// @mentions in Home posts. Code blocks don't count (e.g. Java's @Override),
// and neither do emails (a@b.co): the @ must start a word.
const MENTION = /(^|[^\w@.])@([A-Za-z0-9_.]{3,20})/g;

/** Lower-cased usernames mentioned in [text] (each once). */
export function mentionsIn(text) {
  const plain = text.replace(/```[\s\S]*?(```|$)/g, ' ');
  const names = new Set();
  for (const m of plain.matchAll(MENTION)) {
    const name = m[2].replace(/\.+$/, ''); // "@sara." ends a sentence
    if (name.length >= 3) names.add(name.toLowerCase());
  }
  return [...names];
}

/** One short line of a post for a notification. */
export function preview(text) {
  const plain = text.replace(/```[\s\S]*?(```|$)/g, ' ').replace(/\s+/g, ' ').trim();
  return plain.length > 140 ? `${plain.slice(0, 139)}…` : plain || 'Shared some code';
}
