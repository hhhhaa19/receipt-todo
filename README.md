# Receipt Todo · 小票待办

A small macOS desktop to-do widget that looks like a shop receipt. Each part of the day (上午 / 下午 / 晚上) is its own strip of paper. When a strip is done, you tear it off along the perforation: it curls and drops away with a synthesized paper-rip sound, and the rest of the receipt closes the gap.

| Thermal white 热敏白纸 | Kraft 牛皮黄纸 | Mid-tear 撕纸中 | After tearing 撕完 |
|---|---|---|---|
| ![thermal](docs/screenshots/thermal.png) | ![kraft](docs/screenshots/kraft.png) | ![tearing](docs/screenshots/tearing-thermal.png) | ![after](docs/screenshots/after-tear.png) |

Native SwiftUI + AppKit, macOS 14+, Apple Silicon. There's no network access and no account. Data stays in one JSON file.

## Build

You only need the Command Line Tools (`xcode-select --install`). Full Xcode isn't required.

```sh
./scripts/build-app.sh          # → dist/ReceiptTodo.app (release build, icon, ad-hoc signed)
```

For a quick debug build, run `swift build`, then `swift run ReceiptTodo`.

## Run

```sh
open dist/ReceiptTodo.app
```

For everyday use, copy it into Applications first: `cp -R dist/ReceiptTodo.app /Applications/`.

The app has no Dock icon. It shows the receipt on your desktop and puts a **scroll icon in the menu bar**, which holds all the controls.

### Using it

| Action | How |
|---|---|
| Add a task | Click **+ 添加 ADD** in a section and type, e.g. `9:30 回邮件`. A leading time (`9:30`, `09：30`, `9.30`) is parsed into the time column. Press Return to add and keep typing, or Esc to stop. |
| Complete / un-complete | Click the `[ ]` box. |
| Edit | Double-click the task text, or right-click → 编辑 Edit. |
| Delete / move to another section | Right-click the task. |
| **Tear a section off** | Drag the strip just above the dotted perforation (where the ✂ is) **downward**. Short drags spring back. Once a section is fully done, a single click on that strip also tears it. The menu bar's *Tear Completed Sections* tears every finished section in turn. |
| Undo a tear | ⋯ menu on the receipt, or menu bar → *Restore Torn Sections*. |
| Move the widget | Drag the store name at the top. The position is remembered. |
| Paper theme | ⋯ menu on the receipt, or menu bar → 纸张 Paper. |
| Window layer | Menu bar → 位置: **On Desktop** (default: sits behind all windows like a widget and stays on every Space), **Normal Window**, or **Float on Top**. |

### New day and history

- Each day at midnight (and after the Mac wakes) a new receipt is printed with the next receipt number.
- Unfinished tasks from sections you didn't tear are carried over and marked `↻`. You can turn this off with *Carry Over Unfinished*.
- Yesterday's summary goes into menu bar → **历史小票 History**, which keeps 60 days of `done/total` and %.
- *Start New Receipt* prints a fresh receipt right away.

## Daily brief 今日简报

Any scheduled script or agent can write a daily brief that the receipt shows as a **今日简报 DAILY BRIEF** slip between the header and the day sections. The app only *reads* this file. It makes no network calls and has no Gmail, Calendar or API access.

| Brief (thermal) | Brief (kraft) | Full brief (all blocks) | Tearing the brief |
|---|---|---|---|
| ![](docs/screenshots/brief-thermal.png) | ![](docs/screenshots/brief-kraft.png) | ![](docs/screenshots/brief-thermal-full.png) | ![](docs/screenshots/brief-tearing.png) |

**Path:** `~/Library/Application Support/ReceiptTodo/brief.json` (or `brief.json` inside `--data-dir`). Write it atomically: write a temp file in the same folder, then rename it over `brief.json`. The app watches the folder (a vnode event plus a 60 s fallback poll) and reloads only when the file actually changes.

**Behaviour**
- **Missing file:** a one-line `暂无简报 NO BRIEF YET`. **Invalid JSON:** `简报格式有误 BRIEF UNREADABLE`. The app never crashes on a bad file.
- **Lenient parsing:** every field is optional and unknown fields are ignored. An array element that fails to parse is skipped without dropping the rest of the file.
- **Sub-blocks:** 日程 SCHEDULE, 作业 DUE (due-today items first, with an inverted time badge), 求职 JOBS (a `投递 · 回复 · 新机会` count line plus the items), 邮件 MAIL (high priority first, marked `‼`, with the action), 要闻 NEWS (grouped 经济 / AI / AI INFRA, at most 3 each) and 备注 NOTES. A block is hidden when it's empty.
- **Links:** clicking a line that has a `url` opens it (only http/https/mailto links are opened). A task added from a linked line shows `↗` to open it again.
- **Adding to-dos:** `+` adds the line as a to-do. Items with a clock time go to 上午 before 12:00, 下午 before 18:00 and 晚上 otherwise; items without a time go to 下午. Each task records its source id, so the same line is never added twice and shows `✓` once added.
- **Auto-add** (menu bar → *Auto-add Classes & Due Today*, on by default): on every reload, schedule items whose `kind` is `class` or `deadline`, and assignments with `dueToday: true`, are added automatically. This only happens when the brief's `date` is today. Every added source id is remembered for the day, so if you delete an auto-added task it is not added back that day.
- **Header:** click the title row to collapse the slip to a one-line summary. `更新于 HH:MM` shows `generatedAt`. If the brief is for a different day, it is labelled in red.
- **Height:** a long brief scrolls inside the slip (250 pt cap) so the widget stays on screen.
- **Tearing:** drag the brief slip down to tear it off like a section. It comes back when a brief with a newer `generatedAt` arrives, or via *Restore Torn Sections*.

