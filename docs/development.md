# Development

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
