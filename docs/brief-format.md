# brief.json format (version 1)

ReceiptTodo can show a **daily brief** written by your own bot, script or cron job. The app never fetches anything itself: it only reads one JSON file. Write that file once a day (or as often as you like) and the receipt picks it up.

- Machine-readable schema: [`brief-schema.json`](brief-schema.json) (JSON Schema draft 2020-12)
- Full example: [`sample-brief.json`](sample-brief.json)
- A ready-made agent prompt and scheduler examples: [`daily-brief-prompt.md`](daily-brief-prompt.md)

## Where the file goes

```
~/Library/Application Support/ReceiptTodo/brief.json
```

If you start the app with `--data-dir <path>` (or `RECEIPT_TODO_DATA_DIR`), it reads `<path>/brief.json` instead. Create the folder if it doesn't exist.

## Writing it safely

Write **atomically**: write the whole JSON to a temp file **in the same folder**, then rename it over `brief.json`. A rename within one folder is atomic, so the app never sees a half-written file.

```sh
DIR="$HOME/Library/Application Support/ReceiptTodo"
mkdir -p "$DIR"
TMP="$(mktemp "$DIR/brief.json.XXXXXX")"
generate_brief > "$TMP"                       # your script
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$TMP" && mv -f "$TMP" "$DIR/brief.json"
```

Don't write to `/tmp` and `mv` across volumes, and don't write `brief.json` in place.

## How the app reloads it

You don't need to restart or signal the app. `BriefWatcher` (in `Sources/ReceiptTodo/Brief.swift`) does two things:

1. A file-system event source (`DispatchSource`, vnode events *write / rename / delete*) on the **folder** that holds `brief.json`. Any change there triggers a reload after a 0.3 s debounce. Watching the folder rather than the file is what makes temp-file-plus-rename work.
2. A **60 s fallback poll**, in case an event is missed.

Either way, the file is re-parsed only when its size, modification time or inode changed. The file is also read once at launch.

## What the app shows

