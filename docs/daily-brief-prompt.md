# A daily brief from your own agent

This is a copy-paste prompt for any coding or assistant agent that can run shell commands (Claude Code, Codex, an Orca bot, your own agent loop). Run it once a day and it writes `brief.json` for ReceiptTodo. The format is described in [`brief-format.md`](brief-format.md) and [`brief-schema.json`](brief-schema.json).

Before using it, replace the placeholders:

| Placeholder | Example |
|---|---|
| `{{TIMEZONE}}` | `America/New_York` |
| `{{LANGUAGE}}` | `English`, `简体中文` |
| `{{NEWS_TOPICS}}` | `economy and markets → economy; AI models and products → ai; GPUs, data centers and inference systems → ai_infra; humanoid and general-purpose robots, robot foundation models → embodied` |
| `{{JOB_LOG}}` | `~/notes/job-search.md` (or delete step 3) |

Every source is optional. The agent uses whatever tools you have given it (calendar, mail, web search, files) and leaves the rest empty.

## The prompt

Copy everything between the lines into a file, e.g. `~/.config/receipt-todo/daily-brief-prompt.md`.

---

```text
Daily brief: generate today's brief.json for the ReceiptTodo desktop widget.

SAFETY RULES (always):
- Read-only. Never reply to, send, forward, delete, archive, label or mark anything.
  Never create, edit or accept calendar events. Never apply to jobs or change any
  account or setting. The only file you write is brief.json (via a temp file).
- Never include verification codes, one-time passwords, passwords, card or account
  numbers, or security links in the brief.
- Don't invent anything. If a source is unavailable or you're unsure, leave that
  section as an empty array and add one short line to "notes" saying why
  (e.g. "Calendar not connected").

Time zone: {{TIMEZONE}}. "Today" is the current local date in that zone.
Write summaries, actions and notes in {{LANGUAGE}}. Keep titles as they appear in the source.

1. SCHEDULE — if you have access to one or more calendars, list events from today
   and tomorrow. kind:
   - "class" for lectures, labs, discussions, course sessions;
   - "deadline" for due dates and cut-offs;
   - "reminder" for short personal reminders (vitamins, medication, water, stretch);
     if several reminders have the same time and content, keep one;
   - "event" for everything else.
   Use the calendar's own event id (with the date appended for recurring events) as "id".
   Times as local "YYYY-MM-DDTHH:MM:SS"; all-day items as "YYYY-MM-DD".
   No calendar access → "schedule": [].

2. ASSIGNMENTS — if you can read a course site / LMS, or notification emails from one
   in the last 7 days, or deadline events from step 1, list assignments due today and in
   the next 3 days. Set "dueToday": true for those due today. Include the link if there
   is one. Nothing found or no access → "assignments": [].

3. JOB SEARCH (optional) — if the user keeps a job-search log at {{JOB_LOG}}, read it
   (and recent recruiting emails if you have mail access) and list:
   - "applied": applications sent in the last 24 hours (company, role, date, url);
   - "replies": replies from companies, each with a one-line summary and the action needed;
   - "leads": openings found but not applied to yet, at most 5.
   No log → "jobs": {"applied": [], "replies": [], "leads": []}.

4. EMAIL — if you have access to the user's mailbox(es), look at mail from the last
   24 hours and pick at most 8 that matter: school or work, bills, security alerts,
   travel and visa/government matters, interviews and replies from people. Skip
   newsletters, promotions and automated noise. For each: "from" (display name only),
   "subject", a one-line "summary", the "action" needed (if any), "priority" "high" or
   "normal", and a link if one is available. Use the message id as "id".
   No mail access → "emails": [].

5. NEWS — if you can search the web, find 2–3 important stories from the last 24 hours
   for each of these topics, mapping each to its area:
   {{NEWS_TOPICS}}
   "area" must be one of "economy", "ai", "ai_infra", "embodied" (anything else is shown under
   OTHER). One-line summary plus the source URL. Put the most important story first.
   No web access → "news": [].

6. WRITE the JSON below. Then write it atomically:
   DIR="$HOME/Library/Application Support/ReceiptTodo"; mkdir -p "$DIR"
   write the full JSON to a temp file inside "$DIR" (e.g. "$DIR/brief.json.tmp"),
   validate it, then: mv -f "$DIR/brief.json.tmp" "$DIR/brief.json"
   Never write brief.json in place.

   {
     "version": 1,
     "date": "YYYY-MM-DD",
     "generatedAt": "YYYY-MM-DDTHH:MM:SS",
     "schedule": [{"id": "", "start": "", "end": "", "title": "", "location": "", "kind": "class|event|deadline|reminder"}],
     "assignments": [{"id": "", "course": "", "title": "", "due": "", "url": "", "dueToday": false}],
     "jobs": {
       "applied": [{"company": "", "role": "", "date": "", "url": ""}],
       "replies": [{"company": "", "summary": "", "action": "", "url": ""}],
       "leads": [{"company": "", "role": "", "url": ""}]
     },
     "emails": [{"id": "", "from": "", "subject": "", "summary": "", "action": "", "priority": "high|normal", "url": ""}],
     "news": [{"area": "economy|ai|ai_infra|embodied", "headline": "", "summary": "", "url": ""}],
     "notes": []
   }

   Ids must be stable across runs (calendar event id, message id, assignment id),
   so re-running the brief never duplicates items on the receipt.

7. VALIDATE before the mv:
   python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$DIR/brief.json.tmp"
   If it fails, fix the JSON and try again; never move an invalid file into place.

8. Reply with a single line: number of schedule items, assignments,
   applied/replies/leads, important emails, news stories.
```

