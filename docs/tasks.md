# Tasks

Tasks are plain markdown checkboxes written wherever they were born — in the meeting note, in today's daily, mid-paragraph. There is no task file to maintain and no index to rebuild: `:FzfKastenTasks` re-scans with `ripgrep` on every call (a few milliseconds for a few hundred notes).

That property matters more than it looks. Because the notes *are* the ledger, anything else that can edit markdown joins in for free — a mobile git client, another editor, a script. Tick a box on your phone, and the next scan sees it. Nothing to sync, nothing to teach.

```markdown
# Tasks
- [ ] (A) review the tech report due:2026-07-17
- [ ] get a quotation
- [x] already done
```

Priority `(A)` and a due date are optional; tasks sort by priority, then by due date. Checkboxes inside fenced code blocks and frontmatter are ignored, so a note documenting this syntax won't report its own examples as tasks.

A due date is `due:YYYY-MM-DD`, or `due:YYYY-MM-DDTHH:MM` when a time matters — ISO 8601, no space, so it stays one token you can drop anywhere in the line. Type it by hand, or let `:FzfKastenTaskDue` write it for you: `:FzfKastenTaskDue 2026-07-25` sets (or replaces) the due date on the current task, `:FzfKastenTaskDue 2026-07-25T15:00` adds a time, and `:FzfKastenTaskDue` with no argument clears it. It also takes a relative spec and works out the day: `tomorrow` (or `明日`), `+3d`, `2w`, a weekday name (`fri`, `金`, resolved to the nearest such day at or after today). What lands in the note is always the absolute date, though — the note is the ledger, and a bare `due:2026-07-25` reads the same in every editor and on your phone. The `<alt-a>` capture asks for a due the same way.

**It works from the task list too**, on the row under the cursor: there the command writes the note the row came from rather than the line you are on, redraws the list, and is put back by `u` — the list's undo, like every other action there. `:FzfKastenTaskDue fri` reads the same from a row as it does from the note, and `s` in the list asks for the date instead of taking it as an argument.

| Key | Action |
|---|---|
| `<enter>` | Open the note at the task's line |
| `<ctrl-x>` | Mark done in the note; the list refreshes in place |
| `<ctrl-d>` | Drop the task: out of the list, still in the note |
| `<ctrl-t>` | Add `require_tag`, promoting an inbox entry to a task |
| `<alt-a>` | Capture a new task with a guided input: text (seeded from what you typed), tags picked from those your notes already use, then a due date. Writes to the capture note and reopens the list |
| `<alt-/>` | Narrow the list by romaji: `kaigi` finds 会議. Needs a romaji backend (ttyskk or kensaku.vim); empty input clears it |
| `<alt-u>` | Put back the last line any of these rewrote |
| `<alt-s>` | Cycle the ordering: priority → due → added → priority |
| `<alt-r>` | Reverse whichever ordering is in force |
| `<alt-t>` | Narrow to one tag, chosen from the tags the tasks in view carry. `(all tags)` clears it |
| `<alt-e>` | Cycle the due filter: overdue → due by today → due this week → no due date → off |
| `<alt-x>` | Cycle what is shown: open → done and cancelled too → only those → open |
| `<alt-g>` | Cycle the grouping: by note → by tag → by due → flat |

## The list as a buffer — `:FzfKastenTaskList`

The picker is the right tool for **finding one task**: you type, you press enter, and its `<ctrl->`/`<alt->` bindings never come up. It is the wrong tool for **working down a list**, where you want `j`, `k`, `/`, `gg` and everything else you already know — and cannot have them, because fzf's prompt owns every unmodified key. No rebinding fixes that; the input field is the reason.

So `:FzfKastenTaskList` draws the same tasks into an ordinary scratch buffer, where the only keys defined are the actions:

```
Tasks — 14   ·   priority

A  today        draft the monthly report                   tasks/active.md:32
A  07/31 Fri  ▾ ship the v2 release  [0/1]                 tasks/active.md:26
A                 ↳ tag and publish it                     tasks/active.md:27
B  07/24 Fri    renew the domain                           tasks/active.md:25
C             ▸ tidy the release notes  [1/4]              tasks/active.md:40
```

**Priority and due date are columns**, each as wide as the widest thing in it, so the task text starts at the same place on every row. A column no row would use is not drawn. The due column reads from today: `today` and `tomorrow` by name, then month, day and weekday, and the full date once it is another year. The text is left as written, tags and all.

**A task's steps are folded under it** (`▸`) until you ask for them: the `[1/4]` already says they are there, and drawn they are four rows between you and the next thing due. `<tab>` on the task shows them (`▾`) and hides them again; on a step it folds the parent and lands on it. `<s-tab>` does every task at once. Set `list.fold = false` to start with everything showing.

