# Links, embeds and references

## Following links to non-existing notes

By default, following a link whose note doesn't exist anywhere under `home` just warns. To create it from a template instead (telekasten's `follow_creates_nonexisting` behaviour):

```lua
require("fzfkasten").setup({
  follow_link = {
    create_nonexisting = true,      -- create the note (in home root) when missing
    new_note_template = nil,        -- template to use; falls back to `new_note_template`
  },
})
```

## Line links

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

**From the other end, `:FzfKastenInsertLineLink`**: when you are writing the note
that refers, rather than reading the one referred to. It lists every line in the
collection (fzf narrows them as you type, `<alt-/>` by romaji), and the one you
pick gets its id — minted on the spot if it has none — and the link goes in at
the cursor. `<alt-e>` puts an embed, `![[note#^id]]`, instead. Map it to `((` in
insert mode and it is typed the way Logseq's block references are:

```lua
{ "((", "<cmd>FzfKastenInsertLineLink<CR>", mode = "i", desc = "Insert link to a line" },
```

The id is written into the other note: through its buffer when it is open here
(so unsaved edits there are kept, and saved along with the id only when there
were none), or into its file — and only when the line still says what the picker
showed, so an id never lands on a line you have not seen.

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

## Embeds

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
them, and that anything other than Neovim shows only the `![[…]]`.

**`<C-w>f` opens the quote up.** It is Vim's "edit the file under the cursor in a
split", read as a note: on an embed it opens the other note in a split under
this one, as tall as the quote, at the quoted lines, with a bar beside them.
There the cursor goes where it likes and what you type is typed into the other
note — and the quote above follows as you type. Close the split as any other
(`<C-w>q`, `:q`). On a plain link (`[[note#^id]]`, `[[note#Heading]]`) it opens
the note at that place, the way `gf` would but beside this one; anywhere else it
is Vim's own `<C-w>f`. `embed.split_key` names another key, or `false` for none.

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
  split_key = "<C-w>f", -- open a link or embed in a split; false for none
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

**Notes tagged** are the notes tagged `#Atlas` as a whole, listed once each by
name with their opening line: a line of tags and nothing else (a `# Tag`
section at the end of a note), or `tags:` in the frontmatter (`tags: [Atlas]`,
`tags: Atlas`, or a list under `tags:`). A note on a subject (`Atlas.md`) so
shows the notes that belong to it.

**Linked references** are the lines that link to the note, read the way every
other part of fzfkasten reads a link: `[[Atlas]]`, `[[Atlas|alias]]`,
`[[Atlas#heading]]`, `[[dir/Atlas]]` and `![[Atlas#^id]]` all count, `[[Atlas-old]]`
does not — and the lines tagged `#Atlas` (any case; `#Atlas-2026` is another
tag), mixed in by date, so a journal tagged by subject gathers under the
subject's note. The note's own lines are never listed: they are above. A line pulled out of an outline means little on its own, so each comes
with the heading it is under, the list items it is nested in, and what is nested
under it (`references.context_lines`, 8). Notes are listed newest first by the
date in their name (`2026-11-18 …`, `2026-W47`), the rest after them by name.

**Unlinked mentions** are the lines that name the note without linking to it —
where a link is missing. Case is ignored; a name that begins or ends with a
letter or digit has to stand as a word, so `B12` is not found in `B120`; a
Japanese name is found wherever it is written. A note named by a date alone
(`2026-12-06`, `2026-W49`) is not looked for — such dates are due dates and
stamps, not mentions of the day (`unlinked_dates = true` looks anyway). Names shorter than
`references.unlinked_min_length` (3 characters) are not looked for. They start
folded: counted, not listed.

Their first line says how to get into them, since the cursor cannot reach
them where they are drawn: `zj` on the note's last line, or the key you mapped
to `:FzfKastenRead` (the command itself when none is). `references.hint =
false` leaves it out; a string says it your way.

### Reading a note whole