| State | Receipt shows |
|---|---|
| No `brief.json` | `暂无简报 NO BRIEF YET` |
| Not valid JSON (or the top level isn't an object) | `简报格式有误 BRIEF UNREADABLE` |
| Valid | the brief slip and, if the brief is for today, merged calendar items |

Parsing is lenient:

- **Every field is optional.** Unknown fields are ignored.
- An **array element that fails to decode** (for example `"start": 1030`) is skipped; the rest of the file still loads.
- A wrongly typed `version`, `date` or `generatedAt` is treated as missing.
- Empty strings are treated as missing where it matters (`location`, empty titles in the newspaper).

The schema is a little stricter than the app (it checks enums and date formats), so a file that passes the schema always renders as intended.

### On the receipt

- **Today's schedule is merged into 上午 / 下午 / 晚上.** Every `schedule` item whose `start` is on the brief's `date`, plus every assignment with `dueToday: true`, becomes a line in the section that matches its time: before 12:00 上午, before 18:00 下午, otherwise 晚上. Items without a clock time go to 下午 with no time. This can be turned off from the menu bar (*合并日历到今天 Merge Calendar into Day*).
- **Reminders** (`kind: "reminder"`) appear in a lighter style with a 提醒 tag. They can be checked off but are **excluded from totals**, section counts and the completion rate.
- **No duplicates.** If a to-do with the **same title and time** already exists (typed by hand, or another copy of a recurring event under a different id), the brief item is folded into that line instead of added. Titles are compared lowercased, ignoring spaces, punctuation, emoji and a leading `截止 ` or trailing ` @location`.
- **Each `id` is merged at most once per day.** If the user deletes a merged item, it stays gone for the rest of the day even though the brief still lists it. Give items **stable ids** (calendar event id, message id) so rewriting the brief doesn't create new lines.
- **Other days:** schedule items dated on any other day are **never** put on the receipt. They show only in the newspaper's 今日日程 column, under a **明日 TOMORROW** (or date) sub-head.
- **Stale brief:** if `date` is not today's local date, nothing is merged, the 作业 DUE line is hidden, and the folded newspaper strip shows its date **in red**. If `date` is omitted, the brief counts as today's.
- **作业 DUE strip:** assignments that are *not* `dueToday` appear on one line above the folded newspaper: `作业 DUE  Lab 5 writeup 12/16 · …`.
- **Folded newspaper strip:** `今日简报 THE DAILY BRIEF · 12月14日 / 投递 2 · 回信 1 · 邮件 3 · 要闻 5 ▸`. Click it to unfold.
- **Tearing the slip:** the brief slip can be torn off like a section. It comes back when a brief with a different `generatedAt` arrives.

### In the unfolded newspaper

| Section | Filled from |
|---|---|
| 头版要闻 (front page) | `news`, grouped by `area`: 经济 ECONOMY (`economy`), AI (`ai`), AI INFRA (`ai_infra`), 具身 EMBODIED (`embodied`), other values under 其他 OTHER. The first `news` item is the large lead story; each area shows at most 3. |
| 求职版 (jobs) | `jobs.replies` (with their `action`), `jobs.applied`, `jobs.leads`, plus a count box |
| 邮件速递 (mail) | `emails`, `priority: "high"` first and marked 急 |
| 今日日程 (the day) | every `schedule` item, sorted by `start`, with day sub-heads when the items span several days |
| 作业 | `assignments`, due-today first |
| 编者按 NOTES | `notes` |

Every newspaper item has a `+` to add it as a to-do; items with a `url` open it when clicked. Only `http`, `https` and `mailto` links are opened.

## Fields

### Top level

| Field | Type | Meaning | Example |
|---|---|---|---|
| `version` | integer | Schema version. Write `1`. | `1` |
| `date` | string `YYYY-MM-DD` | Local date the brief is for. Compared verbatim with today. | `"2026-12-14"` |
| `generatedAt` | date-time string | When it was written. Identifies the brief (see tearing above). | `"2026-12-14T08:00:00"` |
| `schedule` | array of events | Calendar items and reminders | |
| `assignments` | array | Homework / deliverables | |
| `jobs` | object with `applied`, `replies`, `leads` arrays | Job search | |
| `emails` | array | Important mail | |
| `news` | array | Headlines | |
| `notes` | array of strings | Free-text one-liners | `["Rent due on the 15th"]` |

### Date and time strings

`start`, `end`, `due` and `generatedAt` accept:

| Form | Example | Meaning |
|---|---|---|
| date only | `2026-12-16` | no clock time (shown as 全天 / no time) |
| local time | `2026-12-14T10:00` or `2026-12-14T10:00:00` | in the Mac's time zone (**recommended**) |
| RFC 3339 with offset | `2026-12-14T16:00:00Z`, `2026-12-14T10:00:00-06:00`, `2026-12-14T10:00:00.000Z` | converted to the Mac's time zone; seconds are required in this form |

The day of an item (for "is it today?") is taken from the parsed time in the Mac's time zone.

### `schedule[]`

| Field | Type | Meaning | Example |
|---|---|---|---|
| `id` | string | Stable id. Default `cal:<title>@<start>`. | `"cal:abc123_20261214"` |
| `start` | date-time | Start; picks the section | `"2026-12-14T10:00:00"` |
| `end` | date-time | End (informational) | `"2026-12-14T11:20:00"` |
| `title` | string | Task text | `"Course 101 Lecture"` |
| `location` | string | Shown as ` @Room 201` for `class` / `event` | `"Room 201"` |
| `kind` | `class` \| `event` \| `deadline` \| `reminder` | `deadline` shows as `截止 <title>`; `reminder` is light, uncounted, prefixed ⏰ unless the title starts with an emoji. Missing/unknown = `event`. | `"class"` |

### `assignments[]`

| Field | Type | Meaning | Example |
|---|---|---|---|
| `id` | string | Default `asg:<course>:<title>` | `"asg:101-hw3"` |
| `course` | string | | `"Course 101"` |
| `title` | string | | `"Homework 3"` |
| `due` | date or date-time | | `"2026-12-14T23:59:00"` |
| `url` | string | Link to the assignment | `"https://lms.example.edu/…"` |
| `dueToday` | boolean | `true`: merged into today's sections as `作业 <title> · <course>`. Otherwise on the 作业 DUE line. | `true` |

### `jobs.applied[]`, `jobs.replies[]`, `jobs.leads[]`

All three use the same object; fill what makes sense.

| Field | Type | Meaning | Example |
|---|---|---|---|
| `company` | string | | `"Acme Robotics"` |
| `role` | string | | `"Software Intern"` |
| `date` | string | Free-form, e.g. date applied | `"2026-12-12"` |
| `summary` | string | One line (replies) | `"Recruiter asked for a short intro call"` |
| `action` | string | Next step (replies) | `"Reply by Fri"` |
| `url` | string | Posting or thread | `"https://careers.example.com/…"` |

### `emails[]`

| Field | Type | Meaning | Example |
|---|---|---|---|
| `id` | string | Default `mail:<from>:<subject>` | `"mail:18c2f…"` |
| `from` | string | Sender display name | `"Landlord"` |
| `subject` | string | | `"Heating inspection"` |
| `summary` | string | One line | `"Technician visits Thursday morning"` |
| `action` | string | What to do | `"Confirm a time by 12/18"` |
| `priority` | `high` \| `normal` | `high` sorts first, marked 急 | `"high"` |
| `url` | string | Link to the message | `"https://mail.example.com/…"` |

Never put verification codes, passwords or card numbers in a brief.

### `news[]`

| Field | Type | Meaning | Example |
|---|---|---|---|
| `area` | `economy` \| `ai` \| `ai_infra` \| `embodied` | Newspaper section; anything else goes to 其他 OTHER | `"ai"` |
| `headline` | string | | `"Central bank holds rates steady"` |
| `summary` | string | One line | `"Signals two cuts possible next year"` |
| `url` | string | Source | `"https://news.example.com/…"` |

## Checking a file

```sh
python3 -m pip install jsonschema        # once (or use pipx / a venv)
python3 - "$HOME/Library/Application Support/ReceiptTodo/brief.json" <<'EOF'
import json, sys, jsonschema
schema = json.load(open("docs/brief-schema.json"))
jsonschema.validate(json.load(open(sys.argv[1])), schema, cls=jsonschema.Draft202012Validator)
print("valid")
EOF
```

Any other draft 2020-12 validator works too, e.g. `check-jsonschema --schemafile docs/brief-schema.json brief.json`.

## Minimal brief

```json
{
  "version": 1,
  "date": "2026-12-14",
  "generatedAt": "2026-12-14T08:00:00",
  "schedule": [
    {"id": "standup", "start": "2026-12-14T09:30:00", "title": "Standup", "kind": "event"},
    {"id": "water", "start": "2026-12-14T15:00:00", "title": "💧 Drink water", "kind": "reminder"}
  ],
  "notes": ["Hello from my own script"]
}
```
