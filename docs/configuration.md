# Configuration

Here is the default configuration. You can override any of these settings in the `setup` function.

```lua
{
  home = os.getenv("ZETTELKASTEN_HOME") or vim.fn.expand("~/notes"),
  extension = "md",
  which_key_icons = true,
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

Tasks are coloured in notes the way the task list colours them: the priority
`(A)`, `due:` by how near it is, the `done:` / `cancelled:` stamps, `@context`
and the `^id`. The task list's preview gets the same.

### Colours

Every colour is a highlight group, linked to a standard one by default. Give
your own in `highlights`; they are set again after every `:colorscheme`, which
would otherwise put the defaults back:

```lua
require("fzfkasten").setup({
  highlights = {
    FzfkastenNoteTag = { fg = "#7dcfff", bold = true },
    FzfkastenOverdue = { fg = "#ffffff", bg = "#db4b4b" },
    FzfkastenNoteId = { link = "NonText" },
  },
})
```

| Group | What | Default link |
|---|---|---|
| `FzfkastenNoteTag` | `#tag` in a note | `@constant` |
| `FzfkastenPriorityA` / `B` / `C` | `(A)` `(B)` `(C)`, in notes and the task list | `DiagnosticError` / `Warn` / `Info` |
| `FzfkastenOverdue` / `DueToday` / `Due` / `DueLater` | `due:` gone, today, within a week, later | `Error` / `WarningMsg` / `Constant` / `Comment` |
| `FzfkastenNoteStamp` | `done:`, `cancelled:` and other dated stamps | `Comment` |
| `FzfkastenNoteContext` | `@context` | `Identifier` |
| `FzfkastenNoteId` | `^id` | `Comment` |
| `FzfkastenTag` | a tag in the task list | `Special` |

Colours for notes only go in `note_colors`. They are used in the windows that
show a note (and fzfkasten's own buffers: the task list, a topic, the tag
list), so a README or any other markdown keeps the colorscheme's colours. Any
group can be named, the colorscheme's own included; those not named keep the
colorscheme's colour:

```lua
require("fzfkasten").setup({
  note_colors = {
    ["@markup.list.markdown"] = { fg = "#565f89" },       -- the list markers
    ["@markup.heading.2.markdown"] = { fg = "#bb9af7", bold = true },
    FzfkastenNoteTag = { fg = "#7dcfff" },
  },
})
```

`:Inspect` on a character shows which groups colour it. `FzfkastenNoteTag` here
also colours what a markdown language server (marksman) draws over the tags,
`@lsp.type.enumMember.markdown`, unless that is named too.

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

## Icons in which-key

With [which-key](https://github.com/folke/which-key.nvim), every key that runs
an fzfkasten command gets an icon in its menu, whatever key you gave it: the
icon follows the command, so a key running `:FzfKastenFindNotes` shows a
magnifier wherever it sits. The colour says what the command is about —
notes blue, links cyan, tags purple, attachments grey, days and weeks green,
tasks orange. Keys made for one filetype only (lazy.nvim's `ft = "markdown"`)
get theirs in those buffers.

The icons need a Nerd Font. `which_key_icons = false` adds none. To change
one, give the key an `icon` in your own which-key spec, or edit the table
`require("fzfkasten.which_key").icons` (keyed by the command name without
`FzfKasten`) before `setup()`.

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

## Health check

`:checkhealth fzfkasten` reports what fzfkasten needs from outside itself: the
notes directory, `fzf-lua` and the `fzf` binary, `ripgrep`, the templates you
pointed it at, and where captured tasks will land. Those failures otherwise
surface as a picker that opens empty or a command that quietly does nothing,
which says nothing about which of them it was.
