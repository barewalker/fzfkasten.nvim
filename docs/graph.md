# The link graph

Backlinks answer "what points at this note", one note at a time. Four pickers
read the same `[[links]]` as one graph and answer what a single note cannot.

Nothing is indexed and nothing is cached: each command walks the collection when
you run it, which over 466 notes (24k lines) takes about 40ms — the same order as
the note finder's own index, and less than fzf takes to appear. A cache would
have to be invalidated by every write, every `git pull` and every edit made on a
phone, and a graph that is quietly out of date is worse than one that costs 40ms.

## `:FzfKastenLinkTree` — what this note is joined to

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

## `:FzfKastenOrphans` — notes joined to nothing

Notes with no link in and none out. In a Zettelkasten this is the working list:
these are the notes the collection has not connected to anything yet. A note
whose only link is broken is *not* an orphan — it reached out, and the link it
got wrong is the next picker's business.

## `:FzfKastenDeadLinks` — links pointing at nothing

Every `[[link]]` no note answers to: a note you meant to write, or a name that
drifted. `<enter>` opens the line the link is written on — with
[`follow_link.create_nonexisting`](links.md#following-links-to-non-existing-notes) set,
`gf` there writes the note from your template.

A link is resolved the way `:FzfKastenFollowLink` resolves it, so
`[[folder/note]]` and `[[note.md]]` are links to `note` and do not land here.
What is left is what is genuinely missing.

## `:FzfKastenHubs` — where the collection meets

Every connected note by how many links meet there, most first, backlinks in the
left column and links out in the right. Ties go to the note that is linked
*to*: being linked to is what makes a note a place others meet, while linking
out is something a note does on its own.

```
 26 ←    6 →   project-alpha
  9 ←    0 →   1on1
  0 ←    8 →   project-alpha-experiment
```

## What counts as a link here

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