---

## Run it daily

### Claude Code (headless)

Test it once by hand:

```sh
claude -p "$(cat ~/.config/receipt-todo/daily-brief-prompt.md)"
```

Headless runs can't stop to ask for permission, so allow the tools the prompt needs, for example with `--allowedTools` (shell, web search, and whatever calendar/mail connectors you've set up) or in your Claude Code settings. Keep those connectors read-only where you can.

**launchd** (macOS; runs at 07:30 every day, and catches up after sleep). Save as `~/Library/LaunchAgents/local.receipt-todo.brief.plist`, adjust the paths, then `launchctl load ~/Library/LaunchAgents/local.receipt-todo.brief.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>local.receipt-todo.brief</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/zsh</string>
    <string>-lc</string>
    <string>claude -p "$(cat ~/.config/receipt-todo/daily-brief-prompt.md)"</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key><integer>7</integer>
    <key>Minute</key><integer>30</integer>
  </dict>
  <key>StandardOutPath</key>
  <string>/tmp/receipt-todo-brief.log</string>
  <key>StandardErrorPath</key>
  <string>/tmp/receipt-todo-brief.log</string>
</dict>
</plist>
```

`zsh -lc` loads your login shell so `claude` is on `PATH`. Run it now with `launchctl start local.receipt-todo.brief`.

**crontab** (`crontab -e`). Cron skips runs while the Mac is asleep:

```cron
30 7 * * * /bin/zsh -lc 'claude -p "$(cat ~/.config/receipt-todo/daily-brief-prompt.md)"' >> /tmp/receipt-todo-brief.log 2>&1
```

### Any other agent or scheduler

The app doesn't care who writes the file. Codex (`codex exec "$(cat …)"`), an Orca bot or automation, a GitHub Action that syncs a file to your Mac, Shortcuts, Keyboard Maestro, or a plain cron job all work, as long as the result lands atomically at `~/Library/Application Support/ReceiptTodo/brief.json`. The app picks it up within a second (see [How the app reloads it](brief-format.md#how-the-app-reloads-it)).

## No AI needed

The brief is plain JSON. This Python script writes a minimal valid brief with a reminder and a note, using only the standard library:

```python
#!/usr/bin/env python3
import json, os, tempfile
from datetime import datetime

now = datetime.now()
today = now.strftime("%Y-%m-%d")
brief = {
    "version": 1,
    "date": today,
    "generatedAt": now.strftime("%Y-%m-%dT%H:%M:%S"),
    "schedule": [
        {"id": f"water-{today}", "start": f"{today}T15:00:00", "title": "💧 Drink water", "kind": "reminder"},
        {"id": f"walk-{today}", "start": f"{today}T18:30:00", "title": "Evening walk", "kind": "event"},
    ],
    "notes": ["Written by a 20-line script"],
}

folder = os.path.expanduser("~/Library/Application Support/ReceiptTodo")
os.makedirs(folder, exist_ok=True)
fd, tmp = tempfile.mkstemp(dir=folder, prefix="brief.", suffix=".tmp")
with os.fdopen(fd, "w", encoding="utf-8") as f:
    json.dump(brief, f, ensure_ascii=False, indent=2)
os.replace(tmp, os.path.join(folder, "brief.json"))   # atomic rename
```

Or in shell:

```sh
DIR="$HOME/Library/Application Support/ReceiptTodo"; mkdir -p "$DIR"
D=$(date +%F)
cat > "$DIR/brief.json.tmp" <<EOF
{"version": 1, "date": "$D", "generatedAt": "$(date +%FT%T)",
 "schedule": [{"id": "standup-$D", "start": "${D}T09:30:00", "title": "Standup", "kind": "event"}],
 "notes": ["Hello from a shell script"]}
EOF
mv -f "$DIR/brief.json.tmp" "$DIR/brief.json"
```