**Schema (version 1)**, see [`docs/sample-brief.json`](docs/sample-brief.json) for a complete example:

```jsonc
{
  "version": 1,
  "date": "2026-12-14",                          // local date the brief is for
  "generatedAt": "2026-12-14T08:00:00",    // ISO 8601
  "schedule": [{"id": "cal:…", "start": "…", "end": "…", "title": "…", "location": "…", "kind": "class|event|deadline"}],
  "assignments": [{"id": "asg:…", "course": "…", "title": "…", "due": "…", "url": "https://…", "dueToday": true}],
  "jobs": {
    "applied": [{"company": "…", "role": "…", "date": "2026-12-12", "url": "…"}],
    "replies": [{"company": "…", "summary": "…", "action": "Reply by Fri", "url": "…"}],
    "leads":   [{"company": "…", "role": "…", "url": "…"}]
  },
  "emails": [{"id": "mail:…", "from": "…", "subject": "…", "summary": "…", "action": "…", "priority": "high|normal", "url": "…"}],
  "news": [{"area": "economy|ai|ai_infra", "headline": "…", "summary": "one line", "url": "…"}],
  "notes": ["free-text one-liners"]
}
```

Times are displayed in the Mac's local time zone. Items without an `id` get a stable id from their content: `cal:title@start`, `asg:course:title`, `job:kind:company:role`, `news:headline`.

## Launch at login

Menu bar → **开机启动 Launch at Login** (this uses `SMAppService`). Put the app in `/Applications` first, because macOS registers the app at its current path. If macOS refuses (rare with ad-hoc-signed apps), add it by hand: System Settings → General → Login Items → **+** → ReceiptTodo.

## Data

`~/Library/Application Support/ReceiptTodo/receipt.json` holds today's receipt, the history and the settings. Menu bar → *Show Data Folder* opens it. You can point the app at another folder with `--data-dir <path>` or `RECEIPT_TODO_DATA_DIR`.

## Design notes

- **Not a WidgetKit widget.** WidgetKit widgets are static snapshots that only accept taps on buttons and App Intents. They can't track a drag, run a custom animation or play a sound, so the tear interaction is impossible there. Instead, this is a borderless, transparent `NSPanel` placed just above the desktop-icon layer. It behaves like a desktop widget but stays fully interactive.
- **Tear animation:** while you drag, the strip peels toward you (a 3D rotation around its top perforation plus curl shading). On release, its edges turn ragged and it falls, rotates and fades. The window temporarily grows so the strip has room to fall, then the remaining strips close the gap with a spring animation.
- **Sound:** `TearSound.swift` synthesizes a 0.6 s clip at launch: band-limited noise plus randomly spawned "fibre snap" grains. No audio files are bundled.
- **Idle cost:** no timers or repeating animations, so the app uses ~0 % CPU when idle. The day change is driven by `NSCalendarDayChanged` and wake notifications.
- **`@Local` instead of `@State`:** in current SDKs `@State` is a macro whose plugin ships only with full Xcode. A tiny `@Local` property wrapper (in `Paper.swift`) wraps `State`, which lets the project build with the Command Line Tools alone.

## Demo / screenshot flags

```sh
B=dist/ReceiptTodo.app/Contents/MacOS/ReceiptTodo
$B --data-dir /tmp/rt-demo --demo --theme kraft --level floating --position 200,80 \
   --print-window-id --demo-tear morning --demo-tear-after 2 --slow-tear 3
# --demo-tear also accepts `brief`; --brief-full lifts the brief's scroll cap (for screenshots)
screencapture -o -l <WINDOW_ID> shot.png
$B --write-sound tear.wav        # export the synthesized tear sound
```

The screenshots in `docs/screenshots/` were taken this way.

## Layout

```
Sources/ReceiptTodo/
  main.swift         app entry, menu bar item, widget window, CLI flags
  Model.swift        tasks, day rollover, history, brief auto-add, JSON persistence
  Brief.swift        brief.json model (lenient decoding), time helpers, file watcher
  BriefView.swift    the 今日简报 slip
  ReceiptView.swift  receipt UI, rows, tear gesture + animation
  Paper.swift        paper shapes (zigzag / notches / ragged), textures, barcode, @Local
  TearSound.swift    procedural paper-tear sound
  Icon.swift         app icon drawn in code
scripts/build-app.sh builds dist/ReceiptTodo.app
```