| Key | Action |
|---|---|
| `<enter>` | Open the note at this task |
| `x` | Tick it off |
| `X` | Drop it, keeping the line |
| `m` | Mark it: add `require_tag` — promotes an inbox entry — and, under `block_id.on_tag`, mint its `^id` |
| `M` | Move it, and what is nested under it, to the capture note — see [Moving a task to the standing list](#moving-a-task-to-the-standing-list) |
| `c` | Capture a new task |
| `s` | Schedule it: ask for a due date (an empty answer clears it) |
| `u` | Put back the last line an action rewrote |
| `o` / `O` | Cycle the ordering / reverse it |
| `T` | Narrow to one tag |
| `D` | Cycle the due filter |
| `z` | Show the done and cancelled too, then only them |
| `=` | Cycle the grouping |
| `<tab>` / `<s-tab>` | Show or hide this task's steps / every task's |
| `i` | Switch between the task list and the inbox |
| `r` | Re-scan the notes |
| `q` | Close |
| `p` | Go into the preview; `<esc>` or `<c-q>` comes back |
| `P` | Show or hide the preview |
| `<c-d>` / `<c-u>` | Scroll the preview half a screen |
| `<c-f>` / `<c-b>` | Scroll the preview a page |
| `<c-e>` / `<c-y>` | Scroll the preview a line |

Everything else is Vim's, untouched: `j`, `k`, `gg`, `G`, `/`, `n`, `{`, `}`, `<c-d>`, `<c-u>`. No modifier is needed for anything, which is the point. The letters name what they do — **c**apture, **x** tick, **X** cancel, **m**ark, **M**ove, **s**chedule, **u**ndo, **o**rder — so the same letters can follow your prefix in a note (`<leader>kc` → `:FzfKastenTaskAdd`, `<leader>kx` → `:FzfKastenTaskToggle`, `<leader>kX` → `:FzfKastenTaskCancel`, `<leader>km` → `:FzfKastenTaskTag`, `<leader>kM` → `:FzfKastenTaskMove`, `<leader>ks` → `:FzfKastenTaskDue`) and a key means one thing in both places.

`s` asks for the due date and takes what `:FzfKastenTaskDue` takes (`fri`, `+3d`, `2026-07-25`); the command itself works on the row under the cursor too. Either way it writes the note that row came from, and `u` puts it back like any other action.

**It is a listed buffer**, so a bufferline shows it as a tab and you switch back to it the way you switch to any open file — `<s-h>`/`<s-l>`, `:b`, `<c-^>`. That matters more than it sounds: a list you glance at all day should not need a keystroke to summon each time. Switching back re-scans the notes and puts the preview back, so what you return to is the current state, not the state you left. Set `list.listed = false` to keep it out of the buffer list.

**The buffer is never written and is not the ledger** — the notes still are. Every action goes through the same writers the picker uses, and the buffer is redrawn from disk afterwards. Close it and nothing is lost. Complete a task and the next moves up under the cursor, so a run of them is one keypress each.

**It keeps up with writes from outside it.** Capture a task with `:FzfKastenTaskAdd` from the note you are writing, tick one off in the picker, set a due date from a row — the list redraws itself wherever it is on screen, so a list open in a split beside you is never behind the notes. `r` is still there for a note edited by hand or by something else entirely. (Editing a note in a buffer is a different matter: the list reads the notes from disk, so those changes show up when you save.)

### The preview

Under the list is a split showing the task's note around its line, centred on it and following the cursor:

```
Tasks — 14   ·   priority
write a test that uploads a 2 GB file  ← what happens when an upload times…
────────────────────────────────────────────────────────────
  134  # Hardening the upload
  136  - read the error logs first, as soon as they come in
  138  - what happens when an upload times out halfway
▶ 139    - [ ] write a test that uploads a 2 GB file #todo
  140  - a way to resume an upload from where it stopped
```

**It is an ordinary window, which is the whole design.** `p` goes into it and every Vim key works there — `j`, `gg`, `/`, `<c-d>`, `<c-w>p` — because nothing has been reimplemented. `<esc>` or `<c-q>` comes back to the list; deliberately not `q`, which closes the list, since one key meaning "leave this window" in one place and "close the whole thing" in another is a coin toss you make every time.

Without leaving the list, **all three of Vim's scroll pairs are pointed at it** — `<c-d>`/`<c-u>` by half a screen, `<c-f>`/`<c-b>` by a page, `<c-e>`/`<c-y>` by a line. They mean exactly what they mean anywhere in Vim; only the window they act on is different, so there is no scroll vocabulary to learn.

Pointing *all* of them there makes the rule one line — **scrolling is the preview, the list moves by cursor** — instead of some keys going one way and some the other. They are free to reuse because you move through the list with `j`/`k`, `gg`, `G` and `/`, not by scrolling it; and with no preview up they fall through to what Vim would have done to the list anyway.

The preview reads a **loaded buffer** in preference to the file, so a note you have open and edited but not written previews as it actually is, not as the file on disk is lagging behind it.

It belongs to the list rather than to the window it sits under, so it goes away the moment the list does — `<enter>` onto a note, a walk back through the jumplist, `:bnext`, closing the window. What it will not do is close while you are reading it: stepping in with `p` leaves the list on screen, and that is what it checks.

```lua
tasks = {
  list = {
    open = "full",   -- or "split" / "vsplit" / "tab"
    listed = true,   -- keep it in the buffer list, so a bufferline shows it
    source = true,   -- the note:line, right-aligned as virtual text
    preview = {
      enabled = true,
      height = 0.5,  -- a fraction of the list window below 1, a line count above
    },
    -- Every key is configurable, the preview's included. Each entry is a key,
    -- a list of keys (all bound to that action), or false to leave it to Vim.
    keys = {
      done = "x", cancel = "X", add = "c", tag = "m", move = "M", due = "s", sort = "o",
      filter_tag = "T", filter_due = "D", closed = "z", group = "=",
      preview = "p", preview_toggle = "P",
      preview_back = { "<Esc>", "<C-q>" },   -- pressed inside the preview window
      preview_half_page_down = "<C-d>", preview_half_page_up = "<C-u>",
      preview_page_down = "<C-f>",      preview_page_up = "<C-b>",
      preview_down = "<C-e>",           preview_up = "<C-y>",
    },
  },
}
```

`open = "full"` takes the current window, so `<enter>` opens the note in place and `<c-o>` comes back. The split variants leave the window you were reading in, and `<enter>` opens the note *there* — so the list stays on screen beside it.

### Colours

The list is drawn, not parsed -- it has no syntax file and no parser -- so
what a note's highlighting would colour, the list colours by hand, through
highlight groups of its own: `FzfkastenTag` (`#budget`, every tag on a row, by
the same `patterns.tag` the scanner reads them with), `FzfkastenPriorityA` /
`B` / `C` (the priority column, a colour per letter so a list in priority
order reads as bands; any other letter is `FzfkastenPriority`), the due column
by how near the day is -- `FzfkastenOverdue`, `FzfkastenDueToday`,
`FzfkastenDue` (within a week) and `FzfkastenDueLater` -- `FzfkastenMeta` (the
`▸`/`▾`/`↳`, the `[1/3]` subtask count, the `←` context and the note name at
the right edge), `FzfkastenClosed` (a done or cancelled row, whole) and
`FzfkastenGroup` (a group's heading). They link to `Special`,
`DiagnosticError` / `DiagnosticWarn` / `DiagnosticInfo` (`Statement`),
`Error`, `WarningMsg`, `Constant`, `Comment`, `Comment`, `Comment` and `Title`
by default; a colorscheme, or `vim.api.nvim_set_hl(0, "FzfkastenTag", { ... })`
in your config, restyles them.

Some of the colour is background rather than text, so that what matters is
found by looking at the list instead of reading it. A row that is **overdue or
due today is tinted whole** (`FzfkastenOverdueLine`, `FzfkastenTodayLine`); the
row under the cursor gives its tint up while the cursor is on it, so the cursor
line stays visible. A **block of the priority's colour** runs down the left
edge (`FzfkastenPriorityABar` / `BBar` / `CBar`, `FzfkastenPriorityBar` for any
other letter), so a list in priority order reads as bands. The **heading is a
bar** (`FzfkastenBar`) that counts what is running out -- `overdue 2`, `today
1`, `this week 3` (`FzfkastenOverdueChip`, `FzfkastenTodayChip`) -- and a
group's heading draws a rule to the window's edge. None of that is in the
buffer's text: a yank and `/` see the rows as written.

No standard group promises a faint red to put behind a line, so these are
mixed from the scheme's own `DiagnosticError` and `DiagnosticWarn` colours and
its `Normal` background, and mixed again when the colorscheme changes. Set any
of them yourself and yours is kept.

## Ordering the list

The list opens ordered by priority, then by due date — what you flagged, then what runs out. `<alt-s>` cycles that to two other orderings, and `<alt-r>` flips whichever one is in force:

| Ordering | Reads as |
|---|---|
| `priority` | What you decided matters, then what runs out first. The default |
| `due` | What runs out first, whatever you decided about it |
| `added` | The order they were written down: the note's date, then position in the note. Captures append, so within one note this is capture order |

A task with no due date sorts **last** under `due`, not first — no due date means "not urgent", and a sentinel that sorted first would let undated tasks drown the ones that actually run out. The same goes for a note with no date under `added`.

The ordering shows in the prompt (`Tasks (due, reversed)> `) so a short list reads as "ordered differently" rather than "all there is". The default ordering is left unsaid: a prompt that always carries a tag is one you stop reading.

Changing the order reopens the picker, carrying your query over — the entries move, what you typed to narrow them doesn't. Reversing points the list the other way; it does **not** scramble the steps of a job, which stay in the order they are written under the item they belong to.

## Narrowing and dividing the list

Four more toggles, in the picker and the list buffer alike. Each one shows in
the prompt (`Tasks (#budget, overdue)> `) and in the list's heading
(`Tasks — 3   ·   priority   ·   #budget · overdue`), for the same reason the
ordering does.

| | Picker | List | What it does |
|---|---|---|---|
| Tag | `<alt-t>` | `T` | Keeps the tasks filed under one tag, chosen from the tags the tasks in view carry. A step of a tagged job counts as tagged |
| Due | `<alt-e>` | `D` | `overdue` → `due by today` → `due this week` (the next seven days) → `no due date` → off. Each of the first three includes the one before it, since what was due on Tuesday is still due by Friday |
| Closed | `<alt-x>` | `z` | Shows the done and cancelled too, marked `✓` / `✗`, then only them — where to look for "did I already do this?". `<ctrl-x>`/`x` on a done row reopens it |
| Group | `<alt-g>` | `=` | Divides the list by note, by tag, or by due date (overdue, today, within a week, later, none) |

**A step takes its job's due date** when it has none of its own, for both the
filter and the grouping: "due this week" that dropped the steps would show the
job without the work in it. `require_tag` is never a filter or a group of its
own — every task carries it.

**Grouping by tag puts a task under every tag it has**, and the untagged
last. A step is drawn under its parent only when the parent is in the same
group; otherwise it carries the parent along as context (`step  ← job`), the
way a step whose parent was filtered out does.

In the list buffer a group is a heading over its rows (`#budget  (3)`), which
no action treats as a task. The picker has no rows that are not entries, so
there the group's name leads each row instead (`Overdue │ (A) file the
report`) — which also lets you type `overdue` or `#budget` to narrow to one.

A filter that leaves nothing still opens the picker, so the next press of the
same key moves on instead of throwing you out. The list remembers its filters
and grouping when you close and reopen it, as it does the ordering.

## Subtasks, and the context a task line loses

A job with steps is written the way you'd write it anyway — a checkbox indented under another:

```markdown
- [ ] (A) ship the v2 release #todo due:2026-07-31
  - [x] write the release notes
  - [ ] tag and publish it
```

**A checkbox nested under a task is a task too, and inherits `require_tag` from it.** Deciding an item is yours is a decision about the whole item; re-tagging every step of it is bookkeeping with nothing to show for it. Inheritance only ever flows down from a checkbox that carries the tag, so a meeting note's action items for other people — nested checkboxes just the same — stay out of the list exactly as before.

The list keeps a subtask under the item it belongs to, and says how far along that item is:

```
- [ ] (A) ship the v2 release  [1/2]  [due 2026-07-31]
    ↳ tag and publish it
```

Subtasks sort with their parent rather than on their own priority — a `(A)` step of a `(C)` job stays where it can be read as a step, instead of being scattered to the top of the list on its own.

**A task also carries the line it hangs off, when there is no parent row above it to read that from:**

```
- [ ] what happens when an upload times out
  - [ ] write a test that uploads a 2 GB file #todo
```

```
write a test that uploads a 2 GB file  ← what happens when an upload times out
```

That happens when the line above is a plain bullet (no checkbox, so nothing to indent under), or when the parent task was filtered out of the view — an open step under a finished item, say. Either way the task line stops being a fragment you have to open the note to understand. The same context shows up in the inbox, where a checkbox is most likely to be missing the words that made it make sense.

If your notes are written in Japanese, fzf's own filter needs you to type Japanese to match them. **`<alt-/>` lets you narrow by romaji instead**: it asks for a query (seeded from whatever you had typed), turns it into a matcher, and reopens the picker showing only what matches — so `kaigi` surfaces 会議 without leaving your keyboard's Latin layout. Empty input clears the filter; the prompt gains `(romaji)` while one is active. The key only appears when something is installed that can do the conversion — it is an optional dependency, not required.

The same `<alt-/>` drives link insertion (`:FzfKastenInsert`) and a romaji **content search** in `:FzfKastenSearchContent` — that last one is where it pays off most, since note bodies are mostly Japanese while filenames often are not.

**The note finder does it without a second key.** In `:FzfKastenFindNotes`, a query beginning with `/` is romaji: type `/kaigi` and the list narrows to notes matching 会議. Anything else is fzf's own matching, untouched — `nvmcfg` still finds `nvim/config/init.lua`, and so do `'exact`, `!not` and `^prefix`. The header says so, with the example rather than a description of one:

```
prefix / for romaji:  /kaigi → 会議
```

The `/` token is borrowed from [fzf-jp-extension](https://github.com/takumayokoo/fzf-jp-extension), which patches it into fzf itself; doing it outside keeps stock fzf. With no backend installed the header stays quiet and `/` has no meaning at all — it is a character like any other.

**Ordinary typing never leaves fzf.** A plain query is matched by fzf itself, with its own operators — `'exact`, `!not`, `^prefix`, `$suffix` all work, and no process is started for a keystroke. Only a query that *starts* with `/` is romaji, and fzf is told to ask about those and nothing else: `change` is unbound until you type `/` on an empty query, and unbound again the moment the query stops starting with one. A `/` typed inside a query is just a `/`, which paths are full of.

What answers a `/` query is a script fzfkasten writes next to a copy of the note index, which fzf runs itself: it asks the migemo for a pattern and hands it to `rg`. Neovim is not involved. Two things have to be true for that, and when either is not, the finder falls back to asking Neovim on every keystroke (`vim.fn.matchfuzzy()` for plain queries, the migemo in Lua for romaji):

- **fzf 0.45 or newer**, for its `transform` action.
- **a romaji backend fzf can run**, which means ttyskk. kensaku runs on denops and a backend you passed as a table is Lua; neither can be run by a shell.

Opening the picker builds the index: one `rg --files` pass for the list and one `rg` pass for every heading in the collection, started together. The headings are then **kept between openings**, and only notes never seen before are read again — so opening it a second time costs the file walk alone.

Over 491 notes, measured on Linux and on WSL2:

| | Linux (NVMe) | WSL2 |
|---|---|---|
| opening it, cold | 15 ms | 455 ms |
| opening it again | 6 ms | the file walk alone |
| per keystroke, plain query | 0 | 0 |
| per keystroke, `/romaji` | 26 ms | 58 ms |

The WSL2 column is why it is written this way. `vim.fn.glob("**/*.md")` — which walks the tree from inside Neovim, one directory at a time, `.git` included — took **6.2 seconds** there against 11 ms on Linux; reading each note for its headings took another 3.5 s; and a `fzf --filter` per keystroke cost 166 ms against 4.5 ms. Nothing about that setup was unhealthy and none of it was visible — the picker simply opened ten seconds later and then answered a fifth of a second behind the keyboard.

What keeping the headings trades away is a heading edited by something that is not this Neovim: a `git pull`, another machine, Claude writing to a note in a pane. The file *list* is walked every time, so a **new note is never missed**; it is the heading text of a note already read that can lag, and at worst a romaji query does not reach a heading it should. Writing the note in this Neovim drops it from the cache at once, and the whole cache is thrown away after `find.headings_stale_after` seconds:

```lua
find = {
  headings_stale_after = 300,  -- raise it where reading the collection is slow
                               -- (455ms vs 42ms on WSL2); 0 reads them every time
}
```

The romaji backend is asked once per keystroke while a `/` query is being typed, so its speed is the typing latency there. `:checkhealth fzfkasten` times it and says so.

### Romaji backends

Reaching 会議 from `kaigi` takes a migemo — a converter that reaches the *kanji*, which needs a reading-to-headword dictionary and not just a kana table. Two programs can do it, and fzfkasten will use either:

| | what it is | what it costs |
|---|---|---|
| [ttyskk](https://github.com/barewalker/ttyskk) | `ttyskk migemo`, reading the SKK dictionaries already on the machine | nothing beyond itself; ~20ms per query, once indexed |
| [kensaku.vim](https://github.com/lambdalisue/kensaku.vim) | a denops plugin | Deno, plus a 2.1MB dictionary downloaded on first use |

`romaji.backend` decides. The default `"auto"` tries ttyskk first and falls back to kensaku, so a machine with either just works.

`romaji.headings` decides what a romaji query is matched against. Filenames alone are thin ground: a collection can be written entirely in Japanese and still be filed under ASCII names — of 464 notes measured, 32 had any Japanese in the filename against 135 that carried it in their headings, 1654 headings' worth. So a note matches on its path *and* its own headings by default. Set it to `false` for paths only. Bodies are never searched here — that is `:FzfKastenSearchContent`.

```lua
romaji = {
  backend = "auto",              -- or "ttyskk" / "kensaku" / false / a table of your own
  ttyskk = { cmd = "ttyskk", limit = nil, timeout = 5000 },
}
```

Naming one pins it: asked for ttyskk on a machine without it, `<alt-/>` stays hidden rather than quietly starting Deno instead. `false` turns the key off entirely. To supply your own, pass a table with `available()`, `regex(romaji)` (a `\m` Vim regex) and `rg_regex(romaji)` (a ripgrep pattern) — both flavours are needed, because the pickers filter in Lua while content search shells out to `rg`, and handing `rg` a Vim pattern does not fail, it matches nothing.

**If you use ttyskk, build its reading index once:**

```
ttyskk migemo --build-index
```

It takes about half a second and is not built for you. Without it, `ttyskk migemo` re-reads the SKK dictionaries on every call — 270ms against 20ms measured here — and the note finder calls it on every keystroke of a `/` query, so the picker appears to freeze while you type.

`:checkhealth fzfkasten` reports which backend answered and how long it took to answer, which is the number that decides whether `/kaigi` feels instant.

## Choosing what counts as a task

By default *every* checkbox is a task. If you also use checkboxes for things that aren't tasks — acceptance criteria in a spec, a packing list — you have two ways out, and they suit different habits.

Opt out per note, with `tasks: false` in its frontmatter:

```markdown
---
title: Deployment spec
tasks: false
---
## Acceptance criteria
- [ ] clone works        # not a task
```

Or opt in per section, by only collecting below task headings:

```lua
require("fzfkasten").setup({
  tasks = { scope = "headings" },  -- only checkboxes under "# Tasks", "# ToDo", ...
})
```

Prefer `tasks: false` when the non-tasks cluster in a few notes, and `scope = "headings"` when they're scattered. Note that `scope = "headings"` asks you to move a checkbox under a heading before it counts — a small copying step, which is exactly the kind of friction that kills task systems. Reach for it only if the opt-out isn't enough.

## Configuration

```lua
tasks = {
  scope = "all",  -- "all" | "headings"
  -- Lua patterns matched against lowercased heading text (scope = "headings").
  headings = { "^tasks?%f[%A]", "^to%-?dos?%f[%A]", "^タスク", "^やること" },
  ignore = {
    frontmatter_key = "tasks",  -- `tasks: false` opts a note out; false disables
    dirs = { "templates" },     -- directories (relative to `home`) never scanned
  },
  -- Skip notes older than N days; nil scans everything.
  since_days = nil,
  always = {},  -- notes always scanned regardless of `since_days`
  move_leaves = "link",  -- what :FzfKastenTaskMove leaves behind: "link", "embed" or false
  capture_note = nil,  -- where :FzfKastenTaskAdd appends; nil = first `always` entry
  date_keys = { "date", "created" },  -- frontmatter keys holding a note's date
  date = nil,  -- function(path, lines, frontmatter) -> "YYYY-MM-DD"|nil
  patterns = {
    -- A ripgrep regex (not a Lua pattern), see "Redefining the syntax" below.
    scan = [[^\s*[-*]\s+\[[ xX-]\]\s+]],
    open = "^%s*[-*]%s+%[ %]%s+(.+)$",
    done = "^%s*[-*]%s+%[[xX]%]%s+(.+)$",
    cancelled = "^%s*[-*]%s+%[%-%]%s+(.+)$",
    toggle = "^(%s*[-*]%s+%[)([ xX-])(%])",  -- captures (before)(mark)(after)
    priority = "^%((%u)%)%s+",
    due = "due:(%d%d%d%d%-%d%d%-%d%d[T%d:]*)",  -- ISO day, optional THH:MM
  },
  marks = { open = " ", done = "x", cancelled = "-" },  -- what `toggle` writes
  new_checkbox = "- [ ] ",  -- literal `:FzfKastenTaskTag` puts in front of prose
  require_tag = nil,  -- e.g. "todo": only #todo checkboxes are tasks
  done_stamp = {      -- written on completion, removed on reopen; false disables
    format = " done:%Y-%m-%d %H:%M",
    pattern = "%s*done:(%d%d%d%d%-%d%d%-%d%d %d%d:%d%d)",
  },
  cancel_stamp = {    -- the same, for a task you dropped; false disables
    format = " cancelled:%Y-%m-%d",
    pattern = "%s*cancelled:(%d%d%d%d%-%d%d%-%d%d)",
  },
  cancel_strike = "~~",  -- wrapped around a cancelled task's text; false disables
  filter = nil,  -- function(task) -> boolean; false drops the task
  on_collect = nil,  -- function(tasks) called after each collect
}
```

## Whose task is it? — `require_tag` and the inbox

Not every checkbox in your notes is a job for you. Meeting minutes record action items for other people; a spec's acceptance criteria are checkboxes that are nobody's task. `require_tag` settles it by asking you to say so:

```lua
tasks = { require_tag = "todo" }   -- only `- [ ] ... #todo` is a task of mine
```

```markdown
## Minutes
- [ ] revise the manual (Alice)      → not mine, never in my list
- [ ] send the quote #todo           → mine
```

Tagging is a decision, not bookkeeping: writing `#todo` is the moment you accept the work. That is why the tag beats guessing from shape — "parenthesis means owner" looks tempting until you meet `- [ ] (A) ship it`, `- [ ] fix the workflow (repairs)` and `- [ ] submit (due May)`, all parentheses and none an owner.

The obvious risk is forgetting the tag, so nothing is thrown away for lacking one. **`:FzfKastenTaskInbox` lists exactly the checkboxes `require_tag` left out.** Triage there with `<ctrl-t>`: the entry is tagged in its note and moves straight to the task list, cursor still in place, so a run of them takes one keypress each. An untagged task is waiting, not lost — which is what makes it safe to require the tag at all.

The inbox catches what you missed, but the cheaper moment is while you are still writing. **`:FzfKastenTaskTag` raises the line under the cursor to a task**, and it starts from wherever the line already is:

```markdown
send the quote           → - [ ] send the quote #todo
- send the quote         → - [ ] send the quote #todo
- [ ] send the quote     → - [ ] send the quote #todo
```

Realising mid-sentence that a line is yours to do is the moment to say so, and prose is where that realisation lands — so the command bullets it, boxes it and tags it in one keystroke rather than three edits. It takes a range, which is what makes an old note tractable: select the meeting minutes you never triaged and `:'<,'>FzfKastenTaskTag` the lot.

It edits the buffer, not the file, so it works mid-edit on unsaved text — unlike the inbox's `<ctrl-t>`, which reaches into a note you may not have open. What it will not do is write a task the list would never show: headings, frontmatter, fenced examples and (under `scope = "headings"`) anything outside a task section are left alone, because the same rules that decide what `:FzfKastenTasks` scans decide what this tags. A key that silently writes an invisible task would be worse than no key.

A tag you have to remember is a tag you will forget, so put it in the template you already type. With [LuaSnip](https://github.com/L3MON4D3/LuaSnip), a checkbox snippet that emits the tag costs nothing at the keyboard:

```lua
s("todo", fmt("- [ ] <> #todo", { i(0) }, { delimiters = "<>" }))
```

Leave `require_tag` unset and every checkbox is a task, with no inbox to keep.

For anything the tag can't express, `filter` runs on every task with everything parsed, so it can key off `due`, `priority`, `rel`, `date` or `done`. Return `false` to drop; anything else keeps. A `filter` that raises keeps the task and warns once — losing work to a config error would be the worse failure.

## Recording when you finished

`done_stamp` writes the time into the line as a task is completed, and removes it if the task is reopened:

```markdown
- [ ] send the quote #todo @work due:2026-07-20
      ↓ <ctrl-x> in the picker, or :FzfKastenTaskToggle on the line
- [x] send the quote #todo @work due:2026-07-20 done:2026-07-16 14:32
```

`format` is an `os.date` format and `pattern` must match what it writes, capturing the timestamp — that capture becomes `task.done_at`, and it is how the stamp gets stripped again. Set `done_stamp = false` to write nothing.

The stamp records *when*, never *whether*: **the checkbox stays the only source of done-ness.** It is tempting to keep the state in a tag instead — `#todo` becoming `#done` — but any other editor ticking the box knows nothing about your tags, and then the box says done while the tag says open, with no way to tell which is right. One state, one place.

## Dropping a task

Not everything you accept gets done; some of it stops being worth doing. Deleting the line would be the obvious move and the wrong one — that a job was once on your list is a fact about the project, and it is the only trace that you thought about it at all. `<ctrl-d>` in the picker, or `:FzfKastenTaskCancel` on the line, drops a task without losing it:

```markdown
- [ ] (A) redraw the figures #todo due:2026-07-20
      ↓
- [-] (A) ~~redraw the figures #todo due:2026-07-20~~ cancelled:2026-07-17
```

It leaves the task list the same way a completed one does, and the same command puts it back. Ask for it with `collect({ cancelled = true })` when you want to know what you dropped.

**A dropped task is not a finished one, so it does not become `- [x]`.** That would put it in "what did I finish last week", which is a lie your own notes would tell you later; `cancel_stamp` is separate from `done_stamp` for the same reason. Cancelling something already done is refused rather than guessed at, since the two claims contradict each other.

The strikethrough is decoration, and the mark is the state — `marks.cancelled` alone decides, and if a stray `~~` disagrees the mark wins. It is there because `[-]` is not a checkbox to GitHub or a phone's markdown viewer, which show it as literal text; struck-through text still reads as dropped wherever the note is read, which matters when the notes are synced and read outside Neovim. Set `cancel_strike = false` for the mark alone — `false` rather than `nil`, for the reason described under [Redefining the syntax](#redefining-the-syntax).

Note where the wrap sits: **inside the priority, outside the stamp.** `patterns.priority` is anchored to the start of the task's text, so `~~(A) redraw~~` would hide the `(A)` for as long as the task stayed cancelled — and the cancelling is not itself cancelled, so the stamp stays out of the strike too.

## Moving a task to the standing list

A task gets written where it comes up — in the daily note, in the minutes of a meeting — and that is the right place to write it and the wrong place to keep it: a dated note is one you stop opening, and under `since_days` its untagged checkboxes drop out of the inbox. **`:FzfKastenTaskMove` moves the task under the cursor to the capture note** (`capture_note`, or the first `always` entry), and `M` does the same for a row of the task list or the inbox:

```markdown
daily/2026-12-05.md                     tasks/active.md
- [ ] send the quote                    - [ ] send the quote #todo ^k3x9aa
  - [ ] ask for the numbers      →        - [ ] ask for the numbers
↓
- [[active#^k3x9aa|send the quote]]
```

Everything nested under the task goes with it — steps, notes, a fenced block — brought out to the margin. `require_tag` is added, since moving a task to the standing list is deciding to do it. Only an open task is moved.

`move_leaves` says what stays where the task was: `"link"` (the default; the daily still says what you noted that day, and follows to the task), `"embed"` (`![[active#^id]]`, which shows the task as it is now) or `false` (nothing). A link needs something to point at, so the task is given a `^id` if it has none.

The move writes both notes, so **it is `u` in the list or `:FzfKastenTaskUndo` that puts it back — in both notes at once — not Vim's `u`.** Called in a note with unsaved changes, the command saves the note first; it refuses if the capture note has unsaved changes. Links elsewhere that pointed at the task's old place (`[[2026-12-05#^id]]`) are not rewritten.

## Undoing a keypress in the picker

`<ctrl-x>` on the wrong row is easy: the task is done, the list refreshes, and the row you meant is now where your cursor is. **`<alt-u>` puts the line back**, once per keypress, walking back through `<ctrl-x>`, `<ctrl-d>` and `<ctrl-t>` alike. `:FzfKastenTaskUndo` does the same after you have closed the picker.

**Vim's `u` cannot do this, and looks like it can.** The picker writes the note, not a buffer — usually a note you don't even have open. When you do have it open, `u` rolls the buffer back and leaves the note on disk as it was, so the task list still shows it done, the buffer now disagrees with the file, and nothing says why. That gap is what this key is for.

Edits you make in a note yourself — `:FzfKastenTaskToggle`, `:FzfKastenTaskCancel`, `:FzfKastenTaskTag` — are `u`'s to undo, as any edit is, and are deliberately not recorded here. Two undo stacks over one edit would fight: `u` would put the line back in the buffer and this would put it back in the file the buffer no longer agrees with.

An undo that would overwrite an edit made since is refused rather than forced through. If the line has changed — by hand, from your phone, by anything — it says so and leaves it alone; your text is worth more than the undo.

To review what you finished, ask for completed tasks and read their stamps:

```lua
local done = require("fzfkasten").collect_tasks({ done = true })
```

## Redefining the syntax

`patterns` and `marks` between them define what a task looks like, and all of it is yours to change. Three of the patterns work together and have to agree:

- `scan` finds which notes are worth reading. It is a **ripgrep regex**, not a Lua pattern — the two are different languages, so it can't be derived from `open`/`done` for you. Keep it a superset of both, or set it to `false` to skip the pre-filter and read every note (slower, but it can't disagree with anything).
- `open`, `done` and `cancelled` decide what each line is, and capture the task's text.
- `toggle` captures `(before)(mark)(after)` around the mark, and `marks` says what to write into it. Its mark class has to admit every mark in `marks`, or the states it leaves out become unreachable. It also pins down where the checkbox ends and the text starts, which is how a task gets rewritten in place.

`new_checkbox` has to be redefined alongside them for the same reason `scan` does: it is the literal `:FzfKastenTaskTag` writes in front of prose, and a pattern matches many strings without saying which one to produce.

Taken together, they let you use a different notation end to end:

```lua
tasks = {
  patterns = {
    scan = [[^\s*[-*]\s+\([ xX-]\)\s+]],     -- ripgrep regex
    open = "^%s*[-*]%s+%( %)%s+(.+)$",       -- - ( ) buy milk
    done = "^%s*[-*]%s+%([xX]%)%s+(.+)$",    -- - (x) buy milk
    cancelled = "^%s*[-*]%s+%(%-%)%s+(.+)$", -- - (-) buy milk
    toggle = "^(%s*[-*]%s+%()([ xX-])(%))",
    priority = "^%[(%u)%]%s+",               -- - ( ) [A] buy milk
    due = "due:(%d%d%d%d%-%d%d%-%d%d[T%d:]*)",
  },
  marks = { open = " ", done = "x", cancelled = "-" },
  new_checkbox = "- ( ) ",                   -- what `:FzfKastenTaskTag` writes
}
```

Note `scan = false` rather than `nil`: `setup()` merges your table over the defaults, so a `nil` leaves the default in place. The same applies to any other option you want to switch off.

`since_days` earns its keep once your notes are a few years deep: old notes carry checkboxes you'll never revisit, and they drown the ones you will. Pair it with `always` for a standing list that shouldn't age out:

```lua
tasks = { since_days = 60, always = { "tasks/active.md" } }
```

That same standing note is the natural target for **`:FzfKastenTaskAdd`**, which captures a new task to one fixed place — no note to open, no "does this belong to today?" to answer. It defaults to your first `always` entry, so the note you already keep always-scanned is where captures land and where they surface; set `capture_note` to point somewhere else. Bind it to a key and one press then a line is the whole capture; triage later with the inbox. If `require_tag` is set, the tag is added for you, so a capture is a task straight away rather than an inbox entry. The same capture is a keypress away from inside `:FzfKastenTasks` itself: press `<alt-a>` and a guided input takes the task text (seeded from whatever you had typed to filter), lets you pick tags from the ones your notes already use, and asks for a due date — so noticing a new task while working the list doesn't mean leaving it. (`<alt-a>`, not `<ctrl-a>`, which stays fzf's own jump-to-line-start.)

**With `require_tag` set, `since_days` bounds the inbox only — a tagged task never ages out.** Tagging it was a decision, and expiring that by date would drop it from the task list *and* from the inbox, leaving it in neither. `since_days` is there to keep old untriaged checkboxes from drowning the inbox, not to overrule you.

## How a note is dated

`since_days` needs to know when a note is from. Fzfkasten reads that from the filename (`2026-07-15.md`), then from the frontmatter keys in `date_keys`.

It never falls back to mtime. In a git-backed Zettelkasten — which is the point of syncing notes to your phone — every checkout rewrites mtime, so it records when the file arrived, not when the note was written. A `since_days` window built on it would drop real tasks on days you changed nothing.

**A note whose date can't be determined is never aged out.** Its tasks always show. Failing open is deliberate: an extra task in the list is a nuisance you can see, while a silently hidden one is a task you simply lose. Use `tasks: false` to quiet an undated note you don't want.

If your notes keep the date somewhere else, `date` reads it:

```lua
tasks = {
  -- e.g. a "**Created**: 2026-04-30" line near the top of the body
  date = function(path, lines, frontmatter)
    for i = 1, math.min(10, #lines) do
      local d = lines[i]:match("^%*%*Created%*%*:%s*(%d%d%d%d%-%d%d%-%d%d)")
      if d then return d end
    end
  end,
}
```

It runs before the filename and frontmatter; return `nil` to fall through to them.

## Exporting elsewhere

`on_collect` receives the task list after each scan. The picker only exists inside Neovim, so this is the hook for getting the same list somewhere else — an aggregated index note you can read on your phone, a `todo.txt`, an external tracker:

```lua
tasks = {
  on_collect = function(tasks)
    local lines = { "# Open tasks", "" }
    for _, t in ipairs(tasks) do
      local note = vim.fn.fnamemodify(t.path, ":t:r")
      table.insert(lines, string.format("- [[%s]] — %s", note, t.text))
    end
    vim.fn.writefile(lines, vim.fn.expand("~/notes/tasks/OPEN.md"))
  end,
}
```

Write the export without checkboxes, as above. A generated file is a *view*: a box in it invites a tick that the next scan will overwrite.

Each task is `{ text, done, priority, due, path, rel, lineno, date }`. `require("fzfkasten").collect_tasks(opts)` returns the same list directly, and `require("fzfkasten.tasks").toggle_at(path, lineno)` flips one checkbox on disk.