The references under a note are drawn below its last line, where the cursor
cannot go: they are for a glance while writing. To read a note with what has
gathered under it — a subject's note, say — open it whole with
`:FzfKastenRead` (this note; `:FzfKastenRead Atlas` for another), or *Read this
note whole* in the panel. `gf` on a `#tag` opens its note this way (see
[Topics](topics.md#a-topic-and-the-topics-note)).

The note's lines and its references are then one buffer, the references laid
out exactly as they are drawn under the note: move through it from top to
bottom, search it, yank from it, fold its sections with `za`. Above the note, a
line says how many lines refer to it, over which days, and the tags they carry
along. Every mention is listed, not only the `max_unlinked` drawn under the
note.

| Key | |
|---|---|
| `<CR>` | open the line where it is written: one of the note's lines in the note, a reference in its own note |
| `gf` | follow the link or tag under the cursor; anywhere else, as `<CR>` |
| `t` / `gl` | on a mention: add the note's name as a tag / make it a link |
| `u` | undo the last `t` or `gl` |
| `R` | look the references up again |
| `q` | back to the buffer you came from |

Nothing is written to the note: the buffer is made from it. Write in the note
itself (`<CR>` on its line), and coming back (`<C-o>`) lays the buffer out again
from what it now says. Folds are shared with the references under the note.

In a note named by a date (a daily, a weekly), a line of tags alone is the
day's line, not the note's tags: it is listed under Linked references, unless
it is under a `# Tag` heading.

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
| `gl` | | link the mention under the cursor, or the ones selected |
| `u` | | put back what the last `gl` rewrote (`:FzfKastenTaskUndo` anywhere) |
| `q` | | back up into the note |

Drawn under the note they are virtual lines, which no cursor can enter, so going
down into them opens the same rows as a real buffer in a split under the note,
where every motion, search and fold works. **What you fold there is what is
drawn under the note when you come back up**: close the group of a note you
have read, and it stays one line. Sections are folded alike in every note (close
the mentions once and they stay closed); a note's own groups are remembered per
note, for the session.

**The opened references go with their note** until you close them (`q`, `zk`
at the top, `:close`). Go to another buffer — from the note's window or from
the references, with a bufferline's `<S-h>`/`<S-l>`, `:b`, or `<CR>` on a row —
and the split is put away, the buffer you went to shown in the note's window.
Come back to the note (`<C-o>`, the bufferline, `:b`) and the split opens again
as you left it: the same height, folds and row, the cursor in the window it was
in. Open a row, read it, `<C-o>`, and go on down the references.

They are not a tab of their own: a bufferline lists the note only. The keys
that go to another buffer, pressed in the references, are pressed in the note's
window (`references.keys.pass`, by default `<S-h>`, `<S-l>`, `[b`, `]b` when
they are mapped), so they work there as they do in the note.

`zj`, `zM` and `zR` are mapped in note buffers only, and only add to what they
already do: `zj` goes into the references only where Vim's `zj` has no fold to
go to, and `zM`/`zR` first run whatever they ran before (a folding plugin's
version, or Vim's own). `fold_keys = false` leaves them alone; then
`:FzfKastenReferences` goes in and `:FzfKastenReferencesToggle` folds and
unfolds the references in one go. Both are in the panel too.

**Linking a mention** (`gl`) writes the note it is in: the first place on the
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
  unlinked_dates = false,     -- look for mentions of a date-named note too
  max_unlinked = 200,
  context_lines = 8,          -- lines nested under a linking line; 0 for all
  highlight = true,           -- colour the lines as markdown, as an embed is
  height = 0.4,               -- share of the note's window, opened
  fold_keys = true,           -- zj / zM / zR reach the references
  ignore_dirs = { "templates" },
  keys = { open = { "<CR>", "gf" }, link = "gl", undo = "u", close = "q",
    pass = { "<S-h>", "<S-l>", "[b", "]b" } },
  labels = { notes = "Notes tagged", linked = "Linked references", unlinked = "Unlinked mentions" },
},
```

Highlight groups: `FzfkastenRefSection` (the section lines), `FzfkastenRefNote`
(the note names), `FzfkastenRefBorder` (the rules and bars),
`FzfkastenRefContext` (the heading and items a line is under),
`FzfkastenRefText` (the lines themselves) and `FzfkastenRefMention` (the name,
in an unlinked mention).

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
