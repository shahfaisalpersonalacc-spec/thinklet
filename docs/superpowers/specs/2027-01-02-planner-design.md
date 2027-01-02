# Thinklet planner: design

Thinklet becomes a planner. Write, Notes, Feed, accounts, live sync, floating
windows and notifications all stay and keep working as they do today.

## Navigation

`AppTab` gains `today, calendar, tasks, habits, goals, focus, insights`
(`home` stays the saved name of the Feed). A fresh sign-in opens Today.

| Width | Navigation |
|---|---|
| 1200 px and up | Sidebar with names, two groups: Planner and Writing |
| 700 to 1199 px | Icon rail with tooltips |
| under 700 px | The floating capsule: Today, Calendar, Tasks, Notes, More |

A phone held sideways (under 960 px wide and 500 px high) stays a phone: it
keeps the capsule, and pages put side by side what doesn't fit one above the
other.

More opens a sheet with the other pages. On planner pages a round "+" above
the capsule opens quick add. Ctrl+K (Cmd+K on a Mac) searches everything.

Big screens: a page is never shorter than the window. What's left over goes to
one card in each column (`FillColumn`, `Grow`), so the columns end at the same
line. From 1000 px Tasks, Habits and Goals get a second column.

## Hands on the calendar

- A mouse drags a task or event right away, after a few pixels so that a click
  stays a click. A finger drags after holding it, so a swipe over it scrolls.
- Dropped on an hour it gets that time, above the hours it loses it. Dropped
  where it was, nothing changes. Every move can be undone.
- Moving one day of something that repeats moves only that day. An event over
  midnight or for several days moves as a whole, by any of its parts.
- A sideways swipe goes to the next or the last day, week or month.

## Data

One table, `planner (id, user_id, kind, data jsonb, created_at, updated_at)`,
behind one route, `/api/planner` (one route keeps the deployment at 12
functions). Kinds and their fields:

- **task**: title, notes, date, time, minutes, list_id, priority 0–3, tags,
  repeat, days, until, skip, subtasks, done_at, doing (on the board), log,
  remind, goal_id
- **event**: title, notes, place, date, end_date, start, end, color, repeat,
  days, until, skip, remind
- **habit**: name, emoji, color, target, unit, days, log, archived, time
- **goal**: title, notes, emoji, color, due, steps, done_at
- **list**: name, emoji, color
- **focus**: day, minutes, label, task_id

Days are `yyyy-MM-dd` and times `HH:mm` in the user's own clock, so nothing
shifts between time zones.

- `GET` returns everything, except focus sessions logged and tasks finished
  more than 200 days ago (a task that repeats or belongs to a goal is still
  sent). An account can have 5,000 items that are sent, 20,000 in all.
- `POST {items: [...]}` creates up to 50. The app makes the ids, so something
  added is on screen before the server answers, and a retry can't add it twice.
- `PATCH ?id=` merges fields in one statement; `null` removes a field. `log`
  (day → count) merges per day, so two devices ticking different days both win.
- `DELETE ?id=`.

Changes announce `planner` on the user's own live channel.

### Repeats

none, daily, weekdays, weekly (+ days), monthly, yearly. Occurrences are worked
out in the app, never stored. The 31st falls on the last day of short months.
`skip` lists removed days; `until` ends the repeat. A repeating task is ticked
per day in `log`. A missed one shows as overdue only for its latest missed day.

## App code

- `lib/planner/`: models, recurrence, quick add parsing, `PlannerStore`, pages,
  editors, drawings, Claude planning, reminders. Pages read the store and never
  call the API themselves.
- `lib/shell.dart`: sidebar, rail and capsule.
- `PlannerStore` applies a change at once, sends it through one queue, and puts
  it back with a message if the server refuses.
- Without a connection a line above the page says so. Changes wait in the
  queue, also over a restart (a copy is kept on the device, per account), and
  are sent when the server answers again.
- An open editor saves what was changed when it closes. Something new is only
  added by its button; closed by mistake, a message offers to add it after all.
  A line typed in quick add is still there after its sheet or page was left.

## Claude

Only on tap: "Plan with Claude" (loose thoughts → a list to check and add),
"Plan this day" (suggested times), "Break it into steps", and "Look back with
Claude" on Insights (how it went, and what to do next).

## Reminders

A card over the page and a soft sound, plus a browser notification when
allowed. They fire only while Thinklet is open; nothing runs in the background.
One that was missed still comes up to an hour after its time, for something all
day until the day is over. Android browsers show the card only.

## Focus

One timer for the whole app: it goes on behind the other pages and over a
reload. A session counts on the day it ended, once, also when two tabs show it.
One that ended more than an hour before anybody looked doesn't count.

## Done means

- Every page works at 320 to 1920 px in light and dark with no overflow.
- Server tests cover validation, merging and keeping users apart.
- App tests cover repeats, quick add, the store's undo, and each page.
- All earlier tests still pass.
