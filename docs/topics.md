# Topics and tags

A journal is written by the day and read back by subject. Tag the day's lines
(`08:30 #Atlas creep test #northwind`) and a topic gathers them.

## A topic, and the topic's note

`gf` on a `#northwind`, `:FzfKastenTopic northwind`, or *Topic* in the panel
(choose from the tags, the most used first) opens the topic: the note named
`northwind` (any case) read whole, with everything filed under the subject below
it, in one buffer to move, search, yank and fold through. It is laid out exactly
as the references under the note are drawn
(see [Reading a note whole](links.md#reading-a-note-whole)).

```
<CR> open where it is written · gf follow a link or tag · t tag / gl link a mention · …
northwind — 12 lines in 9 notes · 2026-08-03 … 2026-12-03 · along with #Atlas 10 · #globex 4
# northwind
What I know of them so far, written by hand.

── ▾ Notes tagged (2) ──
     2026-09-18 visit
     ▎ First visit: the lab and the line.
── ▾ Linked references (12) ──
     2026-12-03
     ▎ 08:30 - 12:00 #Atlas creep test #northwind #globex
── ▾ Unlinked mentions (3) ──
     2026-12-02
     ▎ 09:30 mail to northwind about the spec
```

- **The note** is what you write about the subject. Nothing written there needs
  tagging: being in that note is being in the topic. `<CR>` on its lines takes
  you into it to write. With no such note yet, its place holds one line,
  "No note northwind yet": `<CR>` there makes it from the template.
- **Notes tagged** are the notes tagged `#northwind` as a whole (a line of tags
  alone, or `tags:` in the frontmatter), by name with their opening lines.
- **Linked references** are the lines tagged `#northwind` or linking to
  `[[northwind]]`, newest day first, each with the heading and list items it is
  under and the items under it.
- **Unlinked mentions** are lines that name the subject but carry no tag —
  written in a hurry, or before the tag was thought of. `t` on one adds the tag
  at its end (before a `^id`), `gl` makes the name a link instead, `u` puts the
  line back. All of them are listed here; under the note only
  `references.max_unlinked` are drawn.

Tags are one subject whatever their case (`#UNI`, `#uni`).

| Key | |
|---|---|
| `<CR>` | open the line where it is written (on "No note … yet": make the note) |
| `gf` | follow the link or tag under the cursor; elsewhere, as `<CR>` |
| `t` / `gl` | tag a mention / make it a link |
| `u` | undo the last tagging or linking |
| `za` | fold a section or a note |
| `R` | look again |
| `q` | back |

## Tidying tags

`:FzfKastenTagTidy` (*Tidy tags* in the panel) lists tags that look like one tag
written differently: the same letters in another case, a letter or two apart, or
with a year after (`#EXPO`, `#expo`, `#EXPOS`, `#EXPO2026`).

```
## expo
#EXPO2026               12
#expo                   7
#EXPO                   6
#EXPOS                    2
```

- `<CR>` on a spelling rewrites the rest of its group to it, in every note. It
  asks for each spelling in turn, showing how many lines carry it and the newest
  of them, so a tag that means something else is seen and answered No.
- Each spelling is a fold over the lines it is on, newest first: `zo` / `za` to
  see how it is used. `gf` (or `<CR>`) on one of them opens the note there, to
  fix that line by hand; back in the list, it is listed again.
- A tag in the group that is really something else: delete its line (`dd`) first.
- The spelling you want is not listed: write it on a new line in the group, and `<CR>` on it.
- `u` puts the last rewrite back, and pressed again the one before (for this
  session); `R` lists again; `q` closes.

Only tags are rewritten — never `[[links]]`, a heading or plain text. A note
open with unsaved changes is left alone and named, so save it and run it again.
Codes that differ by a digit (`#P2505-02`, `#P2506-02`) are never grouped.
