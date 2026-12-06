# Commands

Fzfkasten provides several commands for managing your Zettelkasten notes:

*   **`:FzfKastenNewNote`**: Creates a new note. You will be prompted for a title and then presented with an `fzf-lua` picker to select an optional template from your `home/templates` directory. If no template is selected, it defaults to a basic note structure.

*   **`:FzfKastenLog`**: One picker for the whole journal. Lists the recent days (`daily.lookback_days`) and weeks (`weekly.lookback_weeks`), each marked ✓ when its note already exists. Existing notes preview and open; a date or week with no note yet is created from its template on select — so browsing old notes and filling in a missed day are the same action. `<ctrl-x>` enters a date by hand for anything older than the window. (`:FzfKastenPickDailyDate` is a kept alias.)

*   **`:FzfKastenWeekNotes [week]`** / **`:FzfKastenWeekDigest [week]`**: The notes dated in a week — as a picker, and as one buffer laying them out for a review. `week` is nothing (this week), `-1` (last week), `2026-W37`, or a date in it. See [Looking back over a week](journal.md#looking-back-over-a-week).

*   **`:FzfKastenAgenda [week]`**: A week of your calendar, one event per row, or several weeks with `..` (`0..1` is this week and next). `<enter>` opens the daily note of that day, `<alt-i>` inserts the event's line where you were, `<ctrl-r>` fetches again. Takes the same `week` as the week commands. See [The calendar](journal.md#the-calendar).

*   **`:FzfKastenFindDailyNotes`** / **`:FzfKastenFindWeeklyNotes`**: Open an `fzf-lua` picker over just the existing daily / weekly notes. `:FzfKastenLog` covers both with a preview and the ability to create, so these are mostly superseded, but they remain for browsing a single kind.

*   **`:FzfKastenTopic [tag]`**: The topic of a `#tag`: its note read whole with the notes and lines filed under it, or, with no note yet, the same offering to make it — see [Topics and tags](topics.md). With no argument, the tag under the cursor, else a list. `gf` on a `#tag` opens the same.

*   **`:FzfKastenRead [note]`**: This note (or the one named) read whole: its lines and, under them, what refers to it, in one buffer the cursor goes through — see [Links](links.md#reading-a-note-whole). `t` / `gl` on a mention tag it / link it.
*   **`:FzfKastenTagTidy`**: Tags that look like one tag written differently, and rewriting a group to one spelling — see [Topics and tags](topics.md).

*   **`:FzfKastenSearchByTag`**: First presents a list of all unique tags in your Zettelkasten, then displays notes containing the selected tag.

*   **`:FzfKastenFollowLink`**: Follow a `[[wikilink]]`. If the cursor is on a link, it opens that link directly; otherwise it lists every link in the buffer in an `fzf-lua` picker. Targets are resolved recursively across sub-directories (so links to notes in e.g. `journal/` resolve too). When several notes share the name, you get a picker to choose; when none exist, the link is created from a template if `follow_link.create_nonexisting` is enabled (see below).

*   **`:FzfKastenGotoLink`**: Like `:FzfKastenFollowLink` but cursor-only — follows the link under the cursor, and falls back to Vim's native `gf` when the cursor isn't on a link. Designed to be mapped to `gf` so the habit of pressing `gf` "just works":

    ```lua
    -- in a markdown ftplugin, or with an ft filter:
    { "gf", "<cmd>FzfKastenGotoLink<CR>", ft = "markdown", desc = "Follow wikilink / gf" }
    ```

*   **`:FzfKastenPanel`**: A menu of the commands that take an argument, with the usual arguments filled in — the digest and the week's notes for this week and last, the agenda for this week, this and next, and last, the recent notes, the graph pickers — and, last, the note panel (`:FzfKastenNotePanel`): pick a note, then open it, list its backlinks, rename or delete it. `panel.items` adds entries of your own (`{ label = "...", fn = "FzfKastenAgenda -2..0" }` or a function). The one-shot commands are not here on purpose: they are a key each, and a menu in front of them is a keystroke more.

*   **`:FzfKastenRecent`**: The notes written most recently, newest first, with preview — by mtime, which is the right clock for "what did I touch lately" even though it is the wrong one for "when is this note from" (a git checkout rewrites it). `recent.limit` (50) and `recent.ignore_dirs` (`templates`).

*   **`:FzfKastenAttach [file]`** / **`:FzfKastenAttachLink`** / **`:FzfKastenOpenAttachment`**: Add a picture or a file and link it at the cursor; link one already in the folder; open the one under the cursor. See [Pictures and files](attachments.md#pictures-and-files).

*   **`:FzfKastenLinkToDaily`**: Yank a link to the line the cursor is on, as `:FzfKastenYankLink` does, and write it into today's daily note as well — after the cursor of the window the daily is open in when it is on screen, at its end otherwise, and created from its template first when today's does not exist yet. The link goes through the daily's buffer when it is loaded, so unsaved edits there are kept. `block_id.daily_bullet` (`"- "`) is written in front of it. Four moves (yank, switch, paste, switch back) become one, for the case where a line in the minutes or a task list is what the day's thread is about.

*   **`:FzfKastenYankEmbed`**: Yank an embed of the line the cursor is on, `![[note#^id]]`, or of the lines selected, `![[note#^a..^b]]`, minting the ids. Pasted into another note it shows those lines there, and keeps showing what they currently say. See [Embeds](links.md#embeds).

*   **`:FzfKastenInsertLineLink`**: Pick a line anywhere in the collection and insert a link to it at the cursor, minting its `^id`; `<alt-e>` inserts an embed instead. Meant for `((` in insert mode. See [Line links](links.md#line-links).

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

*   **`:FzfKastenLinkTree [depth]`**: What the note you are in is joined to, both directions at once, as a tree — its links, the notes linking to it, and theirs. See [The link graph](graph.md#the-link-graph).

*   **`:FzfKastenGraphExport [depth]`**: The graph drawn instead of listed, as one HTML page. See [Drawing the graph](graph.md#drawing-the-graph).
*   **`:FzfKastenOrphans`** / **`:FzfKastenDeadLinks`** / **`:FzfKastenHubs`**: The same graph read three other ways — notes joined to nothing, links pointing at notes that don't exist, and notes by how much meets there. See [The link graph](graph.md#the-link-graph).

*   **`:FzfKastenTasks`**: Lists every open `- [ ]` checkbox across your notes. Pick one to jump to that line in its note; press `<ctrl-x>` to mark it done in the note itself. See [Tasks](tasks.md#tasks).

*   **`:FzfKastenTaskToggle`**: Toggles the checkbox on the current line between `- [ ]` and `- [x]`, stamping the completion time. Completing a task completes the open steps nested under it too; reopening it leaves them alone. Takes a range, so a visual selection is ticked in one go: its open tasks are all completed, and a selection with nothing open is reopened. See [Tasks](tasks.md#tasks).

*   **`:FzfKastenTaskAdd [text]`**: Captures a new task to a single fixed note (`tasks.capture_note`, or your first `tasks.always` entry), no note to open and no decision about where it goes. With no argument it prompts. See [Tasks](tasks.md#tasks).

*   **`:FzfKastenTaskInbox`**: Lists the checkboxes that `tasks.require_tag` leaves out, so you can triage them. See [Tasks](tasks.md#tasks).

*   **`:FzfKastenTaskMove`**: Moves the open task on the current line, with everything nested under it, to the capture note, leaving a link behind. See [Moving a task to the standing list](tasks.md#moving-a-task-to-the-standing-list).
*   **`:FzfKastenTaskTag`**: Tags the current line as a task, turning prose or a bare bullet into a checkbox on the way. Takes a range, so a visual selection is tagged in one go. See [Tasks](tasks.md#tasks).

*   **`:FzfKastenTaskCancel`**: Drops the task on the current line — out of the lists, still in the note — or reopens it if it is already dropped. See [Tasks](tasks.md#tasks).

*   **`:FzfKastenTaskUndo`**: Puts back the last task line the picker rewrote. Repeat to walk back through them. See [Tasks](tasks.md#tasks).

*   **Other existing commands:** (e.g., `:FzfKastenDaily`, `:FzfKastenWeekly`, `:FzfKastenFindNotes`, `:FzfKastenTags`, `:FzfKastenInsert`, etc.)
