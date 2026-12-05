# Weeks and the calendar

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
dated](tasks.md#how-a-note-is-dated): in a git-backed collection it says when the file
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
