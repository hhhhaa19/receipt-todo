# Receipt Todo · 小票待办

A small macOS desktop to-do widget that looks like a shop receipt. Each part of the day (上午 / 下午 / 晚上) is its own strip of paper. When a strip is done, click its perforation to tear it off: it curls and drops away with a synthesized paper-rip sound, and the rest of the receipt closes the gap.

| Thermal white 热敏白纸 | Kraft 牛皮黄纸 | Mid-tear 撕纸中 | After tearing 撕完 |
|---|---|---|---|
| ![thermal](docs/screenshots/thermal.png) | ![kraft](docs/screenshots/kraft.png) | ![tearing](docs/screenshots/tearing-thermal.png) | ![after](docs/screenshots/after-tear.png) |

Native SwiftUI + AppKit, macOS 14+, Apple Silicon. There's no network access and no account. Data stays in one JSON file.

## Install

Download `ReceiptTodo.zip` from the [Releases](../../releases) page, unzip it and move **ReceiptTodo.app** to `/Applications`.

- **Requirements:** a Mac with Apple Silicon (M1 or later) running macOS 14 Sonoma or newer.
- **First launch:** the app is ad-hoc signed, not notarized, so macOS blocks it the first time. Right-click (or Control-click) the app and choose **Open**, then **Open** again. Or try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.
- **Where your data lives:** `~/Library/Application Support/ReceiptTodo/` (`receipt.json`, plus an optional `brief.json`). Nothing leaves your Mac.
- **Build from source instead:** install the Command Line Tools (`xcode-select --install`), clone this repo and run `./scripts/build-app.sh`. The app is written to `dist/ReceiptTodo.app`. See [Build](#build).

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
| **Tear a section off** | Click the ✂ line along the bottom perforation of the section. The whole row is the click target, and hovering lifts the strip slightly. Task lines and *+ 添加* never tear. A torn section counts as finished (做完一件，撕掉一段). If it still has unfinished tasks, the app asks once: **还有 N 项没完成，撕掉就算完成？** Choosing **撕掉算完成** marks them done and tears the section; **取消** leaves everything as it was. The menu bar's *Tear Completed Sections* tears every finished section in turn. |
| Undo a tear | ⋯ menu on the receipt, or menu bar → *Restore Torn Sections*. |
| Move the widget | Drag the header (store name, receipt number and date), the totals and barcode at the bottom, or the 全部撕完 strip. These areas have no buttons, so any spot works. The position is remembered. |
| Paper theme | ⋯ menu on the receipt, or menu bar → 纸张 Paper. |
| 样式 Style: 融合 / 融合·系统 / 玻璃 / 纸张 | ⋯ menu or menu bar → 样式. **融合 Blend** (default) has no sheet at all. The wallpaper shows through almost as-is under a very light blur. Edges, notches and tear lines are thin ink strokes, and the text stays readable on its own, like vibrancy on the desktop. **融合·系统 Vibrant (测试)** is an experiment using macOS vibrancy: text and lines are blended with what's behind by the system (darkened on light areas, lightened on dark ones), like desktop widgets. It needs a light frosted backdrop in the receipt's shape. **玻璃 Glass** is frosted glass in the receipt's shape, like a macOS desktop widget: a live blur of whatever is behind it, a light wash of the wallpaper colour, a hairline edge and a soft shadow. **纸张 Paper** is the original opaque sheet. |
| 撕纸音效 Tear sound | ⋯ menu or menu bar. On by default. |
| 跟随壁纸配色 Match wallpaper | On by default (⋯ menu or menu bar). See below. |
| Window layer | Menu bar → 位置: **On Desktop** (default: sits behind all windows like a widget and stays on every Space), **Normal Window**, or **Float on Top**. |

The footer counts every task except reminders. It updates as soon as you check, uncheck, add, delete or tear, or when a brief merges. If a calendar merge (or a move or + chip) drops a new unfinished task into a section you already tore, that section comes back so the task isn't hidden.

| Tearing a section that isn't finished | Everything torn |
| --- | --- |
| ![tear confirm](docs/screenshots/tear-confirm.png) | ![footer after](docs/screenshots/footer-after.png) |

### 跟随壁纸配色 Wallpaper colours

The paper, ink and stamp colours follow the desktop wallpaper, on both the receipt and the unfolded newspaper. The app samples the part of the wallpaper **behind the widget** for the paper tint, and takes the stamp colour (the 完成 stamp, red text, newspaper section labels) from the most vivid colour of the whole image. The paper only takes a pale wash of the wallpaper's hue. Contrast is checked every time: ink stays at 7:1 or more on the paper, stamps at 4.5:1 or more. Colours fade over about a second when the wallpaper changes or you move the widget.

- **WallpaperMachine** live / scene / video wallpapers: the app reads `~/Library/Application Support/WallpaperMachine/status.json` to see which item is playing and uses that item's preview image (first frame of a GIF). The preview is assumed to fill the screen centred, cropped to the screen's shape.
- **Static macOS wallpapers**: the desktop picture of the widget's screen, if it is an image file.
- If neither can be read, the receipt keeps its built-in colours. No screen recording permission is needed.

In the **融合 Blend** style there is no veil, tint or shadow. Ink is light or dark depending on how bright the wallpaper is behind the widget. Each glyph gets a soft halo in the opposite tone, made stronger until ink reaches 4.5:1 against the darkest (or lightest) part of the wallpaper behind it, seen through the halo. The brief card gets a small local frost so it still looks tappable. The newspaper uses the glass look.

In the **玻璃 Glass** style the ink is chosen from how bright the wallpaper is behind the widget: dark ink on light areas, light ink on dark ones. The frosting is thickened until ink reaches 7:1 against the darkest (or lightest) part of that area, and stamps 4.5:1. The blur is a real behind-window blur, so it shows the live WallpaperMachine scene at every window level. The unfolded newspaper gets a lighter, more heavily frosted glass, because it floats over other windows.

Turn it off with **跟随壁纸配色 Match Wallpaper Colors**. The built-in colours come back exactly.

### New day and history

- Each day at midnight (and after the Mac wakes) a new receipt is printed with the next receipt number.
- Unfinished tasks from sections you didn't tear are carried over and marked `↻`. You can turn this off with *Carry Over Unfinished*.
- Yesterday's summary goes into menu bar → **历史小票 History**, which keeps 60 days of `done/total` and %.
- *Start New Receipt* prints a fresh receipt right away.

## Daily brief 今日简报

Any scheduled script or agent can write a daily brief as JSON. The app only *reads* that file. It makes no network calls and has no Gmail, Calendar or API access. The brief appears in two places:

1. **On the receipt**, today's calendar is **merged into 上午 / 下午 / 晚上**: each item sits at its start time alongside your own to-dos, so nothing is listed twice. A slim slip between the header and the day sections then holds only:
   - a one-line **作业 DUE** list of upcoming assignments (not due today);
   - a **folded newspaper** strip: `今日简报 THE DAILY BRIEF · 12月13日 / 投递 2 · 回信 1 · 邮件 3 · 要闻 5 ▸`.
2. **Click the folded strip** (or menu bar → *Unfold Daily Brief*) and it unfolds into **小步日报 THE DAILY STRIDE**. This is a large broadsheet page centred on screen, about 74 % × 86 % of it. It has a masthead, a date line and issue number, ruled columns, serif type and paper texture with fold creases, and it follows the paper theme (newsprint or aged kraft). The page holds:
   - **头版要闻:** news grouped 经济 / AI / AI INFRA; the first story is the large lead and each area shows at most 3 stories.
   - **求职版:** a count box, then replies with their actions, applications and new leads.
   - **邮件速递:** high-priority mail first, marked 急, with its action.
   - **今日日程:** the combined schedule and reminders, with a day sub-heading when the brief spans several days.
   - **作业**, and **编者按 NOTES** in a dashed box.

   Click outside the page, press **Esc**, or click **折起 FOLD ✕** to fold it back. Folding is animated too.

| Receipt (thermal) | Receipt (kraft) |
|---|---|
| ![](docs/screenshots/brief-thermal.png) | ![](docs/screenshots/brief-kraft.png) |

| Newspaper (newsprint) | Newspaper (kraft) | Unfolding |
|---|---|---|
| ![](docs/screenshots/newspaper-thermal.png) | ![](docs/screenshots/newspaper-kraft.png) | ![](docs/screenshots/newspaper-unfolding.png) |

**Path:** `~/Library/Application Support/ReceiptTodo/brief.json`, or `brief.json` inside `--data-dir`. Write it atomically: write a temp file in the same folder, then rename it over `brief.json`. The app watches the folder (a vnode event, plus a 60 s fallback poll) and reloads only when the file actually changes.

**Behaviour**
- **Missing file** shows a one-line `暂无简报 NO BRIEF YET`. **Invalid JSON** shows `简报格式有误 BRIEF UNREADABLE`. Neither crashes the app.
- **Lenient parsing:** every field is optional and unknown fields are ignored. An array element that fails to parse is skipped without dropping the rest of the file. Empty strings are treated as missing.
- **Calendar merge** (menu bar → *合并日历到今天 Merge Calendar into Day*, on by default):
  - On every reload, the following become items in the matching section: every `schedule` item (`class`, `event`, `deadline`, `reminder`) dated on the brief's `date`, plus assignments with `dueToday: true`.
  - Classes, events and deadlines are normal checkable tasks.
  - **Reminders** (`kind: "reminder"`, such as 💊 vitamins or 💧 water) appear inline in a lighter style, with a `( )` box, an emoji or ⏰ marker and a 提醒 tag. You can check them off, but they never count toward totals, section counts or the completion rate.
  - **No duplicates:** if a to-do with the same title and time already exists (typed by hand, or another copy of a recurring event), the calendar item is folded into that line. Titles are compared ignoring spaces, punctuation, full-/half-width brackets and emoji.
  - **Other days:** items dated on another day (e.g. tomorrow's copy of a recurring event) are never put on the receipt. They appear only in the newspaper's 今日日程 column, under a **明日 TOMORROW** sub-head.
  - **Deleting** a merged item hides it for the rest of that day: each source id is merged at most once per day.
  - Calendar items are never carried over to the next day.
- **Stale brief:** when the brief's `date` is not today, nothing is merged. The receipt shows only the folded newspaper strip, with its date in red.
- **Links:** clicking an item that has a `url` opens it in the default browser. Only http, https and mailto links are opened. A to-do added from a linked item shows `↗` to open it again.
- **Adding to-dos:** every item in the newspaper has a `+` that adds it as a to-do. The section depends on its time: 上午 before 12:00, 下午 before 18:00, 晚上 otherwise; items without a time go to 下午. Each task records its source id, so the same item is never added twice and shows `✓` once added.
- **Newspaper columns** scroll individually when they are long.
- **Tearing:** click the slip's ✂ line to tear it off like a section (no dialog, since the brief has no tasks to finish). It comes back when a brief with a newer `generatedAt` arrives, or via *Restore Torn Sections*.

**Schema (version 1)**, see [`docs/sample-brief.json`](docs/sample-brief.json) for a complete example:

```jsonc
{
  "version": 1,
  "date": "2026-12-14",                          // local date the brief is for
  "generatedAt": "2026-12-14T08:00:00",          // ISO 8601, offset optional (local time)
  "schedule": [{"id": "cal:…", "start": "…", "end": "…", "title": "…", "location": "…", "kind": "class|event|deadline|reminder"}],
  "assignments": [{"id": "asg:…", "course": "…", "title": "…", "due": "…", "url": "https://…", "dueToday": true}],
  "jobs": {
    "applied": [{"company": "…", "role": "…", "date": "2026-12-12", "url": "…"}],
    "replies": [{"company": "…", "summary": "…", "action": "Reply by Fri", "url": "…"}],
    "leads":   [{"company": "…", "role": "…", "url": "…"}]
  },
  "emails": [{"id": "mail:…", "from": "…", "subject": "…", "summary": "…", "action": "…", "priority": "high|normal", "url": "…"}],
  "news": [{"area": "economy|ai|ai_infra|embodied", "headline": "…", "summary": "one line", "url": "…"}],
  "notes": ["free-text one-liners"]
}
```

Times are displayed in the Mac's local time zone. Items without an `id` get a stable id from their content: `cal:title@start`, `asg:course:title`, `job:kind:company:role`, `news:headline`.

### Daily brief from your own bot

Any bot, agent or plain script can feed the receipt. It only has to write one JSON file.

- [`docs/brief-format.md`](docs/brief-format.md): every field, how the app uses it, and how to write the file safely.
- [`docs/brief-schema.json`](docs/brief-schema.json): JSON Schema (draft 2020-12) to validate your output.
- [`docs/daily-brief-prompt.md`](docs/daily-brief-prompt.md): a copy-paste prompt for Claude Code, Codex or any agent, with launchd and cron examples, plus a short no-AI script.

## Launch at login

Menu bar → **开机启动 Launch at Login** (this uses `SMAppService`). Put the app in `/Applications` first, because macOS registers the app at its current path. If macOS refuses (rare with ad-hoc-signed apps), add it by hand: System Settings → General → Login Items → **+** → ReceiptTodo.

## Data

`~/Library/Application Support/ReceiptTodo/receipt.json` holds today's receipt, the history and the settings. Menu bar → *Show Data Folder* opens it. You can point the app at another folder with `--data-dir <path>` or `RECEIPT_TODO_DATA_DIR`.

## Design notes

- **Not a WidgetKit widget.** WidgetKit widgets are static snapshots that only accept taps on buttons and App Intents. They can't track a drag, run a custom animation or play a sound, so the tear interaction is impossible there. Instead, this is a borderless, transparent `NSPanel` placed just above the desktop-icon layer. It behaves like a desktop widget but stays fully interactive.
- **Tear animation:** on hover the strip lifts slightly. On click it peels toward you (a 3D rotation around its top perforation plus curl shading), its edges turn ragged and it falls, rotates and fades. The window temporarily grows so the strip has room to fall, then the remaining strips close the gap with a spring animation.
- **Sound:** `TearSound.swift` synthesizes six short (0.27–0.39 s) variants at launch, and each tear plays a random one at a slightly random volume. Each variant is many tiny fibre clicks whose rate rises then decays, over a faint hiss, band-passed to about 0.7–5 kHz. No audio files are bundled.
- **Idle cost:** no timers or repeating animations, so the app uses ~0 % CPU when idle. The day change is driven by `NSCalendarDayChanged` and wake notifications.
- **`@Local` instead of `@State`:** in current SDKs `@State` is a macro whose plugin ships only with full Xcode. A tiny `@Local` property wrapper (in `Paper.swift`) wraps `State`, which lets the project build with the Command Line Tools alone.

## Demo / screenshot flags

```sh
B=dist/ReceiptTodo.app/Contents/MacOS/ReceiptTodo
$B --data-dir /tmp/rt-demo --demo --theme kraft --level floating --position 200,80 \
   --print-window-id --demo-tear morning --demo-tear-after 2 --slow-tear 3
# --demo-tear also accepts `brief`;
# --open-newspaper unfolds the newspaper on launch (prints NEWS_WINDOW_ID); --slow-unfold 4 slows the animation
screencapture -o -l <WINDOW_ID> shot.png
$B --write-sound tear.wav 4      # export the tear sound variants (tear-1.wav … tear-4.wav)
$B --wallpaper-palette           # palette + derived colours for the current wallpaper
$B --wallpaper-palette 3441006668@0.9,0.03,0.08,0.6 ~/Pictures/x.jpg   # WallpaperMachine id or image; @x,y,w,h = widget rect as screen fractions
```

The screenshots in `docs/screenshots/` were taken this way.

## Layout

```
Sources/ReceiptTodo/
  main.swift         app entry, menu bar item, widget window, CLI flags
  Model.swift        tasks, day rollover, history, brief auto-add, JSON persistence
  Brief.swift        brief.json model (lenient decoding), time helpers, file watcher
  BriefView.swift    the slim brief slip (upcoming assignments + folded newspaper)
  Newspaper.swift    the unfolded broadsheet page, unfold/fold animation and window
  ReceiptView.swift  receipt UI, rows, click-to-tear + animation
  Glass.swift        glass style: masked behind-window blur, glass theme (ink / stamp contrast)
  Wallpaper.swift    wallpaper source + watcher, palette extraction, wallpaper-tinted theme
  Paper.swift        paper shapes (zigzag / notches / ragged), textures, barcode, @Local
  TearSound.swift    procedural paper-tear sound
  Icon.swift         app icon drawn in code
scripts/build-app.sh builds dist/ReceiptTodo.app
```

## License

MIT. See [LICENSE](LICENSE).
