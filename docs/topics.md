# Topics and tags

A journal is written by the day and read back by subject. Tag the day's lines
(`08:30 #Atlas creep test #northwind`) and a topic gathers them.

## A topic, and the topic's note

`gf` on a `#northwind` opens the note named `northwind` when there is one (any
case), read whole: what you wrote about the subject, and under it every line
tagged or linked to it and every note tagged with it, in one buffer to move,
search and yank through (see [Reading a note whole](links.md#reading-a-note-whole)).
`<CR>` on the note's own lines takes you into the note to write. Nothing
written there needs tagging: being in that note is being in the topic.

When there is no such note yet, `gf` opens the topic buffer below, whose first
entry makes the note: `<CR>` on "No note #northwind yet" creates it from the
template, to write a summary over the lines.

`:FzfKastenTopic northwind`, or *Topic* in the panel
(choose from the tags, the most used first) opens a buffer of every line tagged
`#northwind` or linking to `[[northwind]]`, newest day first, each under the note
it is in. A tagged list item brings its sub-items along.

```
#northwind — 12 lines in 9 notes · 2026-08-03 … 2026-12-03
Along with: #Atlas 10 · #globex 4
<CR> open the line · t tag an untagged line · u undo · q close

## 2026-12-03
08:30 - 12:00 #Atlas creep test #northwind #globex

## 2026-11-20
...

── Untagged lines naming it (3) — t to tag ──

## 2026-12-02
09:30 mail to northwind about the spec
```

Notes tagged `#northwind` as a whole (a line of tags alone, or `tags:` in the
frontmatter) are listed by name above the lines, and the topic's own note is
the first entry, not cut into lines.

Tags are one subject whatever their case (`#UNI`, `#uni`). Lines that name the
subject but carry no tag — written in a hurry, or before the tag was thought of —
are listed last; `t` on one adds the tag at its end (before a `^id`), `u` takes
it off again. A note named like the tag is the topic itself and is not listed as
a mention.

| Key | |
|---|---|
| `<CR>` / `gf` | open the note at that line |
| `t` | tag an untagged line |
| `u` | undo the last tagging |
| `q` | close |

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
