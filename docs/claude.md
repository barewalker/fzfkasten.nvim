# Claude Code integration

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

## Setup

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

## Commands

*   **`:FzfKastenClaudePrompt <name>`**: Send a prompt registered in `claude.prompts`.
    The prompt's `note` is opened here and named in the text, so Claude reads it
    as context. `<Tab>` completes the configured names.
*   **`:FzfKastenClaudeSendBuffer`**: Put the current buffer to the pane, without
    submitting, so you can type the request after it.
*   **`:FzfKastenClaudeSendSelection`**: The same, for the selected line range.
*   **`:FzfKastenClaudePane`**: Pick which pane Claude is in, replacing the one
    picked earlier this session.

## Notes are named, views are pasted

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

## Which pane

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

## Pasted, not typed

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

## A pane on another machine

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

## Configured prompts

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

## Example Keymaps

```lua
{ "<leader>kc", "<cmd>FzfKastenClaudeSendBuffer<CR>", desc = "Name note to Claude" },
{ "<leader>kc", "<cmd>FzfKastenClaudeSendSelection<CR>", mode = "v", desc = "Name selection to Claude" },
{ "<leader>kC", "<cmd>FzfKastenClaudePane<CR>", desc = "Pick the Claude pane" },
{ "<leader>kr", "<cmd>FzfKastenClaudePrompt retro<CR>", desc = "Send retro prompt to Claude" },
```

If `claude.enabled` is `false`, or the multiplexer's CLI is not there, the
commands show a warning and do nothing — fzfkasten continues to work normally.
`:checkhealth fzfkasten` reports which pane a send would go to.
