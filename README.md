# Fzfkasten.nvim

A super lightweight and fast Zettelkasten plugin for Neovim, powered by `fzf-lua`.

## Core Design Principles

- **Dependency:** Relies on `ibhagwan/fzf-lua` and `ripgrep` (rg).
- **Customizable:** All behaviors (tag notation, link format, directory structure) are user-configurable.
- **LazyVim Ready:** Optimized for lazy loading with a separate `setup` function.
- **Extensible:** Includes hooks for integrating external tools like Google Calendar.

## Plugin Status

**Status: Beta.** All planned features are implemented and in daily use, but the API may still shift based on feedback and edge cases encountered in real-world usage.

### Implemented Features
- [x] **Find Notes**: Fast note searching using `fzf-lua` with robust icon handling.
- [x] **Grep Content**: Live grep through your entire Zettelkasten.
- [x] **Daily/Weekly Notes**: Automatic creation from templates with configurable directories.
- [x] **Tag Search**: Search for `#tags` across all notes.
- [x] **Link Insertion**: Interactive link insertion with `[[` trigger.
- [x] **Follow Link**: Jump to the link under the cursor (or pick from all links in the buffer). Resolves notes recursively across sub-directories, and can create missing notes from a template. Mappable to `gf` with a native-`gf` fallback.
- [x] **Backlinks**: Find all notes linking to the current note. `[[note]]`, `[[note|alias]]`, `[[note#heading]]`, `[[folder/note]]` and `[[note.md]]` all count as links to `note`; only whole names match, so `[[note-old]]` is not one.
- [x] **Pictures and files**: `:FzfKastenAttach` puts a file in Google Drive, a WebDAV folder or the repository — where [Notejo](https://github.com/barewalker/notejo) keeps them — and links it at the cursor; `gf` on the link fetches it with rclone and opens it in a viewer of your choosing. See [Pictures and files](#pictures-and-files).
- [x] **Line links**: `:FzfKastenYankLink` mints a `^id` on the line under the cursor and yanks `[[note#^id]]`, so a link can point at one task inside a note rather than at the note or at the heading over it. Following it lands on that line however it has been reworded since. The id survives ticking the task off, cancelling it and setting a due date, and never shows up in the task list. See [Line links](#line-links).
- [x] **The graph drawn**: `:FzfKastenGraphExport` writes the same graph out as one self-contained HTML page that lays it out and lets you move around in it — the shape of the collection, which no list has an answer to. See [Drawing the graph](#drawing-the-graph).
- [x] **Link graph**: The whole collection read as a graph, in four pickers — what the note you are in is joined to (both directions, several links out), which notes are joined to nothing, which links point at notes that were never written, and which notes everything converges on. See [The link graph](#the-link-graph).
- [x] **Rename Note**: Rename a note and retarget every link to it — see [Renaming](#renaming-a-note).
- [x] **Template Engine**: Simple `{{title}}`, `{{date}}`, and `{{hdate}}` placeholders.
- [x] **External Commands**: Append external data (like `gcalcli`) to daily notes.
- [x] **Fzfkasten Panel**: A central menu for common actions (Open, Backlinks, Rename, Delete).
- [x] **New Templated Notes**: Create new notes from predefined templates with interactive selection.
- [x] **Log picker**: One picker (`:FzfKastenLog`) over recent days and weeks — existing notes preview and open, missing dates are created from a template, all in one place.
- [x] **The calendar**: `:FzfKastenAgenda` browses a week of your calendar, `{{agenda}}` writes the day's events into a note from its template, and the week digest puts the week's events in front of its notes. Read through gcalcli by default, or any command that prints the same lines; cached, so a note's creation never waits on the network. See [The calendar](#the-calendar).
- [x] **A week at a time**: `:FzfKastenWeekNotes` lists the notes dated in a week, whatever they are filed under; `:FzfKastenWeekDigest` lays them out in one buffer — outline, opening lines, and the tasks finished — as the material a weekly review is written from. See [Looking back over a week](#looking-back-over-a-week).
- [x] **Claude Code Integration**: Optional. Sends notes and named prompts to the Claude Code running in a herdr or tmux pane — on this machine or over ssh — by typing into it. Disabled by default; see [Claude Code Integration](#claude-code-integration).
- [x] **References under a note**: Every note shows, under its last line, the lines in other notes that link to it — each with the heading and list items it sits under and what is nested under it — and then the lines that name it without a link, which one key turns into links. Worked with the fold keys: `zj` below the last fold goes down into them, `zk` comes back, `zM`/`zR` fold them with the rest. See [References under a note](#references-under-a-note).
- [x] **Embeds**: `![[note#^id]]` shows the lines the link points at under the link — one line, a list item with what is nested under it, a range `![[note#^a..^b]]`, or a section `![[note#Heading]]`. They are drawn, not copied: what you see is what the other note says now. See [Embeds](#embeds).
- [x] **Link Aliasing**: `[[note|alias]]` syntax is supported across follow link, backlinks, and rename. Anchors too — `[[note#heading]]` for a section and `[[note#^id]]` for a single line — and all three read them alike.
- [x] **Filename Sanitization**: Unicode-safe default (preserves CJK) with a user-overridable `transform.sanitize_filename` hook.
- [x] **Template Placeholders**: Built-in `{{title}} {{date}} {{hdate}} {{year}} {{month}} {{day}} {{week}} {{isoyear}} {{time}}` plus user-defined entries via `template_placeholders` (string or function values).
- [x] **Image Preview**: Delegated to `fzf-lua`'s previewer; see the [Image Preview](#image-preview) section for configuration.
- [x] **Tasks**: Collect `- [ ]` checkboxes across every note, jump to the one you pick, and tick it off without leaving the picker. Mark which checkboxes are yours with a tag, and triage the rest from an inbox. No index, no task file — see [Tasks](#tasks).

## Installation

### LazyVim

```lua
{
  "barewalker/fzfkasten.nvim",
  dependencies = { "ibhagwan/fzf-lua" },
  config = function()
    require("fzfkasten").setup({
      -- Your custom settings go here
    })
  end,
}
```

## Configuration

Here is the default configuration. You can override any of these settings in the `setup` function.

```lua
{
  home = os.getenv("ZETTELKASTEN_HOME") or vim.fn.expand("~/notes"),
  extension = "md",
  patterns = {
    tag = [[#([%w_-]+)]],
    link = [[%[%[(.-)%]%]],
  },
  block_id = {
    length = 6,
    alphabet = "abcdefghijklmnopqrstuvwxyz0123456789",
    alias = false,
    alias_max = 40,
  },
  notes = {
    daily = {
      dir = "daily",
      format = "%Y-%m-%d",
      template = "templates/daily.md",
      use_external_cmd = false,
      external_cmd = "gcalcli agenda --tsv",
    },
    weekly = {
      dir = "weekly",
      format = "%G-W%V",
      template = "templates/weekly.md",
    },
  },
  -- The collection read as a graph. See "The link graph".
  graph = {
    depth = 2,                    -- how far :FzfKastenLinkTree walks
    ignore_dirs = { "templates" },-- directories that are not notes
    export = {                    -- :FzfKastenGraphExport, see "Drawing the graph"
      path = vim.fn.stdpath("cache") .. "/fzfkasten/graph.html",
      open = true,                -- true, false, "firefox {}", or a function
    },
  },
  recent = {
    limit = 50,                   -- how many :FzfKastenRecent lists
    ignore_dirs = { "templates" },
  },
  panel = {
    items = {},                   -- your own entries: { label = "...", fn = function | "Ex command" }
  },
  -- A calendar, read through a command. See "The calendar".
  calendar = {
    enabled = false,
    name = nil,                   -- the display name gcalcli lists, or a list of them
    gcalcli = "gcalcli",
    cmd = nil,                    -- function(from, to, name) -> argv, instead of gcalcli
    parse = nil,                  -- function(stdout) -> events, for other output
    format = nil,                 -- function(event, day) -> the line it is shown as
    bullet = "- ",
    timeout = 15000,              -- ms to wait for the command
    cache = { ttl = 900, dir = nil },
    labels = { all_day = "all day", unavailable = "calendar unavailable" },
  },
  -- A week of the collection. See "Looking back over a week".
  week = {
    ignore_dirs = { "templates" },
    ignore_patterns = {},         -- Lua patterns on the path, e.g. { "%.materials%.md$" }
    digest = {
      lines = 8,                  -- body lines quoted per note; 0 for headings only
      tasks = true,               -- tasks finished in the week, and still open in its notes
      marks = { done = "✓", open = "☐" },  -- task lines are references, not checkboxes
      calendar = true,            -- the week's events first, when calendar.enabled
      ahead = 1,                  -- weeks to look forward at the end; 0 for none
      sources = {},               -- { label = "Mail", fn = function(range, ahead) ... }, see below
      open = "full",              -- or "split", "vsplit", "tab"
      labels = {
        notes = "%d notes",
        calendar = "Calendar",
        finished = "Finished this week",
        open = "Still open in this week's notes",
        ahead = "Coming up",
        due = "Due",
        unavailable = "unavailable",
      },
    },
  },
  transform = {
    insert_link = function(filename)
      return string.format("[[%s]]", filename)
    end,
    new_file_name = function(title)
      return title
    end,
    -- Strips filesystem-unsafe characters (/\:*?"<>| and controls),
    -- trims and collapses whitespace, and removes leading/trailing dots.
    -- Unicode (CJK, emoji, accented) is preserved; override for ASCII-only
    -- or slug-style names.
    sanitize_filename = function(title)
      local s = title or ""
      s = s:gsub('[/\\:*?"<>|%c]', "")
      s = s:gsub("^%s+", ""):gsub("%s+$", "")
      s = s:gsub("%s+", " ")
      s = s:gsub("^%.+", ""):gsub("%.+$", "")
      return s
    end,
  },
  -- Extra placeholders merged on top of the built-ins. Values may be
  -- strings or functions receiving the note title.
  template_placeholders = {
    -- author = "barewalker",
    -- uuid = function() return vim.fn.system("uuidgen"):gsub("%s+$", "") end,
  },
  -- Tweaks applied to note buffers that fzfkasten itself opens (pickers,
  -- daily/weekly, follow-link, new note, etc.). See "Note buffer behaviour".
  note_buffer = {
    disable_diagnostics = true, -- turn off vim.diagnostic for the buffer
    disable_format = true,      -- set disable_autoformat / autoformat / format_on_save
    on_open = nil,              -- optional function(bufnr) for extra tweaks
    highlight_tags = true,      -- colour #tags in every note at once
  },
  claude = {
    enabled = false, -- set to true to enable Claude Code integration
    pane = {         -- where Claude Code is running; see "Claude Code Integration"
      via = "herdr", -- or "tmux"
      target = nil,  -- pane id/name; unset means pick from a list and remember
      host = nil,    -- ssh host the pane is on; unset means this machine
      cmd = nil,     -- the multiplexer's executable; defaults to `via`
      root = nil,       -- where `home` is on that machine, when the two differ
      max_lines = 500,  -- cap on pasting a buffer that has no file behind it
    },
    prompts = {},    -- named strings sent with :FzfKastenClaudePrompt <name>
  },
  find = {
    headings_stale_after = 300,  -- seconds the note finder keeps the headings it read
  },
  fzf = {                        -- passed through to fzf-lua for every picker
    winopts = {
      height = 0.85,
      width = 0.80,
      preview = { layout = "vertical" },
    },
    files = {
      previewer = "builtin",
    },
    -- keys go here, per key, merged over fzf-lua's own defaults:
    -- keymap = { fzf = { ["ctrl-h"] = "backward-delete-char" } },
  },
}
```

Anything `fzf-lua` accepts can go under `fzf`. Keys belong in `keymap.fzf` (fzf's own) or `keymap.builtin` (the ones Neovim handles) and **not** in `fzf_opts["--bind"]` — fzf-lua rebuilds that flag from `keymap` and a bind written there is silently dropped.

## Note buffer behaviour

LSP diagnostics and autoformat are often noisy on prose. Every note buffer that
fzfkasten **itself** opens (via the pickers, daily/weekly notes, follow-link,
new note, rename, …) is therefore set up so that, by default:

- **diagnostics are disabled** for that buffer (`vim.diagnostic.enable(false, …)`), and
- **autoformat is disabled** — fzfkasten sets `vim.b.disable_autoformat = true`
  (honoured by [conform.nvim](https://github.com/stevearc/conform.nvim)) plus the
  generic `vim.b.autoformat` / `vim.b.format_on_save` flags.

This only affects buffers opened *through* fzfkasten — notes you open by other
means (`:edit`, netrw, another picker) are left untouched.

**Tags are coloured in every note** under `home`, however it was opened
(`:edit`, or a fresh Neovim started by ttykasten or a shell alias), from the
first redraw. A markdown language server such as marksman colours them too,
but only after reading the whole collection, a second or two late. The group
is `FzfkastenNoteTag`, linked to `@constant` (where marksman's tag colour
ends up); `note_buffer.highlight_tags = false` turns it off.

Turn either off in `setup`:

```lua
require("fzfkasten").setup({
  note_buffer = {
    disable_diagnostics = false, -- keep diagnostics on
    disable_format = false,      -- keep autoformat on
  },
})
```

### Custom format/diagnostic setups

Every fzfkasten-opened note buffer also gets a marker, `vim.b.fzfkasten = true`,
regardless of the flags above. If your format-on-save is a bespoke
`BufWritePre` autocmd (e.g. calling `vim.lsp.buf.format()` directly), gate it on
that marker:

```lua
vim.api.nvim_create_autocmd("BufWritePre", {
  callback = function(args)
    if vim.b[args.buf].fzfkasten then return end -- skip fzfkasten notes
    vim.lsp.buf.format()
  end,
})
```

For anything more involved, use the `on_open` hook, which receives the buffer
number after it has been marked:

```lua
note_buffer = {
  on_open = function(bufnr)
    vim.bo[bufnr].spell = true
  end,
},
```

## Usage

Fzfkasten provides several commands for managing your Zettelkasten notes:

*   **`:FzfKastenNewNote`**: Creates a new note. You will be prompted for a title and then presented with an `fzf-lua` picker to select an optional template from your `home/templates` directory. If no template is selected, it defaults to a basic note structure.

*   **`:FzfKastenLog`**: One picker for the whole journal. Lists the recent days (`daily.lookback_days`) and weeks (`weekly.lookback_weeks`), each marked ✓ when its note already exists. Existing notes preview and open; a date or week with no note yet is created from its template on select — so browsing old notes and filling in a missed day are the same action. `<ctrl-x>` enters a date by hand for anything older than the window. (`:FzfKastenPickDailyDate` is a kept alias.)

*   **`:FzfKastenWeekNotes [week]`** / **`:FzfKastenWeekDigest [week]`**: The notes dated in a week — as a picker, and as one buffer laying them out for a review. `week` is nothing (this week), `-1` (last week), `2026-W37`, or a date in it. See [Looking back over a week](#looking-back-over-a-week).

*   **`:FzfKastenAgenda [week]`**: A week of your calendar, one event per row, or several weeks with `..` (`0..1` is this week and next). `<enter>` opens the daily note of that day, `<alt-i>` inserts the event's line where you were, `<ctrl-r>` fetches again. Takes the same `week` as the week commands. See [The calendar](#the-calendar).

*   **`:FzfKastenFindDailyNotes`** / **`:FzfKastenFindWeeklyNotes`**: Open an `fzf-lua` picker over just the existing daily / weekly notes. `:FzfKastenLog` covers both with a preview and the ability to create, so these are mostly superseded, but they remain for browsing a single kind.

*   **`:FzfKastenSearchByTag`**: First presents a list of all unique tags in your Zettelkasten, then displays notes containing the selected tag.

*   **`:FzfKastenFollowLink`**: Follow a `[[wikilink]]`. If the cursor is on a link, it opens that link directly; otherwise it lists every link in the buffer in an `fzf-lua` picker. Targets are resolved recursively across sub-directories (so links to notes in e.g. `journal/` resolve too). When several notes share the name, you get a picker to choose; when none exist, the link is created from a template if `follow_link.create_nonexisting` is enabled (see below).

*   **`:FzfKastenGotoLink`**: Like `:FzfKastenFollowLink` but cursor-only — follows the link under the cursor, and falls back to Vim's native `gf` when the cursor isn't on a link. Designed to be mapped to `gf` so the habit of pressing `gf` "just works":

    ```lua
    -- in a markdown ftplugin, or with an ft filter:
    { "gf", "<cmd>FzfKastenGotoLink<CR>", ft = "markdown", desc = "Follow wikilink / gf" }
    ```

*   **`:FzfKastenPanel`**: A menu of the commands that take an argument, with the usual arguments filled in — the digest and the week's notes for this week and last, the agenda for this week, this and next, and last, the recent notes, the graph pickers — and, last, the note panel (`:FzfKastenNotePanel`): pick a note, then open it, list its backlinks, rename or delete it. `panel.items` adds entries of your own (`{ label = "...", fn = "FzfKastenAgenda -2..0" }` or a function). The one-shot commands are not here on purpose: they are a key each, and a menu in front of them is a keystroke more.

*   **`:FzfKastenRecent`**: The notes written most recently, newest first, with preview — by mtime, which is the right clock for "what did I touch lately" even though it is the wrong one for "when is this note from" (a git checkout rewrites it). `recent.limit` (50) and `recent.ignore_dirs` (`templates`).

*   **`:FzfKastenAttach [file]`** / **`:FzfKastenAttachLink`** / **`:FzfKastenOpenAttachment`**: Add a picture or a file and link it at the cursor; link one already in the folder; open the one under the cursor. See [Pictures and files](#pictures-and-files).

*   **`:FzfKastenLinkToDaily`**: Yank a link to the line the cursor is on, as `:FzfKastenYankLink` does, and write it into today's daily note as well — after the cursor of the window the daily is open in when it is on screen, at its end otherwise, and created from its template first when today's does not exist yet. The link goes through the daily's buffer when it is loaded, so unsaved edits there are kept. `block_id.daily_bullet` (`"- "`) is written in front of it. Four moves (yank, switch, paste, switch back) become one, for the case where a line in the minutes or a task list is what the day's thread is about.

*   **`:FzfKastenYankEmbed`**: Yank an embed of the line the cursor is on, `![[note#^id]]`, or of the lines selected, `![[note#^a..^b]]`, minting the ids. Pasted into another note it shows those lines there, and keeps showing what they currently say. See [Embeds](#embeds).

*   **`:FzfKastenYankLink`**: Yank a link to the line the cursor is on. It mints a `^id` at the end of that line if it carries none, writes it into the buffer, and puts `[[note#^id]]` in the yank registers — so you copy the link from the note that holds the task, and paste it into the note that refers to it. An id already on the line is reused, so yanking twice writes the same link twice rather than a second id.

    Following such a link (`:FzfKastenFollowLink`, or `gf`) puts the cursor on the line carrying that id, wherever it has moved to in the note and however it has been reworded since. This is for a task no heading identifies: a meeting note whose `## Other business` holds three unrelated tasks cannot be pointed into with `[[note#Other business]]`, because that anchor names all three.

    Ids are kept apart from tags deliberately. `#budget` classifies — a search for it is meant to return every line about the budget. `^t3k9aa` identifies, and is worth nothing the moment a second line carries it.

    The id survives the writers: ticking a task off, cancelling it, setting a due date and tagging it all leave it at the end of the line. It never reaches the task list, which shows what the task says and not its id.

    Configure with `block_id`:

    ```lua
    block_id = {
      length = 6,                    -- characters in a minted id
      alphabet = "abcdefghijklmnopqrstuvwxyz0123456789",
      alias = false,                 -- carry the line's text into the link
      alias_max = 40,                -- cutting it to this many characters
      daily_bullet = "- ",           -- in front of the link :FzfKastenLinkToDaily writes
      on_tag = false,                -- mint an id as :FzfKastenTaskTag (or `m` in the list) tags a line
      on_capture = false,            -- and on a task :FzfKastenTaskAdd captures
    }
    ```

    With `on_tag` / `on_capture` on, a task carries its id from the moment it
    becomes one, and `:FzfKastenLinkToDaily` or `:FzfKastenYankLink` never has
    to write into the note first. The cost is a few characters at the end of
    every task in a viewer that does not hide them (GitHub shows `^t3k9aa`;
    Obsidian does not). `:FzfKastenBlockIds` catches a note up: it mints an id
    on every task line without one -- a checkbox carrying `require_tag` when
    one is set, any checkbox otherwise -- in the buffer, or in a range
    (`:'<,'>FzfKastenBlockIds`), as one change `u` puts back.

    With `alias = true` the link reads `[[note#^t3k9aa|(A) draft the proposal]]`. Tags are dropped from an alias either way — one carrying `#todo` would file the note it was pasted into under it too.

*   **`:FzfKastenLinkTree [depth]`**: What the note you are in is joined to, both directions at once, as a tree — its links, the notes linking to it, and theirs. See [The link graph](#the-link-graph).

*   **`:FzfKastenGraphExport [depth]`**: The graph drawn instead of listed, as one HTML page. See [Drawing the graph](#drawing-the-graph).
*   **`:FzfKastenOrphans`** / **`:FzfKastenDeadLinks`** / **`:FzfKastenHubs`**: The same graph read three other ways — notes joined to nothing, links pointing at notes that don't exist, and notes by how much meets there. See [The link graph](#the-link-graph).

*   **`:FzfKastenTasks`**: Lists every open `- [ ]` checkbox across your notes. Pick one to jump to that line in its note; press `<ctrl-x>` to mark it done in the note itself. See [Tasks](#tasks).

*   **`:FzfKastenTaskToggle`**: Toggles the checkbox on the current line between `- [ ]` and `- [x]`, stamping the completion time. Completing a task completes the open steps nested under it too; reopening it leaves them alone. Takes a range, so a visual selection is ticked in one go: its open tasks are all completed, and a selection with nothing open is reopened. See [Tasks](#tasks).

*   **`:FzfKastenTaskAdd [text]`**: Captures a new task to a single fixed note (`tasks.capture_note`, or your first `tasks.always` entry), no note to open and no decision about where it goes. With no argument it prompts. See [Tasks](#tasks).

*   **`:FzfKastenTaskInbox`**: Lists the checkboxes that `tasks.require_tag` leaves out, so you can triage them. See [Tasks](#tasks).

*   **`:FzfKastenTaskMove`**: Moves the open task on the current line, with everything nested under it, to the capture note, leaving a link behind. See [Moving a task to the standing list](#moving-a-task-to-the-standing-list).
*   **`:FzfKastenTaskTag`**: Tags the current line as a task, turning prose or a bare bullet into a checkbox on the way. Takes a range, so a visual selection is tagged in one go. See [Tasks](#tasks).

*   **`:FzfKastenTaskCancel`**: Drops the task on the current line — out of the lists, still in the note — or reopens it if it is already dropped. See [Tasks](#tasks).

*   **`:FzfKastenTaskUndo`**: Puts back the last task line the picker rewrote. Repeat to walk back through them. See [Tasks](#tasks).

*   **Other existing commands:** (e.g., `:FzfKastenDaily`, `:FzfKastenWeekly`, `:FzfKastenFindNotes`, `:FzfKastenTags`, `:FzfKastenInsert`, etc.)

### Following links to non-existing notes

By default, following a link whose note doesn't exist anywhere under `home` just warns. To create it from a template instead (telekasten's `follow_creates_nonexisting` behaviour):

```lua
require("fzfkasten").setup({
  follow_link = {
    create_nonexisting = true,      -- create the note (in home root) when missing
    new_note_template = nil,        -- template to use; falls back to `new_note_template`
  },
})
```

### Line links

A link normally points at a note, and an anchor narrows that to a heading. Neither
is enough for a task written down in the middle of a meeting note: the heading
above it (`## Other business`) covers three unrelated tasks, so `[[note#Other business]]`
names all three, which is to say none of them.

`:FzfKastenYankLink`, on the line you want to point at:

```markdown
- [ ] (A) Draft the proposal and bring it to the budget meeting. #todo #budget ^715s2o
```

The `^715s2o` is written into the note and `[[note#^715s2o]]` goes into the yank
registers, so you copy the link from the note that *holds* the task and paste it
into the note that *refers* to it. `gf` on the result lands on that line — the id
is what is matched, so rewording the task or moving it within the note changes
nothing. An id already on the line is reused: yanking twice gives you the same
link twice rather than a second id.

**Ids are not tags, and the sigils say so.** `#budget` classifies — a search for it
is meant to return every line about the budget. `^715s2o` identifies, and
is worth nothing the moment a second line carries it.

**The id stays out of the way.** Ticking the task off, cancelling it, setting a
due date and tagging it all rewrite the line and all leave the id at the end of
it — a completion stamp appended past it, a strikethrough wrapped around the text
but not around it. The task list shows what the task says, never its id.

With `block_id.alias` on, the link carries the line's own words:

```markdown
[[2026-08-17 planning meeting#^715s2o|(A) Draft the proposal and bring it to the budget meeting.]]
```

cut to `block_id.alias_max` characters (counted in characters, so a Japanese line
is not cut mid-glyph). Tags are dropped from an alias either way — the tag search
reads every line in the collection, not only the ones that meant it, so an alias
carrying `#todo` would file the note it was pasted into under it too.

### Embeds

A link says where something is. An embed — the same link with a `!` in front —
shows what is there, under the line it is written on:

```markdown
The figure we agreed on:
![[2026-08-17 planning meeting#^fig001]]
▎ The figure is 120, to be confirmed by finance.
```

| Written as | Shows |
|---|---|
| `![[note#^id]]` | the line carrying that id; for a list item, the items nested under it too |
| `![[note#^id1..^id2]]` | everything from one line to the other |
| `![[note#Heading]]` | the section, down to the next heading of the same level or above |
| `![[note]]` | the whole note, without its frontmatter |
| `![[#Heading]]`, `![[#^id]]` | the same, from the note the embed is written in |

**`:FzfKastenYankEmbed`** writes one for you: on a line it mints the `^id` (as
`:FzfKastenYankLink` does) and yanks `![[note#^id]]`; over a visual selection it
mints an id on the first and the last line and yanks `![[note#^a..^b]]`. Paste
it where the lines should appear.

**Nothing is copied.** The quoted lines are virtual lines: the note holds the
`![[…]]` and nothing else. So there is no second copy to fall behind, a quoted
`- [ ] … #todo` is not a second task in the task list, and a sync has no diff to
carry. The price is that the cursor cannot enter them and a search does not find
them — follow the link (`gf`) to get to the text itself — and that anything
other than Neovim shows only the `![[…]]`.

**They follow the other note.** A note open in this Neovim is read from its
buffer, so the quote changes as you type there, before you save. A note that is
not open is read from its file and watched, so a change made by a sync or by
another program shows up without a keypress. Line numbers are never involved:
an id or a heading still names the same lines after the note around them is
edited.

A quote longer than `embed.max_lines` (20) is cut, with a line saying how much
was left out. A note, heading or id that is not there is said so in place of
the quote. An embed is still a link: it follows, shows up in backlinks and is
renamed with its note like any other.

```lua
embed = {
  enabled = true,
  max_lines = 20,   -- 0 shows everything
  highlight = true, -- colour the quote as markdown
  watch = true,     -- follow changes made outside Neovim
},
```

**They are coloured as the note they come from is.** Virtual lines are not
buffer text, so no highlighter reaches them; the quoted lines are parsed as
markdown here (treesitter, with the parser Neovim ships) and the colours laid
over them — headings, emphasis, links, checkboxes, the code inside a fence, and
`#tags` in the colour they have everywhere else. They are the colours of your
colorscheme's `@markup.*` groups. What a plugin *draws* over a note — icons for
bullets, concealed markup — is not reproduced: a quote shows the markdown as
written.

`FzfkastenEmbed` lies under all of it (the text nothing else colours),
`FzfkastenEmbedBorder` is the bar and the "more lines" note, and
`FzfkastenEmbedMissing` what is said when there is nothing to quote.

## References under a note

Inspired by Logseq's linked references, worked the Vim way: with the fold keys.

Below the last line of every note, what refers to it:

```markdown
…the note's last line

── ▾ Linked references (3) ──
     2026-11-18 B12 visit
     ▎ ## Next demo
     ▎ - prepare
     ▎   - bring the [[Atlas]] cover
     ▎     - and a spare heater
     2026-W47
     ▎ - [[Atlas]] first sale: decide the direction
── ▸ Unlinked mentions (12) ──
```

**Linked references** are the lines that link to the note, read the way every
other part of fzfkasten reads a link: `[[Atlas]]`, `[[Atlas|alias]]`,
`[[Atlas#heading]]`, `[[dir/Atlas]]` and `![[Atlas#^id]]` all count, `[[Atlas-old]]`
does not. A line pulled out of an outline means little on its own, so each comes
with the heading it is under, the list items it is nested in, and what is nested
under it (`references.context_lines`, 8). Notes are listed newest first by the
date in their name (`2026-11-18 …`, `2026-W47`), the rest after them by name.

**Unlinked mentions** are the lines that name the note without linking to it —
where a link is missing. Case is ignored; a name that begins or ends with a
letter or digit has to stand as a word, so `B12` is not found in `B120`; a
Japanese name is found wherever it is written. Names shorter than
`references.unlinked_min_length` (3 characters) are not looked for. They start
folded: counted, not listed.

### The fold keys

The references are a fold under the note, and are worked with the keys you fold
with anyway:

| Key | In the note | In the references |
|---|---|---|
| `zj` | next fold; **below the last fold, down into the references** | next fold |
| `zk` | previous fold | previous fold; **at the top, back up into the note** |
| `za` `zo` `zc` `zA` `zO` `zC` | the note's folds | each section and each note referring is a fold |
| `zM` / `zR` | close / open every fold, **the references included** | close / open every fold |
| `<CR>`, `gf` | | open the line the row stands for (on a section: fold it) |
| `L` | | link the mention under the cursor, or the ones selected |
| `u` | | put back what the last `L` rewrote (`:FzfKastenTaskUndo` anywhere) |
| `q` | | back up into the note |

Drawn under the note they are virtual lines, which no cursor can enter, so going
down into them opens the same rows as a real buffer in a split under the note,
where every motion, search and fold works. **What you fold there is what is
drawn under the note when you come back up**: close the group of a note you
have read, and it stays one line. Sections are folded alike in every note (close
the mentions once and they stay closed); a note's own groups are remembered per
note, for the session.

`zj`, `zM` and `zR` are mapped in note buffers only, and only add to what they
already do: `zj` goes into the references only where Vim's `zj` has no fold to
go to, and `zM`/`zR` first run whatever they ran before (a folding plugin's
version, or Vim's own). `fold_keys = false` leaves them alone; then
`:FzfKastenReferences` goes in and `:FzfKastenReferencesToggle` folds and
unfolds the references in one go. Both are in the panel too.

**Linking a mention** (`L`) writes the note it is in: the first place on the
line where the name stands becomes `[[Atlas]]` — `[[Atlas|atlas]]` where it was
written in another case, so the line still reads as it did. It refuses a note
with unsaved changes in a buffer here, and a line that no longer says what was
found, rather than write to a line you have not seen. The note is written on disk,
where Vim's `u` cannot reach, so the edit goes on the same undo history as the
task keys: `u` in the references, or `:FzfKastenTaskUndo` anywhere, puts the
line back — unless it has been changed since, in which case your text is left
as it is.

### How it is found

One `rg` over the collection per note shown, off the main loop, so opening a
note never waits for it: what is already known is drawn at once and redrawn
when the answer comes. It is asked again when a note is written and when
Neovim gets the focus back (a sync may have changed notes meanwhile). Only the
notes that link are read for their context. Lines are read from the files, so
an edit not yet saved elsewhere shows once it is.

```lua
references = {
  enabled = true,
  unlinked = true,            -- list the mentions without a link
  unlinked_min_length = 3,    -- in characters
  max_unlinked = 200,
  context_lines = 8,          -- lines nested under a linking line; 0 for all
  highlight = true,           -- colour the lines as markdown, as an embed is
  height = 0.4,               -- share of the note's window, opened
  fold_keys = true,           -- zj / zM / zR reach the references
  ignore_dirs = { "templates" },
  keys = { open = { "<CR>", "gf" }, link = "L", undo = "u", close = "q" },
  labels = { linked = "Linked references", unlinked = "Unlinked mentions" },
},
```

Highlight groups: `FzfkastenRefSection` (the section lines), `FzfkastenRefNote`
(the note names), `FzfkastenRefBorder` (the rules and bars),
`FzfkastenRefContext` (the heading and items a line is under),
`FzfkastenRefText` (the lines themselves) and `FzfkastenRefMention` (the name,
in an unlinked mention).

## The link graph

Backlinks answer "what points at this note", one note at a time. Four pickers
read the same `[[links]]` as one graph and answer what a single note cannot.

Nothing is indexed and nothing is cached: each command walks the collection when
you run it, which over 466 notes (24k lines) takes about 40ms — the same order as
the note finder's own index, and less than fzf takes to appear. A cache would
have to be invalidated by every write, every `git pull` and every edit made on a
phone, and a graph that is quietly out of date is worse than one that costs 40ms.

### `:FzfKastenLinkTree` — what this note is joined to

The note you are in, and everything within `graph.depth` links of it, in either
direction:

```
● project-alpha
├─ → rig notes
│  └─ ← 2025-W41
├─ ↔ 2025-W34
├─ ← 1on1
└─ → measurement rework  (no note)
```

`→` is a link this note writes, `←` one written at it, `↔` both. A note appears
once, at the shortest way to reach it, so a cycle is walked once and closes.

`<enter>` opens it — a note you link **to** at its top, a note linking **back**
at the line the link is written on, which is the sentence that made the
connection rather than the top of whatever note it sits in. `(no note)` marks a
link no note answers to; there is nothing to open, so it takes you to the line
naming it.

Give it a depth for one call: `:FzfKastenLinkTree 3`. Past 3 the tree is taller
than the window and stops being a shape you can take in.

Run with no note to start from — from a dashboard, a scratch buffer, or a file
outside the collection — it asks which note first. The graph is a thing you
browse, and "open a note, then ask what it is joined to" is a step that answers
nothing.

### `:FzfKastenOrphans` — notes joined to nothing

Notes with no link in and none out. In a Zettelkasten this is the working list:
these are the notes the collection has not connected to anything yet. A note
whose only link is broken is *not* an orphan — it reached out, and the link it
got wrong is the next picker's business.

### `:FzfKastenDeadLinks` — links pointing at nothing

Every `[[link]]` no note answers to: a note you meant to write, or a name that
drifted. `<enter>` opens the line the link is written on — with
[`follow_link.create_nonexisting`](#following-links-to-non-existing-notes) set,
`gf` there writes the note from your template.

A link is resolved the way `:FzfKastenFollowLink` resolves it, so
`[[folder/note]]` and `[[note.md]]` are links to `note` and do not land here.
What is left is what is genuinely missing.

### `:FzfKastenHubs` — where the collection meets

Every connected note by how many links meet there, most first, backlinks in the
left column and links out in the right. Ties go to the note that is linked
*to*: being linked to is what makes a note a place others meet, while linking
out is something a note does on its own.

```
 26 ←    6 →   project-alpha
  9 ←    0 →   1on1
  0 ←    8 →   project-alpha-experiment
```

### What counts as a link here

The same `[[link]]` the rest of the plugin reads — `[[note|alias]]`,
`[[note#heading]]`, `[[folder/note]]` and `[[note.md]]` included — with two
rules of the graph's own:

- **A note is its name, not its path.** Two notes filed under the same name in
  different directories are one node, as they are one target to a link.
- **Fenced code blocks are not read.** `[[` is a link in prose and a pair of
  brackets in a shell: read as prose, `if [[ ! -f ~/.config/x ]]; then` is a
  link to a note called `! -f ~/.config/x`. In a collection that keeps command
  lines in it, that is what the dead-link list fills up with.

`graph.ignore_dirs` leaves whole directories out. It defaults to `templates`,
which are not notes: their `[[{{title}}]]` placeholders would be dead links, and
the templates themselves would sit in the orphan list forever.

## Drawing the graph

A list can say which notes are joined and how many links meet where. It cannot
say what shape the collection is in — whether it is one body of work or nine
unrelated ones, where the clusters are, which hub the rest hangs off. That is
not a question with a textual answer; you have to see it laid out.

`:FzfKastenGraphExport` writes the same `build()` the pickers read to a single
HTML page that draws it, and reports the path:

```
:FzfKastenGraphExport          " the whole collection
:FzfKastenGraphExport 2        " this note and everything two links from it
```

| Key | |
|---|---|
| drag a node | move it, and it stays where you put it |
| double-click | hand it back to the layout |
| wheel | zoom about the pointer |
| drag the background | pan |
| click a note | isolate it and its neighbours; click away, or `esc`, to clear |
| type in the box, or `/` | filter by name; `<enter>` centres on the first match |
| `u` | bring in the notes joined to nothing |
| `f` | fit everything back on screen |

The page carries its own layout and drawing and loads nothing from anywhere —
no fonts, no scripts, no stylesheets. It opens the same over a tailnet, off a
USB stick, or on a laptop with no network, and it is one file you can send
someone. It follows the browser's light or dark setting.

**Notes joined to nothing are held back**, behind the `unlinked` checkbox. In a
collection still being written they are usually most of it — 295 of 515 in the
one this was built against — and drawn they are a gas that squeezes everything
connected into a knot too small to read a name in. The count says how many are
being held back; `u` puts them in, in rings around the outside, which is where
their position carries as much as it can, there being no link to place them by.

A name **no note answers to** is drawn hollow, in the dead-link colour: a place
in the graph the collection has not written yet. With a depth, the note you
started from is marked, and degrees are still counted over the whole graph — a
hub at the edge of the picture is drawn the size it is in the collection, not
the size of the corner you asked about.

It writes to `graph.export.path` — under `stdpath("cache")` by default, so a
generated file does not land in the collection, turn up in `git status` or show
in the note finder — and then opens it.

`graph.export.open` says how. `true`, the default, hands the file to whatever
the system opens an HTML file with (`xdg-open`, `open`). That is the right
answer at the machine and the wrong one over ssh, where there is no display to
open it on: there, name a command instead, with `{}` where the path goes (it is
appended if you leave it out).

```lua
graph = {
  export = {
    open = true,                        -- xdg-open / open
    -- open = "firefox {}",             -- a particular browser
    -- open = "ssh laptop 'xdg-open {}'",
    -- open = function(path) ... end,   -- anything else
    -- open = false,                    -- just say where it was written
  },
},
```

Whichever it is, the path is reported either way, and a command that fails says
so rather than doing nothing. `true` on a Linux box with no display — an ssh or
mosh session, which is how a collection on another machine is usually reached —
does not reach for `xdg-open` at all: it would fail a moment later, once Neovim
had stopped watching, and the command would appear to do nothing. It says there
is no display and names the file instead.

## Looking back over a week

A weekly review starts with "what did I write this week", and no picker
answered that. The finder ranks by name; the log picker walks the journal by
date, but only the journal; a note filed under a topic is dated by its
frontmatter, which nothing read. `:FzfKastenWeekNotes` reads it:

```
:FzfKastenWeekNotes            " this week
:FzfKastenWeekNotes -1         " last week -- the usual one on a Monday
:FzfKastenWeekNotes 2026-W37   " an ISO week (2026-w37, 2026W37 too)
:FzfKastenWeekNotes 2026-09-10 " the week that day falls in
```

A week runs Monday to Sunday, the ISO way, so it is the same week
`:FzfKastenWeekly` names. The picker lists the week's notes earliest first,
previewed; `<enter>` opens one, `<ctrl-d>` opens the digest of the same week.

**A note is dated the way tasks are dated** — the filename (`2026-09-08.md`),
then the frontmatter keys in `tasks.date_keys`, and a `tasks.date` hook of
yours first of all. Never mtime, for the reason given under [How a note is
dated](#how-a-note-is-dated): in a git-backed collection it says when the file
synced, not when the note was written. A note with no date is in no week.
Directories in `week.ignore_dirs` are left out, as is any note whose path
matches one of the Lua patterns in `week.ignore_patterns` (for notes about
the week rather than of it -- the materials a review was compiled from, say),
and so is the week's own weekly note: it is what the review is written into,
not what it is written from.

Reading every note's frontmatter is one `ripgrep` pass over the collection
(about 20ms for 500 notes; 3.5 seconds if it were a `readfile` per note on
WSL2). With a `tasks.date` hook set every note is read instead, since the hook
is asked first and can look anywhere in the note.

### The digest — `:FzfKastenWeekDigest`

The same notes laid out in one buffer, to be read down, pruned, and pasted
into the weekly note — or handed to the Claude pane with
`:FzfKastenClaudeSendBuffer` as the material for a review written there.

```
# 2026-W37  2026-09-07 to 2026-09-13

5 notes, [[2026-W37]]

## 09-08 Tue  [[2026-09-08]]

- Commute
  - outward
  - return
- Log

> 08:30 - 09:00 #admin clear the inbox
> 09:00 - 12:00 #writing draft chapter 3
> …

## 09-10 Thu  [[laptop]] -- choosing a new laptop

- Candidates
- Decided

> Bought one.

## Finished this week (2)

- ✓ (A) check the budget figures #todo  ([[active#^k7q2aa]])
- ✓ send the quote #todo  ([[2026-09-09]])

## Still open in this week's notes (1)

- ☐ fix the diagrams #todo  ([[2026-09-10#^m3x8bb]])
```

Each note is a section: the day, a link to the note, and — when the note opens
with a single `# Title` — that title. Under it, the note's headings as an
outline, and its first `week.digest.lines` body lines quoted (`0` quotes
nothing; a note with more says `…`). A note that is sections all the way down
(`# Commute`, `## outward`, `# Log`, the shape of a daily note) keeps all of
them in the outline rather than losing the first to the section heading.

With `calendar.enabled` on, the week's events come first, grouped by day, so
the notes are read against what was planned (see [The calendar](#the-calendar);
`week.digest.calendar = false` leaves them out).

Then the tasks, when `week.digest.tasks` is on: the ones finished in the week,
by their `done:` stamp wherever they live, and the ones still open in the
week's notes. Each links to its line (`[[active#^k7q2aa]]`) when the line
carries an id, and to its note otherwise -- so a standing list's tasks do
not all point at the same first line. They are listed with `✓` and `☐`
(`week.digest.marks`), not as checkboxes: a digest line is a reference to a
task living elsewhere, and pasted into the weekly note as `- [ ]` it would be
scanned as a second copy, in the task list next to the real one. Both go through your `tasks` settings, so `require_tag` applies —
an untagged checkbox is inbox, not a task, here as everywhere. `labels` says
what these headings read; the notes are yours and in your language, and the
digest's own words can be too.

The buffer is a scratch buffer named for the week (`fzfkasten://week/2026-W37`),
reused when it is already open, and left writable — it is a draft as much as a
view. `<enter>` on a section opens its note, `q` closes; `week.digest.open`
says where it opens (`"full"`, `"split"`, `"vsplit"`, `"tab"`). Every `[[link]]`
in it follows with `:FzfKastenFollowLink` or `gf`.

**Then what is next.** The digest closes by looking forward: the calendar of
the `week.digest.ahead` weeks after this one (one, by default) and the open
tasks falling due in them, each a section of its own, apart from the week's
own sections -- so what happened and what is coming are never read as one
list. `ahead = 0` leaves them out.

**Records other programs keep.** `week.digest.sources` adds a section per
entry, between the tasks and the weeks ahead. Each is a label and a function
of the week (`{ label, from, to }`, dates as `YYYY-MM-DD`) and the weeks ahead
(the same shape, or nil) returning lines, or a string with newlines. A mail
index, a ticket tracker, a git log — whatever knows what the week held:

```lua
week = {
  digest = {
    sources = {
      { label = "Mail", fn = function(range)
          return vim.fn.systemlist({ "mail-week", range.from, range.to })
        end },
    },
  },
},
```

A source that fails — raises, returns nothing usable — puts one line saying
so in its section rather than taking the digest down with it. Headings inside
what it returns should be `###`, since the section itself is `##`; they fold
with the rest.

It folds by its headings: `zc` on a `## 09-08 Tue` line folds that note's
section, `zM` folds every note to its heading line. The folds are the digest's
own (a foldexpr keyed on `#`s, not treesitter's), because the buffer is a
scratch buffer and nvim-ufo, which many markdown setups run, will not ask
treesitter about a `nofile` buffer and folds it by indent instead -- so `zc`
on a heading used to find no fold at all. The window is set to fold this way
each time the digest is shown in it, and ufo is told to leave the buffer
alone.

## The calendar

What a note is about is often what was on the calendar that day: the meeting
the minutes are of, the visit the daily records. Fzfkasten reads the calendar
through a command that lists its events — nothing in the plugin talks to a
calendar service, which takes an account, a consent screen and a token, none
of which belong in an editor.

The default command is [gcalcli](https://github.com/insanum/gcalcli), which
you install and authenticate outside Neovim:

```
uv tool install gcalcli          # or pipx, or your package manager
gcalcli --client-id '<id>.apps.googleusercontent.com' --client-secret '<secret>' init
gcalcli list                     # the display names, one of which goes below
```

gcalcli needs an OAuth client of your own (Google no longer lets it ship
one); make it a *Desktop app*, and take the consent screen out of *Testing*
status or its token expires every seven days. The token lands in
`~/.local/share/gcalcli/oauth` — keep it out of your dotfiles, and
`:checkhealth fzfkasten` will tell you if it is readable by others. The scope
gcalcli asks for is read and write; fzfkasten only reads.

```lua
calendar = {
  enabled = true,
  name = "Personal",     -- as `gcalcli list` shows it; a list reads several
},
```

`name` is the calendar's **display name**, not its id — gcalcli matches names
(exactly, then as a case-insensitive regex). Unset, every calendar gcalcli can
see is read.

Three things read it:

*   **`:FzfKastenAgenda [week]`** — the week's events as a picker, the same
    `week` argument as `:FzfKastenWeekNotes` (nothing, `-1`, `2026-W37`, a
    date), or a span of weeks joined by `..`: `0..1` is this week and next,
    `-1..0` last week and this, `2026-W37..2026-W39` three named ones.
    A rule is drawn where today falls, and the days before it are dimmed, so
    the eye finds today before it reads anything; selecting the rule opens
    today's daily note.
    `<enter>` opens that day's daily note, created from its template if
    it is not there yet; `<alt-i>` inserts the event's line into the buffer
    you came from, which is how a meeting note starts; `<ctrl-r>` fetches
    again, past the cache.

*   **`{{agenda}}` and `{{agenda_week}}`** in a template — the day's events,
    or the week's grouped by day, one per line with `calendar.bullet` in
    front. Only evaluated when the template names them, so a template without
    them never runs the command. `{{agenda}}` supersedes the older
    `notes.daily.use_external_cmd`, which still works.

    ```markdown
    # {{title}}

    ## Agenda
    {{agenda}}
    ```

*   **The week digest** — the week's events first, before the notes. See
    [Looking back over a week](#looking-back-over-a-week).

A line reads `13:00-14:00  Design review  @Room 3F`, or `all day  title`
with the span for an all-day event over several days (`all day (09-03..09-07)`).
`calendar.format` is a function of your own for a different line, and
`calendar.labels` rewords `all day`.

**Cached.** A gcalcli call is about 0.6 seconds of network, and creating a
daily note from its template must not pay that every time. A fetched list is
kept for `calendar.cache.ttl` seconds (15 minutes), in memory and under
`stdpath("cache")`, per command and range. When the command fails — offline,
token expired, gcalcli gone — the last list is used whatever its age, and the
line that reports it says when it was fetched: a stale agenda you can see the
date of beats an empty one that looks like a free day. With nothing behind it
at all, the picker says why, and `{{agenda}}` writes one line saying so into
the note, where you can delete it.

**Something other than gcalcli.** `calendar.cmd` is a function of `(from,
to, name)` returning the argv to run — `to` is exclusive, both `YYYY-MM-DD` —
and fzfkasten reads what it prints the way it reads gcalcli's `agenda --tsv`:
a header naming the columns (`start_date`, `start_time`, `end_date`,
`end_time`, `title`, and `location` / `id` / `calendar` when there), then one
event per line, an all-day event with empty times and an end date the day
*after* its last. A command that prints something else pairs with
`calendar.parse`, a function of its output returning `{ date, start,
end_date, stop, title, location, id, all_day }` per event. `khal list`,
a curl of an iCal feed through a script, a fixture in the tests — anything
that answers "what is on between these dates" fits.

## Tasks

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

### The list as a buffer — `:FzfKastenTaskList`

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

#### The preview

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

#### Colours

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

### Ordering the list

The list opens ordered by priority, then by due date — what you flagged, then what runs out. `<alt-s>` cycles that to two other orderings, and `<alt-r>` flips whichever one is in force:

| Ordering | Reads as |
|---|---|
| `priority` | What you decided matters, then what runs out first. The default |
| `due` | What runs out first, whatever you decided about it |
| `added` | The order they were written down: the note's date, then position in the note. Captures append, so within one note this is capture order |

A task with no due date sorts **last** under `due`, not first — no due date means "not urgent", and a sentinel that sorted first would let undated tasks drown the ones that actually run out. The same goes for a note with no date under `added`.

The ordering shows in the prompt (`Tasks (due, reversed)> `) so a short list reads as "ordered differently" rather than "all there is". The default ordering is left unsaid: a prompt that always carries a tag is one you stop reading.

Changing the order reopens the picker, carrying your query over — the entries move, what you typed to narrow them doesn't. Reversing points the list the other way; it does **not** scramble the steps of a job, which stay in the order they are written under the item they belong to.

### Narrowing and dividing the list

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

### Subtasks, and the context a task line loses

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

Over 491 notes, and over the same collection on WSL2 on a corporate laptop, where all of this was measured:

| | Linux (NVMe) | WSL2 (corporate laptop) |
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

#### Romaji backends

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

### Choosing what counts as a task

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

### Configuration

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

### Whose task is it? — `require_tag` and the inbox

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

### Recording when you finished

`done_stamp` writes the time into the line as a task is completed, and removes it if the task is reopened:

```markdown
- [ ] send the quote #todo @work due:2026-07-20
      ↓ <ctrl-x> in the picker, or :FzfKastenTaskToggle on the line
- [x] send the quote #todo @work due:2026-07-20 done:2026-07-16 14:32
```

`format` is an `os.date` format and `pattern` must match what it writes, capturing the timestamp — that capture becomes `task.done_at`, and it is how the stamp gets stripped again. Set `done_stamp = false` to write nothing.

The stamp records *when*, never *whether*: **the checkbox stays the only source of done-ness.** It is tempting to keep the state in a tag instead — `#todo` becoming `#done` — but any other editor ticking the box knows nothing about your tags, and then the box says done while the tag says open, with no way to tell which is right. One state, one place.

### Dropping a task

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

### Moving a task to the standing list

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

### Undoing a keypress in the picker

`<ctrl-x>` on the wrong row is easy: the task is done, the list refreshes, and the row you meant is now where your cursor is. **`<alt-u>` puts the line back**, once per keypress, walking back through `<ctrl-x>`, `<ctrl-d>` and `<ctrl-t>` alike. `:FzfKastenTaskUndo` does the same after you have closed the picker.

**Vim's `u` cannot do this, and looks like it can.** The picker writes the note, not a buffer — usually a note you don't even have open. When you do have it open, `u` rolls the buffer back and leaves the note on disk as it was, so the task list still shows it done, the buffer now disagrees with the file, and nothing says why. That gap is what this key is for.

Edits you make in a note yourself — `:FzfKastenTaskToggle`, `:FzfKastenTaskCancel`, `:FzfKastenTaskTag` — are `u`'s to undo, as any edit is, and are deliberately not recorded here. Two undo stacks over one edit would fight: `u` would put the line back in the buffer and this would put it back in the file the buffer no longer agrees with.

An undo that would overwrite an edit made since is refused rather than forced through. If the line has changed — by hand, from your phone, by anything — it says so and leaves it alone; your text is worth more than the undo.

To review what you finished, ask for completed tasks and read their stamps:

```lua
local done = require("fzfkasten").collect_tasks({ done = true })
```

### Redefining the syntax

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

### How a note is dated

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

### Exporting elsewhere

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

## Claude Code Integration

Most people run Claude Code where they have always run long-lived processes: in
a pane of a terminal multiplexer, next to the editor rather than inside it.
Fzfkasten sends notes and prompts to that pane, by typing into it the way you
would — through [herdr](https://herdr.dev)'s or tmux's CLI.

> **Changed in 0.2.0.** This used to drive [claudecode.nvim](https://github.com/coder/claudecode.nvim)
> and an editor-embedded Claude terminal. That dependency is gone, along with
> `:FzfKastenClaudeToggle`. What went with it is the editor protocol: the pane
> cannot see your editor, so a note becomes context by being *named* in the
> text, not by being open. Line-range selections and diffs written back into
> your buffers are not part of this; reaching the Claude you actually run, from
> nvim or over ssh, is.

### Setup

Nothing to install beyond the multiplexer you already use:

```lua
require("fzfkasten").setup({
  claude = {
    enabled = true,
    pane = {
      via = "herdr",   -- or "tmux"
      target = nil,    -- unset: the panes are listed and you pick one
    },
    -- Named prompts you send by name.
    prompts = {
      -- Open (or create) this week's weekly note, then type
      -- "@/path/to/2026-W33.md /my-weekly-retro" into the Claude pane and
      -- submit it -- e.g. to run one of your own skills against that note.
      retro = { note = "weekly", text = "/my-weekly-retro" },
    },
  },
})
```

### Commands

*   **`:FzfKastenClaudePrompt <name>`**: Send a prompt registered in `claude.prompts`.
    The prompt's `note` is opened here and named in the text, so Claude reads it
    as context. `<Tab>` completes the configured names.
*   **`:FzfKastenClaudeSendBuffer`**: Put the current buffer to the pane, without
    submitting, so you can type the request after it.
*   **`:FzfKastenClaudeSendSelection`**: The same, for the selected line range.
*   **`:FzfKastenClaudePane`**: Pick which pane Claude is in, replacing the one
    picked earlier this session.

### Notes are named, views are pasted

A note is a file, so it is **named**: the pane is sent `@/abs/path` (quoted,
`"/abs/path with spaces.md"`, when the name has spaces in it, since Claude's `@`
ends at the first one). Claude reads the file itself, follows links out of it,
and can write back to it.

A buffer fzfkasten made and never wrote — the task list, a preview — has no file
to name, so what it *shows* is **pasted** instead, under the buffer's name:

```
fzfkasten://tasks:
(A) draft the monthly report  [due 2026-07-27]  tasks/active.md:32
(B) write up the benchmarks  [0/1]              tasks/active.md:26
  ↳ rerun the slow cases                        journal/2026-W30.md:14
```

The note and line at the end of each row are virtual text — on the screen, not
in the buffer's lines — and are taken along, so a pasted task list still says
where each task came from and Claude can go read those notes. This is a copy,
not a reference: Claude cannot write back into a view that was never a file.
`pane.max_lines` (500) caps how much is pasted; past it, send a selection.

A file buffer that has never been written is refused rather than pasted — save
it, and it can be named like any other note.

### Which pane

With `pane.target` unset, the first send of each session lists the panes and
asks; the answer is remembered until nvim closes. herdr labels a pane with the
agent running in it and tmux reports the running command, so the list is
narrowed to the Claude panes when either can tell.

| Field    | Meaning                                                                                              |
| -------- | ---------------------------------------------------------------------------------------------------- |
| `via`    | `"herdr"` or `"tmux"` — whose CLI does the typing. Defaults to `"herdr"`.                             |
| `target` | A herdr pane id or agent name (`"w1:p2"`, `"claude"`), or a tmux target (`"%3"`, `"notes:1.2"`). Unset means ask. |
| `host`   | An ssh host to run that CLI on. Unset means this machine.                                            |
| `cmd`    | The executable. Defaults to `via` — give a full path when a non-interactive ssh would not find it.    |
| `root`   | Where `home` is on the `host` machine, when the two differ.                                           |
| `paste`  | Send the text as a paste rather than as typing. Defaults to `true`; see below.                        |
| `max_lines` | How much of a view may be pasted at once. Defaults to `500`.                                      |

### Pasted, not typed

The text goes in wrapped in the terminal's bracketed-paste markers (DEC mode
2004), and only the Return that submits it is sent as a keystroke. That is what
the text is — content from elsewhere rather than keys someone pressed — and
saying so is what makes it arrive intact. A prompt with newlines in it would
otherwise be submitted a line at a time, its first line running as a message of
its own; and anything that reads keystrokes on the way into the pane, such as an
input method, would otherwise interpret the characters instead of taking them
literally. Pasted content is passed through untouched by convention — the same
reason tmux offers `paste-buffer -p`. Set `pane.paste = false` when sending to
something that does not understand a paste.

### A pane on another machine

Set `host` and the CLI runs over ssh, which is enough to work from an editor on
a laptop against the Claude on a workstation:

```lua
pane = {
  via = "herdr",
  host = "workstation",
  cmd = "/home/me/.local/bin/herdr", -- a non-interactive ssh gets a shorter PATH
  root = "/home/me/zettelkasten",    -- where the collection sits over there
},
```

Notes are named to Claude by their path on that machine, which means it reads
**its own copy** of the collection — the same git clone, not the file you just
edited. So before sending, fzfkasten looks at how the note stands with git and
says what the far end would actually read:

*   committed and pushed — sent without a word;
*   committed but not pushed — offers to push here, `pull --ff-only` there, then send;
*   uncommitted — says so, and sends only if you say to.

It never commits for you, and never merges on the far end. What to commit, and
under what message, is not a decision to take on a note collection from a send
keybinding.

### Configured prompts

Each entry under `claude.prompts` is a named string you send with
`:FzfKastenClaudePrompt <name>`:

| Field    | Meaning                                                                                          |
| -------- | ------------------------------------------------------------------------------------------------ |
| `text`   | The string typed into the pane (required).                                                        |
| `note`   | `"weekly"` \| `"daily"` \| `"current"` (or omit) — the note the prompt is about, named in the text so Claude reads it as context. `weekly`/`daily` are opened first, and created from their template if missing; `"current"` is the note you are in; omitting it names no note. |
| `submit` | Send a trailing Return so Claude runs it immediately. Defaults to `true`.                          |

A note is named as `@/abs/path`, or quoted (`"/abs/path with spaces.md"`) when
its name has spaces in it, since Claude's `@` ends at the first one.

This is deliberately generic: register whatever prompt (a slash command, a
question, a canned instruction) suits your workflow. With no `prompts`
configured the command simply lists that none are set.

### Example Keymaps

```lua
{ "<leader>kc", "<cmd>FzfKastenClaudeSendBuffer<CR>", desc = "Name note to Claude" },
{ "<leader>kc", "<cmd>FzfKastenClaudeSendSelection<CR>", mode = "v", desc = "Name selection to Claude" },
{ "<leader>kC", "<cmd>FzfKastenClaudePane<CR>", desc = "Pick the Claude pane" },
{ "<leader>kr", "<cmd>FzfKastenClaudePrompt retro<CR>", desc = "Send retro prompt to Claude" },
```

If `claude.enabled` is `false`, or the multiplexer's CLI is not there, the
commands show a warning and do nothing — fzfkasten continues to work normally.
`:checkhealth fzfkasten` reports which pane a send would go to.

## Google Calendar Integration

To integrate with Google Calendar, you need to have `gcalcli` installed and configured. Then, you can enable it in the setup:

```lua
require("fzfkasten").setup({
  notes = {
    daily = {
      use_external_cmd = true,
    },
  },
})
```

This will append the output of `gcalcli agenda --tsv` to your new daily notes.

## Pictures and files

A note links to a picture or a file; the file itself is kept somewhere else.
The places and the links are the ones [Notejo](https://github.com/barewalker/notejo),
the Android app over the same collection, uses, so what one adds the other opens.

| `attachments.home` | Where the file goes | What the note carries |
|---|---|---|
| `nil` (default) | nowhere — `:FzfKastenAttach` is off | links you paste yourself |
| `"drive"` | `drive_folder` in Google Drive, through `rclone_remote` | `https://drive.google.com/file/d/<id>/view` |
| `"webdav"` | the folder `webdav_remote` names | the file's address under `webdav_url` |
| `"repository"` | `repo_folder` in the collection | a path relative to the note |

Outside the repository is the better default: a binary committed to git stays in
the history for good, and does not compress when the repository is encrypted.

```lua
attachments = {
  home = "drive",
  rclone_remote = "gdrive:",     -- a Drive remote from `rclone config`
  drive_folder = "Notejo",       -- the same path Notejo is set to
  viewer = { "imv" },            -- nil: vim.ui.open
},
```

For WebDAV (Nextcloud, a NAS, `rclone serve webdav`) the folder is named twice —
as rclone reaches it, and as a link names it. The second is the URL Notejo is given.

```lua
attachments = {
  home = "webdav",
  webdav_remote = "nas:Notejo",
  webdav_url = "https://cloud.example/remote.php/dav/files/me/Notejo",
},
```

**Adding.** `:FzfKastenAttach {file}` sends the file and writes the link where the
cursor was when you asked — the upload takes seconds, and you may have moved on.
`:FzfKastenAttach` alone lists the files in `pick_from` (`~/Downloads` and
`~/Pictures`, one level deep) newest first, so the screenshot just taken or the
PDF just downloaded is the first line. A picture is linked as `![](…)`, anything
else as `[name](…)`. The file is named after the note and the moment
(`2026-11-15-20261115-114135.jpg`), as Notejo names it; in the repository it
never replaces a file already there.

**Linking what is already there.** `:FzfKastenAttachLink` lists the Drive folder
(the WebDAV one with `home = "webdav"`) newest first and writes the link to the
one you choose — for a photo the phone sent, or a file dropped into the folder by
hand. Nothing is sent.

```lua
{ "<leader>kp", "<cmd>FzfKastenAttach<CR>", ft = "markdown", desc = "attach a [p]icture or file" },
{ "<leader>kP", "<cmd>FzfKastenAttachLink<CR>", ft = "markdown", desc = "link one already in the folder" },
```

**Opening.** `:FzfKastenGotoLink` (`gf`) or `:FzfKastenOpenAttachment` on a
`[](…)`, a `![](…)` or a bare address opens what it points at. A Drive link is
fetched by its id through `rclone_remote`, a link under `webdav_url` through
`webdav_remote` — no browser, and no signing in: rclone holds the credentials.
That matters on WSL, where `vim.ui.open` hands everything to Windows; with
`viewer` set to a Linux program the picture opens in a WSLg window instead.

**Showing them in the note.** fzfkasten draws nothing itself, but it can hand a
Drive or WebDAV picture to [snacks.image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md),
which draws `![](…)` in place on a terminal that speaks the kitty graphics
protocol. To snacks a Drive link is a web page; `resolve` gives it the fetched
file instead:

```lua
{
  "folke/snacks.nvim",
  opts = {
    image = {
      enabled = true,
      resolve = function(file, src)
        return require("fzfkasten.attach").resolve(file, src)
      end,
    },
  },
}
```

A picture already in `cache` is drawn at once. One that is not is fetched behind
the note, three at a time, and the note is drawn again as each arrives. Paths in
the repository and other addresses are left to snacks. Where the terminal cannot
draw pictures (Windows Terminal, mosh) nothing changes, and `gf` still opens the
viewer.

Fetched files are kept in `cache` and opened from there the next time. One not
opened for `keep_days` (30) is let go, and when the whole passes `keep_mb` (500)
the ones opened longest ago go first; `false` lifts either limit.

`:checkhealth fzfkasten` says whether rclone and the viewer are there.

## Image Preview

Image rendering in the note finder (`find_notes`) is delegated to `fzf-lua`, so any previewer it supports works here — fzfkasten just passes `fzf.files` through to it. Point `fzf.files.previewer` at your chosen backend:

```lua
require("fzfkasten").setup({
  fzf = {
    files = {
      -- "builtin" uses fzf-lua's native previewer (text + basic image support
      -- in terminals that can render images inline, e.g. Kitty, WezTerm).
      -- Swap for a custom previewer like "bat", or a user-defined one that
      -- shells out to `chafa`, `viu`, or `ueberzug` for richer image preview.
      previewer = "builtin",
    },
  },
})
```

**Requirements for inline image preview:**

- A terminal that can render images (Kitty, WezTerm, Ghostty, iTerm2, or any terminal with `ueberzug`/`chafa`).
- `fzf-lua`'s image-preview config set up — see [fzf-lua's previewer docs](https://github.com/ibhagwan/fzf-lua#previewers) for defining custom previewers.

Plain-text preview (Markdown syntax highlighting) works out of the box with `previewer = "builtin"` and requires no extra setup.

## Development

The task engine rewrites checkboxes in your notes in place — wrapping a strike
inside a priority, stamping a completion, stripping it again on reopen. That
string surgery is easy to get subtly wrong, so its pure helpers are pinned down
by a test suite under `tests/`, run with
[plenary.nvim](https://github.com/nvim-lua/plenary.nvim)'s busted harness.

Run it headlessly (needs `plenary.nvim` and `fzf-lua` installed wherever your
plugin manager keeps them):

```sh
nvim --headless --noplugin -u tests/minimal_init.lua \
  -c "PlenaryBustedDirectory tests/ { minimal_init = 'tests/minimal_init.lua' }"
```

or, with `make` available, simply `make test`. A green run exits 0; a failing
assertion prints the file, line and diff and exits 1.

**CI runs the same suite from a clean checkout** on Neovim stable and nightly
(`.github/workflows/test.yml`). That the tests pass in a working copy says
nothing about them passing for anyone who clones the repo — a `.gitignore`
pattern once swallowed `tests/minimal_init.lua`, and the suite could not run at
all from a clone, silently.

What the suite covers, and why in that order:

| Spec | Covers |
|---|---|
| `tasks_spec` | The string surgery — rewriting a mark, wrapping a strike inside a priority, stripping a stamp — plus nesting and the orderings |
| `writers_spec` | The paths that decide **not** to write: an unsaved buffer, a line edited since, a note that moved. Every refusal asserts the file is byte-for-byte unchanged |
| `tasklist_spec` | The task list buffer end to end, pressing the keys rather than calling the functions, so a mapping that failed to attach cannot pass |
| `references_spec` | A link told from a mention, the context a line comes with, and the fold keys pressed for real: `zj` in, `zk` out, a fold closed inside drawn closed under the note. Linking a mention asserts the line changed since, or a note with unsaved changes, is left byte-for-byte alone |
| `health_spec` | `:checkhealth` in the states worth reporting — no notes directory, a missing template, nowhere to capture to |

`writers_spec` is the one that earns its keep. Everything else fails loudly; that
code fails silently, and it is all that stands between a mis-press and a lost
line.

When a new test passes first time, break the thing it covers and check it goes
red. Three of these did not at first — one read its expected value out of the
module it was testing, so it passed for any value that module held.

## Renaming a note

`:FzfKastenRenameNote` moves the note and retargets every link to it across the
collection. Every shape a link to it can take comes through:

| Before | After |
|---|---|
| `[[old]]` | `[[new]]` |
| `[[old\|alias]]` | `[[new\|alias]]` |
| `[[old#heading]]` | `[[new#heading]]` |
| `[[old#heading\|alias]]` | `[[new#heading\|alias]]` |
| `[[old.md]]` | `[[new]]` |
| `[[folder/old]]` | `[[new]]` |

The anchor and the alias are carried across untouched: renaming a note moves
neither the headings inside it nor the words you chose to call it by. The
directory and the extension are not, because the new name is where the note is
now and the path the link used to take is no longer true. Only whole names
match, so `[[old-notes]]` is not a link to `old`, and `[[#top]]` — an anchor
within the same note, with no name — belongs to nobody.

**Following an anchored link puts the cursor on that heading.** `[[note#Results]]`
opens the note at its `## Results`, matched on the heading's own text rather
than a slug — that is what the link says, and you write it by reading the note,
not by guessing how its headings would be encoded. Capitalisation is ignored,
since a heading is prose and nobody recalls it. A heading that is not there
opens the note anyway and says so, because landing at the top otherwise looks
like it worked.

This is the widest write in the plugin, so two things about how it goes about
it are worth knowing:

- **The file moves first.** Rewriting the links and then failing to move would
  point every one of them at a name that does not exist — a whole collection
  broken by a rename that never happened. A failure at the move changes nothing
  at all.
- **A note you have open with unsaved changes is edited in its buffer**, not on
  disk. Writing the file underneath it would be overwritten by your next `:w`,
  leaving that one note pointing at the old name, silently. Your `:w` now
  carries both your edits and the new links.

It says how many notes it touched, since it rewrites files you do not have open.

## Health check

`:checkhealth fzfkasten` reports what fzfkasten needs from outside itself: the
notes directory, `fzf-lua` and the `fzf` binary, `ripgrep`, the templates you
pointed it at, and where captured tasks will land. Those failures otherwise
surface as a picker that opens empty or a command that quietly does nothing,
which says nothing about which of them it was.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

