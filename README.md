# fzfkasten.nvim

A lightweight Zettelkasten for Neovim, built on [fzf-lua](https://github.com/ibhagwan/fzf-lua)
and [ripgrep](https://github.com/BurntSushi/ripgrep). Notes are plain markdown
files in one directory, linked with `[[wikilinks]]`; there is no index and no
database, so the notes stay readable and editable by anything else.

## What it does

- **Find and write** — find notes by name or heading, grep their contents,
  search by `#tag`, create notes from templates, and keep daily and weekly notes.
- **Links** — insert and follow `[[links]]`, link to a single line with
  `[[note#^id]]` (picked from every line, as Logseq's `((` does), show the lines a link points at under it with `![[note#^id]]`,
  and rename a note along with every link to it.
- **References under a note** — every note shows what links to it, and the
  places that name it without a link, worked with the fold keys.
  Inspired by Logseq's linked references.
- **The link graph** — what a note is joined to, orphans, dead links, hubs, and
  the whole collection drawn as one HTML page.
- **Tasks** — every `- [ ]` across the notes in one list, ticked off, scheduled
  and triaged without leaving it.
- **A week at a time** — a week's notes, the tasks finished, and the calendar,
  laid out for a weekly review.
- **Pictures and files**, and an optional bridge to a **Claude Code** pane.

## Requirements

- Neovim 0.10 or later
- [fzf-lua](https://github.com/ibhagwan/fzf-lua) and the `fzf` binary
- [ripgrep](https://github.com/BurntSushi/ripgrep) (`rg`)
- Optional: `gcalcli` for the calendar, `rclone` for pictures kept in Google
  Drive or WebDAV, herdr or tmux for the Claude Code bridge

## Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "barewalker/fzfkasten.nvim",
  dependencies = { "ibhagwan/fzf-lua" },
  opts = {
    home = "~/notes", -- where the notes are
  },
}
```

## Getting started

The defaults are enough to start with. Daily and weekly notes go into `daily/`
and `weekly/` under `home`, and are made from `templates/daily.md` and
`templates/weekly.md` when those exist:

```lua
opts = {
  home = "~/notes",
  notes = {
    daily = { dir = "daily", template = "daily.md" },   -- %Y-%m-%d.md
    weekly = { dir = "weekly", template = "weekly.md" }, -- %G-W%V.md
  },
},
```

A few keys to begin with:

```lua
keys = {
  { "<leader>k",  "<cmd>FzfKastenPanel<CR>",         desc = "Fzfkasten panel" },
  { "<leader>kf", "<cmd>FzfKastenFindNotes<CR>",     desc = "Find notes" },
  { "<leader>kg", "<cmd>FzfKastenSearchContent<CR>", desc = "Grep notes" },
  { "<leader>kn", "<cmd>FzfKastenNewNote<CR>",       desc = "New note" },
  { "<leader>kd", "<cmd>FzfKastenDaily<CR>",         desc = "Today's note" },
  { "<leader>ki", "<cmd>FzfKastenInsert<CR>",        desc = "Insert a link" },
  { "<leader>kt", "<cmd>FzfKastenTaskList<CR>",      desc = "Tasks" },
  { "gf", "<cmd>FzfKastenGotoLink<CR>", ft = "markdown", desc = "Follow link" },
},
```

Then run `:checkhealth fzfkasten`: it says whether the notes directory, fzf-lua,
ripgrep and your templates were found. `:FzfKastenPanel` lists the commands
that are worth a menu, so the rarely used ones stay within reach.

## Manual

| | |
|---|---|
| [Configuration](docs/configuration.md) | every option and its default, note buffers, image preview, the health check |
| [Commands](docs/commands.md) | what each command does |
| [Links, embeds and references](docs/links.md) | line links, embeds, the references under a note, renaming |
| [Topics and tags](docs/topics.md) | every line under a #tag in one place, tidying tags |
| [The link graph](docs/graph.md) | the graph pickers, and drawing the graph |
| [Weeks and the calendar](docs/journal.md) | the week's notes, the digest, the calendar |
| [Tasks](docs/tasks.md) | the task list, its keys, and the task syntax |
| [Pictures and files](docs/attachments.md) | attaching and opening pictures and files |
| [Claude Code integration](docs/claude.md) | sending notes to a Claude Code pane |
| [Development](docs/development.md) | running the test suite |

`:help fzfkasten.txt` has the commands and options in Vim's help.

## Status

Beta. Everything described is implemented and in daily use, but options may
still change.

## License

MIT — see [LICENSE](LICENSE).
