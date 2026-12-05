-- Task collection and picking.
--
-- Tasks are plain markdown checkboxes (`- [ ]` / `- [x]`) written directly in
-- your notes. There is no index, no database and no separate task file: every
-- call re-scans with ripgrep. Anything else that can edit markdown -- a mobile
-- git client, another editor, a script -- therefore stays in sync for free,
-- because the notes *are* the ledger.
--
-- Checkboxes nest. A checkbox indented under another is a subtask of it, and
-- inherits `require_tag` from it: deciding an item is yours is a decision about
-- the whole item, so its steps don't each need tagging. The picker keeps a
-- subtask under the item it belongs to, and a task hanging off a plain bullet
-- carries that bullet along -- a task line read on its own is the context the
-- list otherwise loses.

local fzf = require('fzf-lua')
local config = require('fzfkasten.config')
local utils = require('fzfkasten.utils')
local buffer = require('fzfkasten.buffer')
local romaji = require('fzfkasten.romaji')

local M = {}


-- A broken `tasks.date`/`tasks.filter` hook would otherwise warn once per
-- note (or per task) scanned.
local date_hook_warned = false
local filter_hook_warned = false

-- Lines rewritten in notes on disk, newest last, for `M.undo`.
--
-- Only the paths that write a file are recorded. The ones that edit a buffer
-- are Vim's `u` to undo, and a second undo stack over the same edit would
-- fight it: `u` puts the line back in the buffer, then this would put it back
-- in the file the buffer no longer agrees with.
--
-- Each entry keeps the line as it was and as we left it, so an undo can tell
-- "still as I left it" from "someone has edited this since" and refuse the
-- second rather than overwrite work it knows nothing about.
local history = {}
local HISTORY_MAX = 50

-- `added` marks an entry whose line was appended, not rewritten: it has no
-- `before` to restore, so `M.undo` deletes the line instead of replacing it.
--
-- `also` lists further lines of the same note rewritten by the same key --
-- `{ { lineno, before, after }, ... }`, the steps completed along with their
-- parent -- so that one undo puts back all of what one key did.
local function push(entry)
    table.insert(history, entry)
    if #history > HISTORY_MAX then
        table.remove(history, 1)
    end
end

local function remember(path, lineno, before, after, added, also)
    push({
        path = path, lineno = lineno, before = before, after = after, added = added, also = also,
    })
end

--- Put a rewrite of lines in a note on the undo history, so that
--- `:FzfKastenTaskUndo` puts it back like a task edit. For other writers that
--- change a note on disk, where Vim's `u` cannot reach: linking a mention from
--- the references is one. `also` as in `remember`.
function M.remember(path, lineno, before, after, also)
    remember(path, lineno, before, after, nil, also)
end

-- A note on disk changed under whatever is showing it. Every writer below ends
-- here, so the task list buffer redraws no matter where the write came from --
-- the list's own keys, the picker, `:FzfKastenTaskAdd` from the note you were
-- writing in. Without it a list left open beside you keeps showing the notes as
-- they were when it opened, and a task you just captured is missing from the
-- very view you captured it for.
--
-- Required here rather than at the top: `tasklist` requires this module, and
-- the pair would not load. Off screen the redraw costs nothing (see
-- `tasklist.refresh`), so writers do not have to ask whether the list is up.
--
-- Writers are called from fzf's actions and from `vim.ui.input` callbacks,
-- where changing a buffer can be refused outright (textlock). The note is
-- already written by then, so a redraw that cannot happen yet waits for the
-- loop instead of failing the write that asked for it -- the same reason the
-- `checktime` calls below are deferred.
local function changed()
    local list = require('fzfkasten.tasklist')
    if not pcall(list.refresh) then
        vim.schedule(list.refresh)
    end
end

-- Ask the user's `filter` hook whether to keep a task. A hook that raises
-- keeps the task: dropping tasks because someone's config threw would hide
-- work with nothing to show for it.
local function keep(task)
    local fn = config.options.tasks.filter
    if type(fn) ~= "function" then
        return true
    end
    local ok, verdict = pcall(fn, task)
    if not ok then
        if not filter_hook_warned then
            filter_hook_warned = true
            vim.notify(
                string.format("[Fzfkasten] tasks.filter raised on %s:%d: %s",
                    task.rel, task.lineno, tostring(verdict)),
                vim.log.levels.WARN
            )
        end
        return true
    end
    return verdict ~= false
end

-- Every note under `home`. Used when `patterns.scan` is nil.
local function all_notes()
    local glob = utils.join_path(config.options.home, "**/*." .. config.options.extension)
    return vim.fn.glob(glob, true, true) or {}
end

-- Files worth reading at all: only those containing a checkbox. Everything
-- else (frontmatter opt-out, heading scope, note date) needs line context, so
-- it is decided in Lua on this much smaller set.
--
-- `patterns.scan` is a ripgrep regex, not a Lua pattern, so it cannot be
-- derived from `patterns.open`/`done` -- the two are different languages.
-- Setting it to `false` skips the pre-filter and reads every note instead.
local function candidate_notes()
    local scan = config.options.tasks.patterns.scan
    if not scan then
        return all_notes()
    end
    if vim.fn.executable("rg") == 0 then
        vim.notify(
            "[Fzfkasten] 'rg' (ripgrep) not found; reading every note. "
            .. "Set tasks.patterns.scan = false to silence this.",
            vim.log.levels.WARN
        )
        return all_notes()
    end
    local out = vim.fn.systemlist({
        "rg", "--files-with-matches", "--no-messages",
        "--glob", "*." .. config.options.extension,
        "-e", scan,
        config.options.home,
    })
    -- rg exits 1 when nothing matches; that is not an error for us.
    if vim.v.shell_error > 1 then
        return {}
    end
    return out or {}
end

-- Parse the YAML-ish frontmatter block. Only flat `key: value` pairs are read,
-- which is all the note metadata fzfkasten itself writes.
-- Returns the pairs plus the line the block closes on (0 when there is none),
-- so scanning can start below it.
local function parse_frontmatter(lines)
    if lines[1] ~= "---" then
        return {}, 0
    end
    local fm = {}
    for i = 2, #lines do
        if lines[i] == "---" then
            return fm, i
        end
        local k, v = lines[i]:match("^([%w_-]+):%s*(.-)%s*$")
        if k then
            fm[k] = v
        end
    end
    return {}, 0 -- unterminated: not frontmatter after all
end

-- Fenced code blocks hold examples, not tasks. A note documenting task syntax
-- would otherwise report its own examples as real tasks.
local function fence_delimiter(line)
    return line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
end

-- A note's date, or nil when it doesn't record one.
--
-- Deliberately never falls back to mtime: notes living in a git repo have
-- their mtime rewritten on every checkout, so it says when the file was
-- synced, not when the note was written. Guessing from it would silently
-- drop real tasks out of a `since_days` window.
local function note_date(path, lines, fm)
    local o = config.options.tasks
    if type(o.date) == "function" then
        local ok, d = pcall(o.date, path, lines, fm)
        if ok and type(d) == "string" then
            local matched = d:match("(%d%d%d%d%-%d%d%-%d%d)")
            if matched then
                return matched
            end
        elseif not ok and not date_hook_warned then
            date_hook_warned = true
            vim.notify(
                string.format("[Fzfkasten] tasks.date raised on %s: %s", path, tostring(d)),
                vim.log.levels.WARN
            )
        end
    end

    local from_name = vim.fn.fnamemodify(path, ":t"):match("(%d%d%d%d%-%d%d%-%d%d)")
    if from_name then
        return from_name
    end

    for _, key in ipairs(o.date_keys or {}) do
        local v = fm[key]
        if v then
            local d = v:match("(%d%d%d%d%-%d%d%-%d%d)")
            if d then
                return d
            end
        end
    end
    return nil
end

--- The date a note records, read the way `since_days` reads it: the `date`
--- hook first, then the filename, then the frontmatter keys in `date_keys`.
--- nil when it records none -- never mtime, for the reason `note_date` gives.
---
--- Public because the week view asks the same question about every note, and
--- two answers to "when is this note from" would be one too many.
--- @param path string
--- @param lines string[] the note's lines; only the head is needed
--- @return string|nil "YYYY-MM-DD"
function M.date_of(path, lines)
    local fm = parse_frontmatter(lines or {})
    return note_date(path, lines or {}, fm)
end

local function is_falsy(v)
    return v == "false" or v == "no" or v == "off"
end

local function in_ignored_dir(rel)
    for _, dir in ipairs(config.options.tasks.ignore.dirs or {}) do
        if rel == dir or rel:sub(1, #dir + 1) == dir .. "/" then
            return true
        end
    end
    return false
end

local function heading_starts_tasks(text)
    local lowered = text:lower()
    for _, pat in ipairs(config.options.tasks.headings or {}) do
        if lowered:match(pat) then
            return true
        end
    end
    return false
end

-- Which lines of a note can hold a task: below the frontmatter, outside fenced
-- blocks, and -- when `scope` is "headings" -- under a heading that starts a
-- task list. A heading itself never qualifies.
--
-- Shared by `M.collect` and `M.tag` deliberately. Tagging a line the scan
-- skips would write a task that shows up nowhere, and two copies of these
-- rules would drift apart without anyone noticing until a task went missing.
-- @return table set of the 1-indexed line numbers that qualify
local function scannable_lines(lines, fm_end)
    local o = config.options.tasks
    local scannable = {}
    local in_scope = (o.scope ~= "headings")
    local fence = nil
    for lineno = fm_end + 1, #lines do
        local line = lines[lineno]
        local delim = fence_delimiter(line)
        if fence then
            -- Only a delimiter of the same kind, at least as long as the
            -- opening one, closes the block.
            if delim and #delim >= #fence and delim:sub(1, 1) == fence:sub(1, 1) then
                fence = nil
            end
        elseif delim then
            fence = delim
        else
            local heading = line:match("^#+%s+(.*)$")
            if heading then
                if o.scope == "headings" then
                    in_scope = heading_starts_tasks(vim.trim(heading))
                end
            elseif in_scope then
                scannable[lineno] = true
            end
        end
    end
    return scannable
end

-- How deep a list item sits, in display columns. A tab counts as four so a
-- note that mixes tabs and spaces still nests the way it looks like it does.
local function indent_width(line)
    local width = 0
    for ch in (line:match("^[ \t]*") or ""):gmatch(".") do
        width = width + (ch == "\t" and 4 or 1)
    end
    return width
end

-- The text of a list item that is *not* a checkbox, or nil when the line is
-- neither. A bullet holds no task, but tasks nest under it, and it is the
-- context they lose when the picker shows the task line by itself.
--
-- Checkboxes match this shape too, so callers test for one first.
local function bullet_text(line)
    return line:match("^%s*[-*+]%s+(.+)$") or line:match("^%s*%d+[%.%)]%s+(.+)$")
end

local function is_always(rel)
    for _, p in ipairs(config.options.tasks.always or {}) do
        if rel == p then
            return true
        end
    end
    return false
end

-- Does `text` carry `#<tag>`? The frontier stops `#todo` matching `#todos`,
-- and `#todo-x` / `#todo_list`: `-` and `_` belong to a tag (`patterns.tag`
-- reads them), so those are other tags that merely start with `todo`.
local function has_tag(text, tag)
    return text:find("#" .. vim.pesc(tag) .. "%f[^%w_-]") ~= nil
end

-- Strip the strikethrough a cancelled task wears, or return the text as it
-- came. Only a wrap around the whole text is removed: a `~~` the note's author
-- put there for their own reasons is theirs, not ours to unwrap.
local function unstrike(text, wrap)
    if not wrap or wrap == "" then
        return text
    end
    local inner = text:match("^" .. vim.pesc(wrap) .. "(.*)" .. vim.pesc(wrap) .. "$")
    return inner or text
end

-- Pull `(A)`, `due:YYYY-MM-DD` and the stamps out of the task text.
local function parse_task_text(text, o)
    local priority = text:match(o.patterns.priority)
    if priority then
        text = text:gsub(o.patterns.priority, "", 1)
    end
    local due = text:match(o.patterns.due)

    local done_at
    local stamp = o.done_stamp
    if stamp and stamp.pattern then
        done_at = text:match(stamp.pattern)
        if done_at then
            text = text:gsub(stamp.pattern, "")
        end
    end

    local cancelled_at
    local cancel = o.cancel_stamp
    if cancel and cancel.pattern then
        cancelled_at = text:match(cancel.pattern)
        if cancelled_at then
            text = text:gsub(cancel.pattern, "")
        end
    end
    -- The id names the line; it is not part of what the line says. Left in, it
    -- would trail every task in the picker and the list buffer both.
    --
    -- Off before the strikethrough comes off, because the id sits outside it
    -- (`~~案を作る~~ ^t3k9aa`): a text still carrying one is not wrapped end to
    -- end, so `unstrike` would find no wrap and leave both markers in the text.
    text = utils.strip_block_id(text)
    -- After the stamp, which sits outside the strikethrough.
    text = unstrike(vim.trim(text), o.cancel_strike)

    return vim.trim(text), priority, due, done_at, cancelled_at
end

-- Split a checkbox line into its checkbox ("- [ ] "), the mark inside it, and
-- the text after it -- or nil when the line holds no checkbox.
--
-- `patterns.toggle`'s captures cover the checkbox and nothing else, so the
-- text is whatever follows them. That is the one place the checkbox syntax is
-- pinned down, which is why rewriting a task goes through here.
-- @return table|nil `{ before, mark, after, rest }`; the line is exactly
--   `before .. mark .. after .. rest`, so rewriting the mark is a concat.
local function split_checkbox(line)
    local before, mark, after = line:match(config.options.tasks.patterns.toggle)
    if not before then
        return nil
    end
    return {
        before = before,
        mark = mark,
        after = after,
        rest = line:sub(#before + #mark + #after + 1),
    }
end

-- Keep a line's `^id` at its end, whatever a writer does to the rest of it.
--
-- Every writer below either appends (a completion stamp, a due date, a tag) or
-- wraps the text in a strikethrough. An id left in place would end up in the
-- middle of the line, or inside the strikethrough -- `~~redraw ^t3k9~~` reads as
-- though the id were part of what was dropped. Taking it off before the rewrite
-- and putting it back after means no writer has to know ids exist.
--
-- `rewrite` returning something other than a string is a refusal (nil plus a
-- reason), and is handed back untouched.
local function keeping_block_id(line, rewrite)
    local id = utils.block_id(line)
    if not id then
        return rewrite(line)
    end
    local out, err = rewrite(utils.strip_block_id(line))
    if type(out) ~= "string" then
        return out, err
    end
    return utils.with_block_id(out, id)
end

-- Flip a checkbox line between open and done, or nil when the line holds no
-- checkbox. A cancelled task is refused rather than silently reopened: `- [-]`
-- is a decision, and there is a command that reverses it.
local function toggle_line_bare(line)
    local o = config.options.tasks
    local cb = split_checkbox(line)
    if cb and cb.mark == o.marks.cancelled then
        return nil, "cancelled"
    end

    local now_done
    local toggled, n = line:gsub(o.patterns.toggle, function(before, m, after)
        now_done = m == o.marks.open
        return before .. (now_done and o.marks.done or o.marks.open) .. after
    end, 1)
    if n == 0 then
        return nil
    end

    local stamp = o.done_stamp
    if stamp and stamp.format and stamp.pattern then
        -- Drop any existing stamp first, so reopening leaves no trace and
        -- completing twice doesn't accumulate them.
        toggled = toggled:gsub(stamp.pattern, "")
        toggled = toggled:gsub("%s+$", "")
        if now_done then
            toggled = toggled .. os.date(stamp.format)
        end
    end
    return toggled
end

local function toggle_line(line)
    return keeping_block_id(line, toggle_line_bare)
end

-- The lines nested under `lineno`: everything below it indented further, up
-- to the first line that is not. Blank lines and lines that cannot hold a
-- task (`scannable`: inside a code fence) neither belong nor end the run, so
-- a fenced example written flush left under a step does not cut the steps
-- after it off from their parent.
local function nested_under(lines, lineno, scannable)
    local indent = indent_width(lines[lineno])
    local out = {}
    for i = lineno + 1, #lines do
        local line = lines[i]
        if scannable[i] and line:match("%S") then
            if indent_width(line) <= indent then
                break
            end
            table.insert(out, i)
        end
    end
    return out
end

-- Toggle the checkboxes on `line1..line2` of a note, and return what to write:
-- `{ [lineno] = new text }`, or nil plus a reason when nothing would change.
--
-- One line flips, as `toggle_line` does. A range goes one way as a whole:
-- while anything in it is still open, the open ones are completed and the
-- rest left alone; only a range with nothing open is reopened. Flipping each
-- line by itself would turn a half-finished list into its own negative, which
-- is never what selecting a list and ticking it means.
--
-- Completing a task completes the open steps nested under it, however deep
-- and whether or not the range reaches them: a parent ticked off over open
-- steps is a list that contradicts itself. A cancelled step stays cancelled.
-- Reopening does not travel down -- that the parent turned out unfinished
-- says nothing about which of its steps did.
local function toggle_lines(lines, line1, line2)
    local o = config.options.tasks
    local _, fm_end = parse_frontmatter(lines)
    local scannable = scannable_lines(lines, fm_end)
    local single = line1 == line2

    local function mark_of(lineno)
        local cb = split_checkbox(lines[lineno])
        return cb and cb.mark
    end

    -- A single line is taken as it is, as it always was; a range leaves out
    -- what cannot hold a task, so a fenced `- [ ]` in the middle of a
    -- selection is not rewritten.
    local open, closed, cancelled = {}, {}, false
    for lineno = line1, line2 do
        local mark = (single or scannable[lineno]) and mark_of(lineno)
        if mark == o.marks.cancelled then
            cancelled = true
        elseif mark == o.marks.open then
            table.insert(open, lineno)
        elseif mark then
            table.insert(closed, lineno)
        end
    end

    local out = {}
    if #open > 0 then
        for _, lineno in ipairs(open) do
            out[lineno] = toggle_line(lines[lineno])
            for _, below in ipairs(nested_under(lines, lineno, scannable)) do
                if not out[below] and mark_of(below) == o.marks.open then
                    out[below] = toggle_line(lines[below])
                end
            end
        end
    elseif #closed > 0 then
        for _, lineno in ipairs(closed) do
            out[lineno] = toggle_line(lines[lineno])
        end
    else
        return nil, cancelled and "cancelled" or nil
    end
    return out
end

-- Cancel a task, or reopen one already cancelled. Returns the rewritten line,
-- or nil plus a reason.
--
-- Cancelling is not completing, so a done task is refused: `- [x]` says the
-- work happened, and dropping it afterwards is a contradiction rather than
-- something to guess at. The line itself always stays -- that it was once a
-- task is the record worth keeping, and deleting it is what loses that.
--
-- The strikethrough goes around the text but inside the priority and the
-- stamp: `priority` is anchored to the start of the text, so `~~(A) foo~~`
-- would hide it, and the cancelling is not itself cancelled.
local function cancel_line_bare(line)
    local o = config.options.tasks
    local cb = split_checkbox(line)
    if not cb then
        return nil, "no checkbox"
    end
    -- `[X]` is done too: the scan reads it so, and cancelling it would put a
    -- stamp and a strike on work that happened.
    if cb.mark:lower() == o.marks.done:lower() then
        return nil, "done"
    end

    local lead, text = cb.rest:match("^(%s*)(.-)%s*$")
    if text == "" then
        return nil, "no checkbox"
    end

    -- Keep the priority marker where it is, ahead of anything we wrap.
    local kept = ""
    if text:match(o.patterns.priority) then
        local body = text:gsub(o.patterns.priority, "", 1)
        kept = text:sub(1, #text - #body)
        text = body
    end

    local reopening = cb.mark == o.marks.cancelled
    local stamp = o.cancel_stamp
    if stamp and stamp.pattern then
        text = vim.trim(text:gsub(stamp.pattern, ""))
    end
    text = unstrike(text, o.cancel_strike)

    if not reopening then
        if o.cancel_strike and o.cancel_strike ~= "" then
            text = o.cancel_strike .. text .. o.cancel_strike
        end
        if stamp and stamp.format and stamp.pattern then
            text = text .. os.date(stamp.format)
        end
    end

    local mark = reopening and o.marks.open or o.marks.cancelled
    return cb.before .. mark .. cb.after .. lead .. kept .. text
end

local function cancel_line(line)
    return keeping_block_id(line, cancel_line_bare)
end

-- Raise a line to a tagged task, or nil when there is nothing to raise it
-- from (blank line) or nothing left to do (already tagged).
--
-- Prose and bare bullets become checkboxes on the way: noticing mid-sentence
-- that a line is yours to do is exactly when you want one keystroke, not
-- three edits. The indent is kept so the line stays where it sits in a list.
local function tag_line_bare(line, tag)
    local o = config.options.tasks
    -- Any checkbox, whatever its mark: asking `open`/`done` instead would read
    -- a cancelled task as prose and bullet it a second time.
    if not split_checkbox(line) then
        local indent, text = line:match("^(%s*)(.-)%s*$")
        -- Strip a bullet the line already has, so promoting it doesn't write
        -- a second one ("- - [ ] x").
        text = text:gsub("^[-*]%s+", "")
        if text == "" then
            return nil
        end
        line = indent .. o.new_checkbox .. text
    end
    if has_tag(line, tag) then
        return nil
    end
    return line:gsub("%s*$", "") .. " #" .. tag
end

local function tag_line(line, tag)
    return keeping_block_id(line, function(bare) return tag_line_bare(bare, tag) end)
end

-- Build the checkbox line for a freshly captured task, or nil when there is
-- nothing to capture (blank text). The tag goes on so the new task lands in
-- the task list rather than the inbox: capture is a decision to do the thing,
-- and `require_tag` is what that decision looks like on disk.
local function new_task_line(text, tag, due)
    text = vim.trim(text or "")
    if text == "" then
        return nil
    end
    local line = config.options.tasks.new_checkbox .. text
    if tag and not has_tag(line, tag) then
        line = line .. " #" .. tag
    end
    -- Due last, past the text and the tag, the way the notes already write it
    -- (`redraw #todo due:...`). The caller resolves it to ISO first.
    if due and due ~= "" then
        line = line .. " due:" .. due
    end
    return line
end

-- Is `date` an absolute due date we will write? An ISO day, or a day with an
-- ISO HH:MM time. No relative forms, no seconds, no timezone: the writer's
-- output is the on-disk contract, so it stays exactly what `patterns.due`
-- reads back. Calendar validity (no 2026-02-30) is not checked -- the shape is,
-- same as everywhere else the syntax is matched rather than parsed.
local function valid_due(date)
    return date:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil
        or date:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d$") ~= nil
end

-- Day offsets for the words people reach for. Japanese keys sit alongside the
-- English so `明日` and `tomorrow` both land.
local REL_OFFSETS = {
    today = 0, ["今日"] = 0,
    tomorrow = 1, tom = 1, tmr = 1, ["明日"] = 1, ["あした"] = 1,
    ["明後日"] = 2, ["あさって"] = 2,
}
-- Weekday -> os.date("%w") number (0 = Sunday).
local WEEKDAYS = {
    sun = 0, sunday = 0, ["日"] = 0,
    mon = 1, monday = 1, ["月"] = 1,
    tue = 2, tuesday = 2, ["火"] = 2,
    wed = 3, wednesday = 3, ["水"] = 3,
    thu = 4, thursday = 4, ["木"] = 4,
    fri = 5, friday = 5, ["金"] = 5,
    sat = 6, saturday = 6, ["土"] = 6,
}

-- Turn a due spec into an absolute ISO date, or nil when it isn't one we know.
--
-- Absolute forms pass straight through (whatever `valid_due` accepts); the rest
-- are read relative to `now`: `today`/`tomorrow` (and `明日`), `+3d`/`2w`, and
-- weekday names (`fri`, `金`). A weekday resolves to the nearest day with that
-- name at or after `now`, so on a Tuesday `fri` is this week and `tue` is today.
--
-- `now` is a parameter, defaulting to today, so the relative resolution can be
-- tested against a fixed day rather than whenever the suite happens to run.
local function resolve_due(spec, now)
    spec = vim.trim(spec or "")
    if spec == "" then
        return nil
    end
    if valid_due(spec) then
        return spec
    end
    now = now or os.time()
    local key = spec:lower()
    -- Japanese keys don't lowercase, so try the raw spec for those.
    local off = REL_OFFSETS[key] or REL_OFFSETS[spec]
    if off then
        return os.date("%Y-%m-%d", utils.days_from(now, off))
    end
    local n, unit = key:match("^%+?(%d+)([dw])$")
    if n then
        local mult = unit == "w" and 7 or 1
        return os.date("%Y-%m-%d", utils.days_from(now, tonumber(n) * mult))
    end
    local wd = WEEKDAYS[key] or WEEKDAYS[spec]
    if wd then
        local today_wd = tonumber(os.date("%w", now))
        local delta = (wd - today_wd) % 7
        return os.date("%Y-%m-%d", utils.days_from(now, delta))
    end
    return nil
end

-- Set, replace or clear the `due:` on an open task. Returns the rewritten line,
-- or nil plus a reason.
--
-- A done or cancelled task is refused: a due date is when something still needs
-- doing, which a finished or dropped task no longer does. Refusing keeps the
-- writer from leaving a due date on a line no list would ever surface it from.
--
-- The token goes at the end of the text, past the priority and the tag, so it
-- reads the way the notes already write it (`(A) redraw #todo due:...`). An
-- empty date clears it, leaving no dangling space.
local function due_line_bare(line, date)
    local o = config.options.tasks
    local cb = split_checkbox(line)
    if not cb then
        return nil, "no checkbox"
    end
    if cb.mark ~= o.marks.open then
        return nil, "not open"
    end
    date = date and vim.trim(date) or ""

    -- Strip any existing due, its leading space and all, so setting is
    -- idempotent and clearing leaves the line as if it never had one.
    local stripped = line:gsub("%s*" .. o.patterns.due, ""):gsub("%s+$", "")
    if date == "" then
        return stripped
    end
    if not valid_due(date) then
        return nil, "bad date"
    end
    return stripped .. " due:" .. date
end

local function due_line(line, date)
    return keeping_block_id(line, function(bare) return due_line_bare(bare, date) end)
end

-- What a task sorts by: the outermost item it hangs off, or itself when it
-- hangs off nothing. Sorting a subtask on its own priority would scatter the
-- steps of one job across the list, which is exactly the context nesting is
-- there to keep. `root_lineno` is set for every collected task, so its absence
-- marks a task table that never went through `M.collect` (the suite builds
-- some by hand) and falls back to the task's own fields.
local function sort_key(task)
    if task.root_lineno then
        return task.root_priority, task.root_due, task.root_lineno
    end
    return task.priority, task.due, task.lineno
end

-- The orderings the picker cycles through with `<alt-s>`, in that order.
--
--   priority : what you decided matters, then what runs out first.
--   due      : what runs out first, whatever you decided about it.
--   added    : the order they were written down -- note date, then position in
--              the note. Captures append, so within one note this is capture
--              order; across notes it is when the note was written.
--
-- `priority` is first because it is the default, and `<alt-s>` from the last
-- mode comes back to it.
local SORTS = { "priority", "due", "added" }

--- The mode after `sort`, wrapping round. An unknown mode (or nil) is treated
--- as the default, so cycling from a stale value lands somewhere sensible.
--- Public because both the picker and the task list buffer cycle the ordering,
--- and they have to cycle it the same way.
--- @param sort string|nil
--- @return string
function M.next_sort(sort)
    for i, name in ipairs(SORTS) do
        if name == sort then
            return SORTS[i % #SORTS + 1]
        end
    end
    return SORTS[2]
end

-- The keys a task orders by, most significant first. All of them fall back to a
-- sentinel that sorts last, so "no due date" means "not urgent" rather than
-- "first". Everything is taken from the task's root (`sort_key`), which is what
-- keeps a subtask travelling with the item it is a step of.
local function sort_fields(task, sort)
    local priority, due, lineno = sort_key(task)
    if sort == "due" then
        return { due or "9999-99-99", priority or "~", task.path, lineno }
    elseif sort == "added" then
        return { task.date or "9999-99-99", task.path, lineno }
    end
    return { priority or "~", due or "9999-99-99", task.path, lineno }
end

--- Order `tasks` in place.
--- @param tasks table
--- @param sort string|nil one of `SORTS`; anything else means "priority"
--- @param reverse boolean|nil flip the order of the items, not of their steps
local function sort_tasks(tasks, sort, reverse)
    table.sort(tasks, function(a, b)
        local af, bf = sort_fields(a, sort), sort_fields(b, sort)
        for i = 1, #af do
            if af[i] ~= bf[i] then
                local before = af[i] < bf[i]
                if reverse then
                    return not before
                end
                return before
            end
        end
        -- Same item: its subtasks keep the order they are written in, whichever
        -- way the list is pointing. Reversing the steps of a job would make it
        -- unreadable, and the steps are not what you asked to sort.
        return a.lineno < b.lineno
    end)
    return tasks
end

-- Step `value` through `cycle`, wrapping round to nil ("off") after the last.
-- Shared by the view toggles below, each of which is a short list of modes the
-- picker and the list buffer cycle through the same way.
local function next_in(cycle, value)
    if value == nil then
        return cycle[1]
    end
    for i, name in ipairs(cycle) do
        if name == value then
            return cycle[i + 1]
        end
    end
    return nil
end

-- Which tasks a due filter keeps, each one wider than the last: what has run
-- out, what runs out by the end of today, by a week from now -- and, apart,
-- what has no due date at all. Cumulative because "what do I have to do by
-- Friday" includes what was due on Tuesday and is still open.
local DUE_FILTERS = { "overdue", "today", "week", "none" }

-- Whether to show finished work. `open` is the default and is never shown
-- in a prompt; `all` adds the done and cancelled, `closed` shows only them --
-- which is where you look for "did I already do this?".
local STATES = { "open", "all", "closed" }

-- What the list can be divided by. Off (nil) is a flat list, the default.
local GROUPS = { "note", "tag", "due" }

--- The due filter after `due`: nil -> overdue -> today -> week -> none -> nil.
--- @param due string|nil
--- @return string|nil
function M.next_due_filter(due)
    return next_in(DUE_FILTERS, due)
end

--- The state after `state`: open -> all -> closed -> open.
--- @param state string|nil
--- @return string
function M.next_state(state)
    return next_in(STATES, state or "open") or STATES[1]
end

--- The grouping after `group`: nil -> note -> tag -> due -> nil.
--- @param group string|nil
--- @return string|nil
function M.next_group(group)
    return next_in(GROUPS, group)
end

-- The due date a task runs out on: its own, or that of the nearest item it is
-- a step of. A step with no date of its own is due when the job is, and a
-- filter on "due this week" that dropped it would split the job in two.
local function effective_due(task)
    local t = task
    while t do
        if t.due then
            return t.due
        end
        t = t.parent
    end
    return nil
end

-- Today and a week from today, as `YYYY-MM-DD`, to compare due dates against.
-- A due date may carry a time (`2026-07-25T15:00`); only its day is compared,
-- which is what "overdue" means to someone reading a list in the morning.
local function due_horizon()
    return os.date("%Y-%m-%d"), os.date("%Y-%m-%d", utils.days_from(nil, 7))
end

-- Where a due date falls: overdue, today, within the week, later, or none.
-- Disjoint, so the grouping can put each task in exactly one of them.
local function due_bucket(due, today, week_end)
    if not due then
        return "none"
    end
    local day = due:sub(1, 10)
    if day < today then
        return "overdue"
    elseif day == today then
        return "today"
    elseif day <= week_end then
        return "week"
    end
    return "later"
end

local DUE_KEEPS = {
    overdue = { overdue = true },
    today = { overdue = true, today = true },
    week = { overdue = true, today = true, week = true },
    none = { none = true },
}

-- The tags a task is filed under: its own, then those of the items it is a
-- step of, nearest first, without repeats. `require_tag` is left out -- every
-- task carries it, so as a filter it keeps everything and as a group it
-- holds the whole list.
--
-- The ancestors' tags count for the same reason `require_tag` is inherited: a
-- step of a #budget job is about the budget, and a `#budget` filter that
-- dropped the steps would show the job without the work in it.
local function tags_of(task)
    local pattern = config.options.patterns.tag
    local skip = config.options.tasks.require_tag
    local seen, tags = {}, {}
    local t = task
    while t do
        for name in t.text:gmatch(pattern) do
            if name ~= skip and not seen[name] then
                seen[name] = true
                table.insert(tags, name)
            end
        end
        t = t.parent
    end
    return tags
end

--- Every tag the given tasks are filed under (see `tags_of`), in the order
--- they first appear -- so under the default ordering the tags on the most
--- pressing work come first.
--- @param list table entries from `M.collect`
--- @return string[] tag names, without the `#`
function M.tags_in(list)
    local seen, tags = {}, {}
    for _, task in ipairs(list) do
        for _, name in ipairs(tags_of(task)) do
            if not seen[name] then
                seen[name] = true
                table.insert(tags, name)
            end
        end
    end
    return tags
end

local DUE_LABELS = {
    overdue = "Overdue",
    today = "Today",
    week = "Within a week",
    later = "Later",
    none = "No due date",
}
local DUE_ORDER = { "overdue", "today", "week", "later", "none" }

--- Divide an already ordered task list into groups, keeping that order inside
--- each one.
---
---   note : one group per note, in the order the notes first come up.
---   tag  : one group per tag (see `tags_of`), in the order the tags first come
---          up, and the untagged last. A task with two tags is in both.
---   due  : overdue, today, within a week, later, no due date -- in that order,
---          whatever the list is sorted by, since they are a calendar.
---
--- A step is shown under its parent only when the parent is in the same group;
--- otherwise it is spelled out with its context, as a step whose parent was
--- filtered out is. `orphaned` holds that answer per group.
--- @param list table entries from `M.collect`, already sorted
--- @param by string one of "note", "tag", "due"
--- @return table list of `{ key, label, tasks, orphaned = { [task] = bool } }`
function M.group(list, by)
    local groups, index = {}, {}
    local function add(key, label, task)
        local g = index[key]
        if not g then
            g = { key = key, label = label, tasks = {}, orphaned = {} }
            index[key] = g
            table.insert(groups, g)
        end
        table.insert(g.tasks, task)
    end

    local today, week_end = due_horizon()
    for _, task in ipairs(list) do
        if by == "tag" then
            local tags = tags_of(task)
            for _, name in ipairs(tags) do
                add(name, "#" .. name, task)
            end
            if #tags == 0 then
                add("", "(no tag)", task)
            end
        elseif by == "due" then
            local bucket = due_bucket(effective_due(task), today, week_end)
            add(bucket, DUE_LABELS[bucket], task)
        else
            add(task.rel, task.rel, task)
        end
    end

    if by == "tag" and index[""] then
        -- The untagged go last: what you filed is what you were grouping for.
        for i, g in ipairs(groups) do
            if g.key == "" then
                table.remove(groups, i)
                table.insert(groups, g)
                break
            end
        end
    elseif by == "due" then
        local ordered = {}
        for _, key in ipairs(DUE_ORDER) do
            if index[key] then
                table.insert(ordered, index[key])
            end
        end
        groups = ordered
    end

    for _, g in ipairs(groups) do
        local members = {}
        for _, task in ipairs(g.tasks) do
            members[task] = true
        end
        for _, task in ipairs(g.tasks) do
            g.orphaned[task] = task.parent ~= nil and not members[task.parent]
        end
    end
    return groups
end

local STATE_LABELS = { all = "closed too", closed = "closed only" }
local DUE_FILTER_LABELS = {
    overdue = "overdue",
    today = "due by today",
    week = "due this week",
    none = "no due date",
}

--- What narrows or divides the view, in words, for a prompt or a heading to
--- show: `{ "#budget", "due this week", "closed too", "by note" }`. Empty for
--- the default view, which is never spelled out -- a label that is always
--- there is one you stop reading. The ordering is not in here; the picker and
--- the list buffer each say it their own way.
--- @param opts table the view's options
--- @return string[]
function M.view_flags(opts)
    local flags = {}
    if opts.tag then
        table.insert(flags, "#" .. opts.tag)
    end
    if opts.due then
        table.insert(flags, DUE_FILTER_LABELS[opts.due] or opts.due)
    end
    if STATE_LABELS[opts.state] then
        table.insert(flags, STATE_LABELS[opts.state])
    end
    if opts.group then
        table.insert(flags, "by " .. opts.group)
    end
    return flags
end

--- Collect tasks from every note under `home`.
--- @param opts table|nil `{ since_days = number|false, done = boolean,
---   cancelled = boolean, inbox = boolean, sort = string, reverse = boolean }`.
---   `since_days = false` disables the date window for this call; `inbox = true`
---   returns the checkboxes `require_tag` leaves out. `done` and `cancelled`
---   each add that state to the result; both are left out otherwise. `sort` is
---   "priority" (the default), "due" or "added", and `reverse` flips it.
---
---   The view filters: `state` is "open" (the default), "all" or "closed", and
---   sets `done` and `cancelled` both; `tag` keeps the tasks filed under that
---   tag, the items they are steps of counting (`#` optional); `due` is
---   "overdue", "today" (and before), "week" (the next seven days, and before)
---   or "none" (no due date), a step taking its parent's date when it has none.
--- @return table list of `{ text, id, done, done_at, cancelled, cancelled_at,
---   priority, due, path, rel, lineno, date, depth, parent, context, children,
---   children_closed, orphaned }`. `id` is the line's `^id` when it has one. The last six describe the nesting: `depth`
---   is how many checkboxes this one sits inside, `parent` the task table it
---   sits in (nil at the top), `context` the text of the list item directly
---   above it whatever that is, `children`/`children_closed` count its subtasks
---   and how many are done or cancelled, and `orphaned` marks a subtask whose
---   parent the filters dropped.
function M.collect(opts)
    opts = opts or {}
    local o = config.options.tasks
    local home = config.options.home
    -- `inbox` asks for the complement: checkboxes without the tag.
    local wants_tagged = not opts.inbox

    local since = opts.since_days
    if since == nil then
        since = o.since_days
    end
    local cutoff = since and since ~= false
        and os.date("%Y-%m-%d", utils.days_from(nil, -since)) or nil

    date_hook_warned = false
    filter_hook_warned = false
    local tasks = {}
    for _, path in ipairs(candidate_notes()) do
        local rel = path:sub(#home + 2)
        if not in_ignored_dir(rel) then
            local ok, lines = pcall(vim.fn.readfile, path)
            if ok and lines then
                local fm, fm_end = parse_frontmatter(lines)
                local opted_out = o.ignore.frontmatter_key
                    and is_falsy(fm[o.ignore.frontmatter_key])
                local date = note_date(path, lines, fm)
                -- A note with no date is never aged out: dropping tasks we
                -- can't date would hide them with no way to notice.
                local aged_out = cutoff and date and date < cutoff and not is_always(rel)
                -- With `require_tag`, an old note can still hold tasks you
                -- tagged, so it has to be read; only its untagged checkboxes
                -- age out. Without it, every checkbox is a task and an old
                -- note has nothing left to offer.
                local skip_note = opted_out or (aged_out and not o.require_tag)

                if not skip_note then
                    local scannable = scannable_lines(lines, fm_end)
                    -- The list items still open above the line being read,
                    -- outermost last. A checkbox indented past the one on top
                    -- is nested inside it, which is what makes a subtask a
                    -- subtask -- and how it inherits the tag.
                    local stack = {}
                    for lineno = fm_end + 1, #lines do
                        if scannable[lineno] then
                            local line = lines[lineno]
                            local raw = line:match(o.patterns.open)
                            local done, cancelled = false, false
                            if not raw then
                                raw = line:match(o.patterns.done)
                                done = raw ~= nil
                            end
                            if not raw and o.patterns.cancelled then
                                raw = line:match(o.patterns.cancelled)
                                cancelled = raw ~= nil
                            end
                            local bullet = not raw and bullet_text(line) or nil

                            if raw or bullet then
                                local indent = indent_width(line)
                                -- Close every item this line is a sibling of,
                                -- or has outdented past.
                                while #stack > 0 and stack[#stack].indent >= indent do
                                    table.remove(stack)
                                end
                                local parent = stack[#stack]

                                if not raw then
                                    -- A bullet is never a task and never
                                    -- introduces the tag, but it doesn't break
                                    -- the chain either: it passes down whatever
                                    -- the item above it decided, so a checkbox
                                    -- under a note under a task is still that
                                    -- task's subtask.
                                    table.insert(stack, {
                                        indent = indent,
                                        text = bullet,
                                        tagged = parent ~= nil and parent.tagged or false,
                                        depth = parent and parent.depth or 0,
                                        task = parent and parent.task or nil,
                                        root = parent and parent.root or nil,
                                    })
                                else
                                    local text, priority, due, done_at, cancelled_at =
                                        parse_task_text(raw, o)
                                    local task = {
                                        text = text,
                                        -- The line's `^id`, when it carries one, so
                                        -- a view can link to the task rather than
                                        -- to the note it sits in.
                                        id = utils.block_id(raw),
                                        done = done,
                                        done_at = done_at,
                                        cancelled = cancelled,
                                        cancelled_at = cancelled_at,
                                        priority = priority,
                                        due = due,
                                        path = path,
                                        rel = rel,
                                        lineno = lineno,
                                        date = date,
                                        depth = parent and parent.depth or 0,
                                        parent = parent and parent.task or nil,
                                        context = parent and parent.text or nil,
                                    }
                                    -- With `require_tag` set, a checkbox is a
                                    -- task only if tagged; the rest are inbox.
                                    -- A subtask of your task is yours too:
                                    -- tagging the item was the decision, and
                                    -- repeating it on every step of it is
                                    -- bookkeeping with nothing to show for it.
                                    local tagged = not o.require_tag
                                        or has_tag(text, o.require_tag)
                                        or (parent ~= nil and parent.tagged)
                                    -- The outermost item this one hangs off, so
                                    -- `sort_tasks` can keep a subtask under it
                                    -- rather than let its own priority scatter
                                    -- it across the list.
                                    local root = (parent and parent.root) or task
                                    task.root_lineno = root.lineno
                                    task.root_priority = root.priority
                                    task.root_due = root.due
                                    if task.parent then
                                        local p = task.parent
                                        p.children = (p.children or 0) + 1
                                        if done or cancelled then
                                            p.children_closed = (p.children_closed or 0) + 1
                                        end
                                    end
                                    table.insert(stack, {
                                        indent = indent,
                                        text = text,
                                        tagged = tagged,
                                        depth = task.depth + 1,
                                        task = task,
                                        root = root,
                                    })
                                    -- A tagged task never ages out. Tagging it
                                    -- was a decision; expiring it by date would
                                    -- hide work that was explicitly accepted,
                                    -- and it would fall out of the inbox too --
                                    -- invisible in both views. `since_days`
                                    -- bounds the inbox, not your commitments.
                                    if not (aged_out and not tagged)
                                        and tagged == wants_tagged and keep(task) then
                                        table.insert(tasks, task)
                                    end
                                end
                            elseif line:match("^%S") then
                                -- A paragraph at the margin ends the list.
                                -- Without this a checkbox indented under it
                                -- hung off the last item above, and took its
                                -- tag. Blank lines and indented prose do not:
                                -- they sit inside a loose list item.
                                stack = {}
                            end
                        elseif lines[lineno]:match("^%S") then
                            -- A heading (never scannable) ends it the same
                            -- way, and so does a fence at the margin.
                            stack = {}
                        end
                    end
                end
            end
        end
    end

    local state = opts.state or "open"
    if not (opts.done or state ~= "open") then
        tasks = vim.tbl_filter(function(t) return not t.done end, tasks)
    end
    -- Cancelled tasks are out of both lists by default: dropping one was the
    -- point. `cancelled = true` is how you go looking for what you dropped.
    if not (opts.cancelled or state ~= "open") then
        tasks = vim.tbl_filter(function(t) return not t.cancelled end, tasks)
    end
    if state == "closed" then
        tasks = vim.tbl_filter(function(t) return t.done or t.cancelled end, tasks)
    end
    if opts.tag and opts.tag ~= "" then
        local want = opts.tag:gsub("^#", "")
        -- `require_tag` is on every task, and `tags_of` leaves it out for that
        -- reason: filtering by it would otherwise empty the list.
        tasks = want == o.require_tag and tasks or vim.tbl_filter(function(t)
            return vim.tbl_contains(tags_of(t), want)
        end, tasks)
    end
    if opts.due and DUE_KEEPS[opts.due] then
        local keeps = DUE_KEEPS[opts.due]
        local today, week_end = due_horizon()
        tasks = vim.tbl_filter(function(t)
            return keeps[due_bucket(effective_due(t), today, week_end)] == true
        end, tasks)
    end

    -- A subtask whose parent the filters just dropped -- an open step under a
    -- finished item, an untagged parent in the inbox -- has no row above it to
    -- read the context off. Mark it so the picker spells the parent out inline
    -- instead of indenting it under nothing.
    local shown = {}
    for _, task in ipairs(tasks) do
        shown[task] = true
    end
    for _, task in ipairs(tasks) do
        task.orphaned = task.parent ~= nil and not shown[task.parent]
    end

    sort_tasks(tasks, opts.sort, opts.reverse)

    if type(o.on_collect) == "function" then
        pcall(o.on_collect, tasks)
    end
    return tasks
end

-- Task text as the list shows it: without the `due:` token, which gets its own
-- column, and without `require_tag`, which every task carries anyway -- both
-- would only spend width saying what the list already says.
local function display_text(text)
    local o = config.options.tasks
    text = text:gsub(o.patterns.due, "")
    if o.require_tag then
        text = text:gsub("#" .. vim.pesc(o.require_tag) .. "%f[%W]", "")
    end
    local squeezed = (" " .. text .. " "):gsub("%s+", " ")
    return vim.trim(squeezed)
end

-- How much of a parent bullet an entry spells out before cutting it. Context
-- is prose and runs long; past this it costs more width than it gives back.
local CONTEXT_WIDTH = 40

-- Cut `text` to `width` display columns, marking the cut. Counted in columns
-- rather than characters because the notes are largely Japanese, where one
-- character is two columns wide.
local function truncate(text, width)
    if vim.fn.strdisplaywidth(text) <= width then
        return text
    end
    for i = vim.fn.strchars(text), 1, -1 do
        local cut = vim.fn.strcharpart(text, 0, i)
        if vim.fn.strdisplaywidth(cut) <= width - 1 then
            return cut .. "…"
        end
    end
    return "…"
end

--- How a task reads on one line, without saying which note it came from: the
--- indent that puts a subtask under its parent, the priority, the text, how far
--- along its steps are, the due date, and the context it hangs off.
---
--- A subtask is indented under the item it belongs to, and an item with
--- subtasks shows how many are settled. When the parent isn't in the list --
--- it's a plain bullet, or the filters dropped it -- there is no row above to
--- read the context off, so the parent's text is spelled out on the line.
---
--- Public because the picker and the task list buffer both render it, and a
--- task that read differently in the two would be a task you had to recognise
--- twice.
--- A done or cancelled task, shown only when the view asks for them, is marked
--- `✓` or `✗` at its head; an open one carries no mark, so the default list
--- reads as it always has.
--- @param task table one entry from `M.collect`
--- @param orphaned boolean|nil overrides `task.orphaned`: a grouped view
---   decides per group whether the parent is on a row above
--- @return string
function M.entry_text(task, orphaned)
    local p = M.entry_parts(task, orphaned)
    local lead = p.nested and (string.rep("  ", p.depth) .. "↳ ") or ""
    local prefix = p.priority and string.format("(%s) ", p.priority) or ""
    local progress = p.progress and ("  " .. p.progress) or ""
    local due = p.due and string.format("  [due %s]", p.due) or ""
    local context = p.context and ("  ← " .. p.context) or ""
    return lead .. p.mark .. prefix .. p.text .. progress .. due .. context
end

--- The pieces `entry_text` joins, for a caller that lays them out itself --
--- the task list buffer puts the priority and the due date in columns of
--- their own. One function decides what a task says, so the picker and the
--- list cannot drift apart on it; only where each piece goes differs.
--- @param task table one entry from `M.collect`
--- @param orphaned boolean|nil as for `entry_text`
--- @return table `{ nested, depth, mark, priority, text, progress, due,
---   context }`: `nested` when the row sits under its parent's, `mark` the
---   `✓ `/`✗ ` of a closed task or "", `progress` like `[1/3]` or nil, and
---   `context` the parent's text, cut to width, when the parent has no row
function M.entry_parts(task, orphaned)
    if orphaned == nil then
        orphaned = task.orphaned
    end
    local depth = task.depth or 0
    local nested = depth > 0 and task.parent ~= nil and not orphaned
    local children = task.children or 0
    return {
        nested = nested,
        depth = nested and depth or 0,
        mark = task.done and "✓ " or task.cancelled and "✗ " or "",
        priority = task.priority,
        text = display_text(task.text),
        progress = children > 0
            and string.format("[%d/%d]", task.children_closed or 0, children) or nil,
        due = task.due,
        context = (not nested) and task.context
            and truncate(display_text(task.context), CONTEXT_WIDTH) or nil,
    }
end

--- Where a due date falls from today: "overdue", "today", "week" (within
--- seven days), "later" or "none". The buckets the due filter and the due
--- grouping use, public so the list can colour a date by the same rule.
--- @param due string|nil `YYYY-MM-DD`, optionally with a time
--- @return string
function M.due_bucket(due)
    local today, week_end = due_horizon()
    return due_bucket(due, today, week_end)
end

-- "rel:lineno: (A) text  [due ...]" -- the same shape show_backlinks uses, so
-- fzf-lua's entry_to_file parses it with `cwd = home`.
--
-- In a grouped view the group's label leads the text, padded to `width` so the
-- tasks line up: fzf has no rows that are not entries, so a heading line is not
-- an option, and the label on every row is also what lets you type `#budget`
-- or `Overdue` to narrow to a group.
local function to_entry(task, group, width)
    local label = ""
    local orphaned
    if group then
        local pad = width - vim.fn.strdisplaywidth(group.label)
        label = group.label .. string.rep(" ", pad) .. " │ "
        orphaned = group.orphaned[task]
    end
    return string.format("%s:%d: %s%s", task.rel, task.lineno, label, M.entry_text(task, orphaned))
end

--- Flip a single checkbox in a note on disk, keeping any loaded buffer in step.
--- Completing a task completes the open steps nested under it as well, and
--- one `M.undo` puts all of them back.
--- Refuses to touch a file whose buffer has unsaved changes.
--- @param path string absolute path to the note
--- @param lineno number 1-indexed line holding the checkbox
--- @return boolean true when the line was toggled
function M.toggle_at(path, lineno)
    if type(lineno) ~= "number" or lineno < 1 or vim.fn.filereadable(path) == 0 then
        return false
    end

    local bufnr = vim.fn.bufnr(path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        return false
    end

    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok then
        return false
    end
    local line = lines[lineno]
    if not line then
        return false
    end

    local out, why = toggle_lines(lines, lineno, lineno)
    if not out then
        vim.notify(
            why == "cancelled"
                and "[Fzfkasten] That task is cancelled. Reopen it first."
                or "[Fzfkasten] No checkbox on that line.",
            vim.log.levels.WARN
        )
        return false
    end

    -- The steps completed along with it ride on the same undo entry.
    local also = {}
    for below, text in pairs(out) do
        if below ~= lineno then
            table.insert(also, { lineno = below, before = lines[below], after = text })
        end
        lines[below] = text
    end
    vim.fn.writefile(lines, path)
    remember(path, lineno, line, out[lineno], nil, #also > 0 and also or nil)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        -- Cosmetic, and this may run from fzf's terminal context, so defer it.
        -- Correctness doesn't depend on it: everything re-reads from disk.
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
    changed()
    return true
end

--- Append `require_tag` to a checkbox, promoting an inbox entry to a task.
--- Without it the inbox would be a dead end: you could see what escaped, but
--- only fix it by hand.
--- @param path string absolute path to the note
--- @param lineno number 1-indexed line holding the checkbox
--- @return boolean true when the tag was added
function M.tag_at(path, lineno)
    local tag = config.options.tasks.require_tag
    if not tag then
        vim.notify("[Fzfkasten] tasks.require_tag is not set.", vim.log.levels.WARN)
        return false
    end
    if type(lineno) ~= "number" or lineno < 1 or vim.fn.filereadable(path) == 0 then
        return false
    end

    local bufnr = vim.fn.bufnr(path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        return false
    end

    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok or not lines[lineno] then
        return false
    end
    local line = lines[lineno]
    if not line:match(config.options.tasks.patterns.open)
        and not line:match(config.options.tasks.patterns.done) then
        vim.notify("[Fzfkasten] No task on that line.", vim.log.levels.WARN)
        return false
    end
    if has_tag(line, tag) then
        return false -- already a task; nothing to do
    end

    -- Through tag_line, so the tag goes in ahead of a `^id` the way
    -- `:FzfKastenTaskTag` puts it, rather than after it.
    local tagged = tag_line(line, tag)
    -- And an id with it under `block_id.on_tag`, as `:FzfKastenTaskTag`
    -- mints one: the same key has to leave the same line behind whether it
    -- was pressed in the note or on the row.
    if (config.options.block_id or {}).on_tag and not utils.block_id(tagged) then
        tagged = utils.with_block_id(tagged, utils.new_block_id(utils.block_ids(lines)))
    end
    lines[lineno] = tagged
    vim.fn.writefile(lines, path)
    remember(path, lineno, line, lines[lineno])
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
    changed()
    return true
end

-- The current-line editors below write to the buffer you are in. On a
-- non-modifiable buffer -- the dashboard, a terminal, a help page -- that throws
-- from deep inside nvim_buf_set_lines, so refuse with a word instead. The
-- picker's `_at` writers don't go through here: they write a file by path,
-- never the current buffer.
local function buffer_writable()
    if vim.bo.modifiable and not vim.bo.readonly and vim.bo.buftype == "" then
        return true
    end
    vim.notify("[Fzfkasten] Not an editable note buffer.", vim.log.levels.WARN)
    return false
end

--- Toggle the checkbox on the current line of the current buffer, or every
--- checkbox in a range.
---
--- Completing a task completes the open steps nested under it too. A range
--- goes one way as a whole: its open tasks are completed, and only a range
--- with nothing open is reopened (see `toggle_lines`). Either way it is one
--- change to the buffer, so one `u`.
--- @param opts table|nil `{ line1 = number, line2 = number }`, 1-indexed and
---   inclusive; defaults to the cursor line.
function M.toggle(opts)
    if not buffer_writable() then return end
    opts = opts or {}
    local line1 = opts.line1 or vim.api.nvim_win_get_cursor(0)[1]
    local line2 = opts.line2 or line1
    if line2 < line1 then
        line1, line2 = line2, line1
    end
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    line2 = math.min(line2, #lines)

    local out, why = toggle_lines(lines, line1, line2)
    if not out then
        local single = line1 == line2
        vim.notify(
            why == "cancelled"
                and (single and "[Fzfkasten] This task is cancelled. Reopen it first."
                    or "[Fzfkasten] Every task in that range is cancelled. Reopen them first.")
                or (single and "[Fzfkasten] No checkbox on this line."
                    or "[Fzfkasten] No checkbox in that range."),
            vim.log.levels.WARN
        )
        return
    end
    -- Line by line rather than the span in one piece, so marks and signs on
    -- the lines in between stay where they are. Still a single undo step:
    -- they are all made inside the one command.
    for lineno, text in pairs(out) do
        vim.api.nvim_buf_set_lines(0, lineno - 1, lineno, false, { text })
    end
end

-- Why `cancel_line` refused, in words. Shared so the buffer and the file paths
-- say the same thing.
local function cancel_refusal(why, here)
    if why == "done" then
        return "[Fzfkasten] That task is done, not dropped. Reopen it first "
            .. "if you meant to cancel it."
    end
    return "[Fzfkasten] No checkbox on " .. (here and "this" or "that") .. " line."
end

-- Why `due_line` refused, in words. Shared so the buffer and the file paths
-- say the same thing.
local function due_refusal(why, here)
    if why == "not open" then
        return "[Fzfkasten] That task isn't open; a due date is for something "
            .. "still to do."
    elseif why == "bad date" then
        return "[Fzfkasten] Expected a date like 2026-07-25 or 2026-07-25T15:00, "
            .. "or a relative one like tomorrow, +3d or fri."
    end
    return "[Fzfkasten] No checkbox on " .. (here and "this" or "that") .. " line."
end

--- Set, replace or clear the due date on the task on the current line. With no
--- argument the due date is cleared; otherwise it may be an absolute ISO date
--- (`2026-07-25`), a date and time (`2026-07-25T15:00`), or a relative form
--- (`tomorrow`, `+3d`, `2w`, `fri`, `金`) resolved to a concrete day.
---
--- Edits the buffer, not the file: this runs while you are writing the note,
--- so it is Vim's `u` that undoes it, like `M.tag`.
--- @param date string|nil the new due date, or nil/"" to clear
function M.set_due(date)
    if not buffer_writable() then return end
    local lineno = vim.api.nvim_win_get_cursor(0)[1]
    local cur = vim.api.nvim_get_current_line()
    -- Resolve a relative spec to ISO before the line surgery, which only knows
    -- absolute dates. An empty spec stays empty so due_line clears the due.
    local spec = date and vim.trim(date) or ""
    local resolved = date
    if spec ~= "" then
        resolved = resolve_due(spec)
        if not resolved then
            vim.notify(due_refusal("bad date", true), vim.log.levels.WARN)
            return
        end
    end
    local out, why = due_line(cur, resolved)
    if not out then
        vim.notify(due_refusal(why, true), vim.log.levels.WARN)
        return
    end
    if out == cur then
        vim.notify(
            (date == nil or vim.trim(date) == "")
                and "[Fzfkasten] No due date to clear."
                or "[Fzfkasten] Due date unchanged.",
            vim.log.levels.INFO
        )
        return
    end
    vim.api.nvim_buf_set_lines(0, lineno - 1, lineno, false, { out })
end

--- Set, replace or clear the due date on a task in a note on disk, by path and
--- line. The list's counterpart to `M.set_due`, taking the same date forms.
---
--- Writes the file rather than the current buffer, so it works from a view of
--- the tasks -- the list buffer, where the task is a row and not the line you
--- are on, and the buffer itself is never the ledger. Refuses to touch a file
--- whose buffer has unsaved changes, and is undone by `M.undo` rather than by
--- Vim's `u`, like the other `_at` writers.
--- @param path string absolute path to the note
--- @param lineno number 1-indexed line holding the checkbox
--- @param date string|nil the new due date, or nil/"" to clear
--- @return boolean true when the line was rewritten
function M.due_at(path, lineno, date)
    if type(lineno) ~= "number" or lineno < 1 or vim.fn.filereadable(path) == 0 then
        return false
    end

    local bufnr = vim.fn.bufnr(path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        return false
    end

    -- Resolve a relative spec before reading the note, so a typo costs nothing.
    local spec = date and vim.trim(date) or ""
    local resolved = date
    if spec ~= "" then
        resolved = resolve_due(spec)
        if not resolved then
            vim.notify(due_refusal("bad date"), vim.log.levels.WARN)
            return false
        end
    end

    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok or not lines[lineno] then
        return false
    end

    local line = lines[lineno]
    local out, why = due_line(line, resolved)
    if not out then
        vim.notify(due_refusal(why), vim.log.levels.WARN)
        return false
    end
    if out == line then
        vim.notify(
            spec == ""
                and "[Fzfkasten] No due date to clear."
                or "[Fzfkasten] Due date unchanged.",
            vim.log.levels.INFO
        )
        return false
    end

    lines[lineno] = out
    vim.fn.writefile(lines, path)
    remember(path, lineno, line, out)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
    changed()
    return true
end

--- Cancel the task on the current line, or reopen it if already cancelled.
function M.cancel()
    if not buffer_writable() then return end
    local lineno = vim.api.nvim_win_get_cursor(0)[1]
    local cancelled, why = cancel_line(vim.api.nvim_get_current_line())
    if not cancelled then
        vim.notify(cancel_refusal(why, true), vim.log.levels.WARN)
        return
    end
    vim.api.nvim_buf_set_lines(0, lineno - 1, lineno, false, { cancelled })
end

--- Cancel a single task in a note on disk, or reopen it if already cancelled.
--- Refuses to touch a file whose buffer has unsaved changes.
--- @param path string absolute path to the note
--- @param lineno number 1-indexed line holding the checkbox
--- @return boolean true when the line was rewritten
function M.cancel_at(path, lineno)
    if type(lineno) ~= "number" or lineno < 1 or vim.fn.filereadable(path) == 0 then
        return false
    end

    local bufnr = vim.fn.bufnr(path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        return false
    end

    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok or not lines[lineno] then
        return false
    end

    local line = lines[lineno]
    local cancelled, why = cancel_line(line)
    if not cancelled then
        vim.notify(cancel_refusal(why, false), vim.log.levels.WARN)
        return false
    end

    lines[lineno] = cancelled
    vim.fn.writefile(lines, path)
    remember(path, lineno, line, cancelled)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
    changed()
    return true
end

--- Tag the current line -- or every line in a range -- as a task, promoting
--- prose and bare bullets to checkboxes on the way.
---
--- Edits the buffer rather than the file, unlike `M.tag_at`: this runs while
--- you are writing the note, so refusing on an unsaved buffer would refuse
--- almost every time it is wanted. The range is what makes an old note full
--- of untagged checkboxes tractable -- select them and tag the lot.
--- @param opts table|nil `{ line1 = number, line2 = number }`, 1-indexed and
---   inclusive; defaults to the cursor line.
function M.tag(opts)
    if not buffer_writable() then return end
    local tag = config.options.tasks.require_tag
    if not tag then
        vim.notify("[Fzfkasten] tasks.require_tag is not set.", vim.log.levels.WARN)
        return
    end
    opts = opts or {}
    local line1 = opts.line1 or vim.api.nvim_win_get_cursor(0)[1]
    local line2 = opts.line2 or line1
    if line2 < line1 then
        line1, line2 = line2, line1
    end

    -- The whole buffer, because whether a line can hold a task depends on what
    -- is above it: the frontmatter, an open fence, the last heading.
    local all = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    line2 = math.min(line2, #all)
    local _, fm_end = parse_frontmatter(all)
    local scannable = scannable_lines(all, fm_end)

    -- Minted along with the tag when `block_id.on_tag` says so: a task is
    -- what gets linked to from the daily, and a link needs the id, so the
    -- id might as well be there from the start. One rewrite, so one `u`.
    local mint = (config.options.block_id or {}).on_tag
    local taken = mint and utils.block_ids(all) or nil

    local lines = {}
    local tagged = 0
    for lineno = line1, line2 do
        local line = all[lineno]
        local out = scannable[lineno] and tag_line(line, tag)
        if out then
            line = out
            tagged = tagged + 1
            if mint and not utils.block_id(line) then
                local id = utils.new_block_id(taken)
                taken[id] = true
                line = utils.with_block_id(line, id)
            end
        end
        table.insert(lines, line)
    end
    if tagged == 0 then
        vim.notify(
            line1 == line2
                and "[Fzfkasten] Nothing to tag on this line."
                or "[Fzfkasten] Nothing to tag in that range.",
            vim.log.levels.WARN
        )
        return
    end
    vim.api.nvim_buf_set_lines(0, line1 - 1, line2, false, lines)
end

-- Defined with the move itself, further down.
local undo_move

--- Put back the last task line the picker changed on disk -- the last
--- `<ctrl-x>`, `<ctrl-d>`, `<ctrl-t>` or `<alt-a>`. Repeat to walk back through
--- them. A rewrite is restored to its old text; a capture (`<alt-a>`, which
--- added a line rather than rewriting one) is undone by deleting that line.
---
--- A move (`M.move_at`) is undone whole: the task goes back to the note it
--- came from and out of the one it went to.
---
--- This is not Vim's undo and does not touch it: those keys write the note
--- itself, often without it being open, which is exactly where `u` cannot
--- reach. Edits you make in a buffer are `u`'s to undo, and are not recorded
--- here.
--- @return boolean true when a line was put back
function M.undo()
    local last = history[#history]
    if not last then
        vim.notify("[Fzfkasten] Nothing to undo.", vim.log.levels.INFO)
        return false
    end
    if last.kind == "move" then
        return undo_move(last)
    end

    local bufnr = vim.fn.bufnr(last.path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. last.path,
            vim.log.levels.WARN)
        return false
    end

    local ok, lines = pcall(vim.fn.readfile, last.path)
    -- Whatever we were going to undo is not there any more, so drop the entry:
    -- keeping it would only fail the same way on the next undo.
    if not ok or not lines[last.lineno] then
        table.remove(history)
        vim.notify("[Fzfkasten] That note has changed since; nothing put back.",
            vim.log.levels.WARN)
        return false
    end
    -- Someone has edited the line since -- possibly the task moved, possibly
    -- it was rewritten by hand. Their text is worth more than our undo.
    local intact = lines[last.lineno] == last.after
    for _, other in ipairs(last.also or {}) do
        intact = intact and lines[other.lineno] == other.after
    end
    if not intact then
        table.remove(history)
        vim.notify("[Fzfkasten] That line has changed since; left as it is.",
            vim.log.levels.WARN)
        return false
    end

    -- A capture added the line, so undoing it means removing the line; a
    -- rewrite is put back to its old text.
    if last.added then
        table.remove(lines, last.lineno)
    else
        lines[last.lineno] = last.before
        for _, other in ipairs(last.also or {}) do
            lines[other.lineno] = other.before
        end
    end
    vim.fn.writefile(lines, last.path)
    table.remove(history)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
    changed()
    return true
end

-- Where a captured task is written: `capture_note`, or the first `always`
-- entry, as an absolute path -- or nil plus a reason when neither is set.
--
-- Reusing `always[1]` is deliberate: that note is already scanned regardless
-- of `since_days`, so a task captured into it always surfaces. Adding a second
-- setting for the same file would only invite the two to disagree.
local function capture_target()
    local o = config.options.tasks
    local rel = o.capture_note or (o.always or {})[1]
    if not rel then
        return nil, "unset"
    end
    return utils.join_path(config.options.home, rel), rel
end

--- Append a new open task to the capture note (`tasks.capture_note`, or the
--- first `tasks.always` entry). This is the write side of a fixed task list:
--- record a todo from anywhere, no note to open and no decision about where it
--- goes. `require_tag`, if set, is added, so the capture lands in the task list
--- straight away rather than the inbox.
---
--- Recorded for `M.undo` as an addition, so `<alt-u>` right after a capture
--- deletes the line again -- the same key that walks back the picker's other
--- edits, doing here what it can't for a rewrite: removing the line outright.
--- @param text string the task text; the checkbox and tag are added here
--- @param due string|nil an ISO due date to append (already resolved)
--- @return boolean true when the task was written
--- Mint a `^id` on every task line in `line1..line2` (the whole buffer when
--- neither is given) that has none: a checkbox carrying `require_tag` when
--- one is set, any checkbox otherwise. For a note written before the ids
--- were, so its tasks can be linked to without visiting each. One buffer
--- write, so one `u` puts them all back.
--- @param opts table|nil `{ line1 = integer, line2 = integer }`
--- @return integer minted
function M.mint_ids(opts)
    if not buffer_writable() then return 0 end
    opts = opts or {}
    local all = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local line1 = opts.line1 or 1
    local line2 = math.min(opts.line2 or #all, #all)
    if line2 < line1 then line1, line2 = line2, line1 end
    local tag = config.options.tasks.require_tag
    local _, fm_end = parse_frontmatter(all)
    local scannable = scannable_lines(all, fm_end)
    local taken = utils.block_ids(all)

    local out, minted = {}, 0
    for lineno = line1, line2 do
        local line = all[lineno]
        if scannable[lineno] and split_checkbox(line) and not utils.block_id(line)
            and (not tag or has_tag(line, tag)) then
            local id = utils.new_block_id(taken)
            taken[id] = true
            line = utils.with_block_id(line, id)
            minted = minted + 1
        end
        out[#out + 1] = line
    end
    if minted > 0 then
        vim.api.nvim_buf_set_lines(0, line1 - 1, line2, false, out)
    end
    vim.notify(("[Fzfkasten] %d id%s minted."):format(minted, minted == 1 and "" or "s"),
        minted > 0 and vim.log.levels.INFO or vim.log.levels.WARN)
    return minted
end

-- The last line of the block that starts on `lineno`: the line itself and
-- everything under it indented further -- steps, notes, a fenced example.
--
-- Not `nested_under`, which answers for the task scan and so leaves fenced
-- lines out. What moves with a task is everything written under it, and a
-- fence opened inside the block belongs to it down to its closing line,
-- however that is indented. A fence that never closes is left where it is
-- rather than taken as far as the end of the note.
local function block_last(lines, lineno)
    local indent = indent_width(lines[lineno])
    local last, fence, before_fence = lineno, nil, nil
    for i = lineno + 1, #lines do
        local line = lines[i]
        if fence then
            last = i
            if line:match("^%s*" .. fence) then
                fence = nil
            end
        elseif line:match("%S") then
            if indent_width(line) <= indent then
                break
            end
            fence = line:match("^%s*(```)") or line:match("^%s*(~~~)")
            if fence then
                before_fence = last
            end
            last = i
        end
    end
    return fence and before_fence or last
end

-- What a link left behind is labelled with: the task's words, without the
-- tags, the priority and the brackets that would end the link early.
local function link_label(line)
    local cb = split_checkbox(line)
    local text = parse_task_text(vim.trim(cb and cb.rest or line), config.options.tasks)
    text = (" " .. text):gsub("%s#%S+", ""):gsub("[%[%]|]", "")
    return vim.trim((text:gsub("%s+", " ")))
end

-- Move the open task on `lineno` of `src`, with everything nested under it,
-- to the end of `dst`. Pure: returns what to write, or nil plus a reason.
--
-- The block is brought out to the margin, since it is a top-level task where
-- it lands, and `opts.tag` is put on its first line -- moving a task to the
-- standing list is deciding to do it, which is what the tag says.
--
-- `opts.leave` is what stays where the task was: "link" (a bullet linking to
-- the task, labelled with its words, so the note still says what was noted
-- that day), "embed" (`![[...]]`, which shows the task as it is now) or false
-- (nothing). A link needs something to point at, so the task is given a `^id`
-- when it has none -- and a new one when its own is already used in `dst`.
-- @param opts table `{ tag = string|nil, leave = "link"|"embed"|false, name = string }`
-- @return table|nil `{ src, dst, removed, left, added, dst_lineno }`
local function move_block(src, lineno, dst, opts)
    local o = config.options.tasks
    local head = src[lineno]
    local cb = head and split_checkbox(head)
    if not cb then
        return nil, "no checkbox"
    elseif cb.mark ~= o.marks.open then
        return nil, "not open"
    end

    local last = block_last(src, lineno)
    local prefix = head:match("^[ \t]*")
    local removed, block = {}, {}
    for i = lineno, last do
        local line = src[i]
        removed[#removed + 1] = line
        if line:sub(1, #prefix) == prefix then
            line = line:sub(#prefix + 1)
        else
            line = line:gsub("^[ \t]+", "")
        end
        block[#block + 1] = line
    end
    if opts.tag then
        block[1] = tag_line(block[1], opts.tag) or block[1]
    end

    local leave = opts.leave or false
    local id = utils.block_id(block[1])
    local taken = utils.block_ids(dst)
    if (id and taken[id]) or (not id and leave) then
        for other in pairs(utils.block_ids(src)) do
            taken[other] = true
        end
        id = utils.new_block_id(taken)
        block[1] = utils.with_block_id(block[1], id)
    end

    local left
    if leave then
        local bullet = prefix .. (head:match("^%s*([-*])") or "-") .. " "
        local target = opts.name .. "#^" .. id
        if leave == "embed" then
            left = bullet .. "![[" .. target .. "]]"
        else
            local label = link_label(block[1])
            left = bullet .. "[[" .. target .. (label ~= "" and ("|" .. label) or "") .. "]]"
        end
    end

    local new_src = {}
    for i = 1, lineno - 1 do new_src[#new_src + 1] = src[i] end
    if left then new_src[#new_src + 1] = left end
    for i = last + 1, #src do new_src[#new_src + 1] = src[i] end

    local new_dst = vim.list_extend({}, dst)
    vim.list_extend(new_dst, block)
    return {
        src = new_src, dst = new_dst,
        removed = removed, left = left, added = block, dst_lineno = #dst + 1,
    }
end

-- The buffer holding `path`, when it is loaded, or nil.
local function loaded(path)
    local bufnr = vim.fn.bufnr(path)
    return bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and bufnr or nil
end

local function unsaved(path)
    local bufnr = loaded(path)
    if bufnr and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        return true
    end
    return false
end

local function reload(path)
    local bufnr = loaded(path)
    if bufnr then
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
end

--- Move the open task on a line of a note, with the steps and notes nested
--- under it, to the capture note (`tasks.capture_note`, or the first
--- `tasks.always` entry), tagging it with `require_tag` on the way.
---
--- For a task written where it came up -- a daily note, the minutes of a
--- meeting -- that should live on the standing list from here on: there it is
--- scanned whatever `since_days` says, and it is in the one place the list is
--- kept. `tasks.move_leaves` decides what stays behind: a link to the task
--- (the default), an embed of it, or nothing.
---
--- Writes both notes on disk, so it is `M.undo` that puts the task back, in
--- one go, not Vim's `u`. Refuses when either note has unsaved changes.
--- @param path string absolute path to the note the task is in
--- @param lineno number 1-indexed line holding the checkbox
--- @return boolean true when the task was moved
function M.move_at(path, lineno)
    if type(lineno) ~= "number" or lineno < 1 or vim.fn.filereadable(path) == 0 then
        return false
    end
    local o = config.options.tasks
    local dst_path, rel = capture_target()
    if not dst_path then
        vim.notify(
            "[Fzfkasten] No capture note set. Point tasks.capture_note (or the "
            .. "first tasks.always entry) at the note tasks are moved to.",
            vim.log.levels.WARN
        )
        return false
    end
    path, dst_path = vim.fs.normalize(path), vim.fs.normalize(dst_path)
    if path == dst_path then
        vim.notify("[Fzfkasten] That task is already in " .. rel .. ".", vim.log.levels.INFO)
        return false
    end
    if unsaved(path) or unsaved(dst_path) then
        return false
    end

    local ok, src = pcall(vim.fn.readfile, path)
    if not ok then
        return false
    end
    local dst = {}
    if vim.fn.filereadable(dst_path) == 1 then
        local read_ok, read = pcall(vim.fn.readfile, dst_path)
        if not read_ok then
            vim.notify("[Fzfkasten] Couldn't read capture note: " .. dst_path, vim.log.levels.WARN)
            return false
        end
        dst = read
    else
        local dir = vim.fn.fnamemodify(dst_path, ":h")
        if vim.fn.isdirectory(dir) == 0 then
            vim.fn.mkdir(dir, "p")
        end
    end

    local leave = o.move_leaves
    if leave ~= "embed" and leave ~= false then
        leave = "link"
    end
    local out, why = move_block(src, lineno, dst, {
        tag = o.require_tag, leave = leave, name = utils.note_name(dst_path),
    })
    if not out then
        vim.notify(
            why == "not open"
                and "[Fzfkasten] That task isn't open; only something still to do is moved."
                or "[Fzfkasten] No checkbox on that line.",
            vim.log.levels.WARN
        )
        return false
    end

    -- The destination first: if the second write fails, the task is in both
    -- notes rather than in neither.
    vim.fn.writefile(out.dst, dst_path)
    vim.fn.writefile(out.src, path)
    push({
        kind = "move", path = path, lineno = lineno, removed = out.removed, left = out.left,
        dst = dst_path, dst_lineno = out.dst_lineno, added = out.added,
    })
    reload(path)
    reload(dst_path)
    changed()
    local steps = #out.added - 1
    vim.notify(("[Fzfkasten] Moved to %s%s."):format(rel,
        steps > 0 and (" with the %d line%s under it"):format(steps, steps == 1 and "" or "s") or ""))
    return true
end

--- Move the task on the current line to the capture note; see `M.move_at`.
---
--- The note is saved first when it has unsaved changes. Unlike the other
--- current-line editors this one cannot stay inside the buffer -- the task
--- has to arrive in another file -- and a move that left the two halves to be
--- undone separately, one by `u` and one not, would be worse than a save.
--- @return boolean true when the task was moved
function M.move()
    if not buffer_writable() then return false end
    local path = vim.api.nvim_buf_get_name(0)
    if path == "" then
        vim.notify("[Fzfkasten] This buffer is not a note on disk.", vim.log.levels.WARN)
        return false
    end
    if vim.bo.modified then
        local ok, err = pcall(vim.cmd, "silent update")
        if not ok then
            vim.notify("[Fzfkasten] Couldn't save this note: " .. tostring(err), vim.log.levels.WARN)
            return false
        end
    end
    local moved = M.move_at(path, vim.api.nvim_win_get_cursor(0)[1])
    if moved then
        -- Now rather than when the loop gets to it: the next key is pressed
        -- on this buffer, and it should not still show the task.
        pcall(vim.cmd, "checktime " .. vim.api.nvim_get_current_buf())
    end
    return moved
end

-- Undo a move: take the block back out of the note it went to, and put the
-- lines it was made from back where they were. Refused, and forgotten, when
-- either end has been edited since.
undo_move = function(last)
    if unsaved(last.path) or unsaved(last.dst) then
        return false
    end
    local ok_src, src = pcall(vim.fn.readfile, last.path)
    local ok_dst, dst = pcall(vim.fn.readfile, last.dst)
    local intact = ok_src and ok_dst
    if intact then
        for i, line in ipairs(last.added) do
            intact = intact and dst[last.dst_lineno + i - 1] == line
        end
        if last.left then
            intact = intact and src[last.lineno] == last.left
        else
            intact = intact and #src >= last.lineno - 1
        end
    end
    table.remove(history)
    if not intact then
        vim.notify("[Fzfkasten] Those notes have changed since the move; left as they are.",
            vim.log.levels.WARN)
        return false
    end

    for _ = 1, #last.added do
        table.remove(dst, last.dst_lineno)
    end
    if last.left then
        table.remove(src, last.lineno)
    end
    for i, line in ipairs(last.removed) do
        table.insert(src, last.lineno + i - 1, line)
    end
    -- The source first, for the reason `move_at` writes the other way round:
    -- a failure in between leaves the task in both notes.
    vim.fn.writefile(src, last.path)
    vim.fn.writefile(dst, last.dst)
    reload(last.path)
    reload(last.dst)
    changed()
    return true
end

function M.add(text, due)
    local o = config.options.tasks
    local line = new_task_line(text, o.require_tag, due)
    if not line then
        vim.notify("[Fzfkasten] Nothing to capture.", vim.log.levels.WARN)
        return false
    end

    local path, rel = capture_target()
    if not path then
        vim.notify(
            "[Fzfkasten] No capture note set. Point tasks.capture_note (or the "
            .. "first tasks.always entry) at a note to capture into.",
            vim.log.levels.WARN
        )
        return false
    end

    local bufnr = vim.fn.bufnr(path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].modified then
        vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        return false
    end

    local lines = {}
    if vim.fn.filereadable(path) == 1 then
        local ok, read = pcall(vim.fn.readfile, path)
        if not ok then
            vim.notify("[Fzfkasten] Couldn't read capture note: " .. path, vim.log.levels.WARN)
            return false
        end
        lines = read
    else
        -- First capture creates the note. Make its directory the way open_note
        -- does, so a fresh `tasks/active.md` just works with nothing set up.
        local dir = vim.fn.fnamemodify(path, ":h")
        if vim.fn.isdirectory(dir) == 0 then
            vim.fn.mkdir(dir, "p")
        end
    end

    if (config.options.block_id or {}).on_capture then
        line = utils.with_block_id(line, utils.new_block_id(utils.block_ids(lines)))
    end
    table.insert(lines, line)
    vim.fn.writefile(lines, path)
    remember(path, #lines, nil, line, true)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        vim.schedule(function()
            pcall(vim.cmd, "checktime " .. bufnr)
        end)
    end
    changed()
    vim.notify("[Fzfkasten] Captured to " .. rel, vim.log.levels.INFO)
    return true
end

-- Every `#tag` already used across the notes, sorted, with `require_tag` (the
-- one you almost always want) floated to the front. Gathered fresh with rg so
-- a tag coined an hour ago is offered now; falls back to reading notes when rg
-- is absent, like the task scan does.
local function collect_tags()
    local set = {}
    local extension = config.options.extension
    if vim.fn.executable("rg") == 1 then
        local out = vim.fn.systemlist({
            "rg", "--no-filename", "--no-messages", "--no-line-number",
            "-o", "--glob", "*." .. extension,
            "-e", "#[A-Za-z0-9_-]+",
            config.options.home,
        })
        if vim.v.shell_error <= 1 then
            for _, tag in ipairs(out or {}) do
                set[tag] = true
            end
        end
    else
        for _, path in ipairs(all_notes()) do
            local ok, lines = pcall(vim.fn.readfile, path)
            if ok and lines then
                for _, line in ipairs(lines) do
                    for name in line:gmatch("#[%w_-]+") do
                        set[name] = true
                    end
                end
            end
        end
    end

    local rt = config.options.tasks.require_tag
    local front = rt and ("#" .. rt) or nil
    if front then
        set[front] = nil
    end
    local tags = {}
    for tag in pairs(set) do
        table.insert(tags, tag)
    end
    table.sort(tags)
    if front then
        table.insert(tags, 1, front)
    end
    return tags
end

-- Append the `#tag` entries the user picked to `text`, skipping any it already
-- carries. Picker entries come with the `#` on; a `require_tag` pick is
-- harmless since `M.add` adds that one anyway.
local function with_tags(text, picked)
    for _, tag in ipairs(picked or {}) do
        local name = tag:gsub("^#", "")
        if name ~= "" and not has_tag(text, name) then
            text = text .. " #" .. name
        end
    end
    return text
end

-- fzf-lua runs an action's `fn` *before* it closes its window (core.lua calls
-- `fn_selected` then `fzf_win:close`), so a UI opened straight out of an action
-- races the teardown: the new window can be left as an on-screen artifact, and
-- plugins that hook InsertEnter (skkeleton and other IMEs) may fail to attach
-- to it. Opening it on a short timer, past the teardown, avoids both.
local function after_fzf(fn)
    vim.defer_fn(fn, 50)
end

--- Guided capture: ask for the task text, let you pick tags from the ones your
--- notes already use, then a due date (relative forms accepted), and write the
--- result with `M.add`. This is the assisted counterpart to typing a task by
--- hand: the tag list saves you misremembering a tag, and the due step takes
--- `tomorrow`/`+3d`/`fri` so you needn't work out the date.
---
--- Each step is skippable -- no tags, no due -- and an empty task cancels the
--- capture. The two fzf->input hops go through `after_fzf`, so the input opens
--- cleanly after the picker has torn down (see its note); `on_done` runs at the
--- end, and the task picker passes a reopen there so the new task lands in view.
--- @param seed string|nil prefills the task input (the picker seeds its query)
--- @param on_done function|nil called once the capture finishes or is abandoned
function M.capture(seed, on_done)
    on_done = on_done or function() end
    vim.ui.input({ prompt = "New task: ", default = seed or "" }, function(text)
        if not text or vim.trim(text) == "" then
            return -- cancelled: leave the list closed rather than reopen on nothing
        end

        local function finish(picked)
            local body = with_tags(vim.trim(text), picked)
            vim.ui.input({
                prompt = "Due (blank = none, e.g. tomorrow / +3d / fri / 2026-07-25): ",
            }, function(spec)
                local due
                if spec and vim.trim(spec) ~= "" then
                    due = resolve_due(spec)
                    if not due then
                        vim.notify(
                            "[Fzfkasten] Didn't recognise '" .. vim.trim(spec)
                            .. "'; captured without a due date.",
                            vim.log.levels.WARN
                        )
                    end
                end
                M.add(body, due)
                on_done()
            end)
        end

        local tags = collect_tags()
        if #tags == 0 then
            finish({})
            return
        end
        fzf.fzf_exec(tags, vim.tbl_deep_extend("force", config.options.fzf, {
            prompt = "Tags> ",
            fzf_opts = {
                -- `require_tag` sits first and `M.add` adds it anyway, so a bare
                -- <enter> (which takes the highlighted row) just reaffirms it.
                ["--multi"] = "",
                ["--header"] = "<tab> mark extra tags   <enter> confirm   <esc> cancel",
            },
            actions = {
                -- `selected` is the list of ticked tags, or empty on a bare
                -- <enter>. The due step is an input, so it waits for this
                -- picker to close (see `after_fzf`) before opening.
                ['default'] = function(selected)
                    local picked = selected or {}
                    after_fzf(function() finish(picked) end)
                end,
            },
        }))
    end)
end

--- Pick the checkboxes `require_tag` leaves out, for triage. Same picker as
--- `M.pick`; jump to one and tag it to promote it to a task.
--- @param opts table|nil forwarded to `M.collect`
function M.inbox(opts)
    if not config.options.tasks.require_tag then
        vim.notify(
            "[Fzfkasten] The inbox needs tasks.require_tag set; without it "
            .. "every checkbox is already a task.",
            vim.log.levels.WARN
        )
        return
    end
    M.pick(vim.tbl_extend("force", opts or {}, { inbox = true }))
end

-- The row of the tag chooser that clears the filter. Not a tag -- `#` cannot
-- start it -- so it can never be mistaken for one.
local ALL_TAGS = "(all tags)"

--- Choose a tag to narrow the tasks to, from the tags the tasks in `opts`'s
--- view are filed under -- not every tag in the collection, which would offer
--- tags that lead to an empty list. The first row clears the filter.
--- @param opts table the view's options; its own `tag` is ignored
--- @param on_pick fun(tag: string|nil) the tag without `#`, or nil for all
function M.choose_tag(opts, on_pick)
    local tags = M.tags_in(M.collect(vim.tbl_extend("force", opts, { tag = false })))
    local rows = { ALL_TAGS }
    for _, name in ipairs(tags) do
        table.insert(rows, "#" .. name)
    end
    fzf.fzf_exec(rows, vim.tbl_deep_extend("force", config.options.fzf, {
        prompt = "Tag> ",
        fzf_opts = { ["--no-sort"] = "" },
        actions = {
            ['default'] = function(selected)
                local row = selected and selected[1]
                if not row then return end
                local tag = row ~= ALL_TAGS and row:gsub("^#", "") or nil
                after_fzf(function() on_pick(tag) end)
            end,
        },
    }))
end

--- Pick an open task and jump to it in its source note.
--- `<ctrl-x>` marks the task done in its note and refreshes the list in place.
--- @param opts table|nil forwarded to `M.collect`
function M.pick(opts)
    opts = opts or {}
    -- Only an unfiltered view that is empty is nothing to show. A filter that
    -- matches nothing still opens, so the next press of the same key can move
    -- on to the next filter instead of throwing you out of the picker.
    if #M.collect(opts) == 0 and #M.view_flags(opts) == 0 then
        vim.notify(opts.inbox and "Inbox is empty." or "No open tasks found.",
            vim.log.levels.INFO)
        return
    end

    -- Contents as a function rather than a table so fzf's `reload` can
    -- regenerate them: that keeps the cursor where it is, and the next task
    -- moves up into place. Rebuilding the picker would send it back to the top.
    --
    -- `opts.filter`, when set by `<alt-/>`, is a `\m` Vim regex the romaji backend built
    -- from a romaji query; keep only the tasks whose text it matches so you can
    -- narrow a Japanese list without typing Japanese.
    local function contents(cb)
        local shown = vim.tbl_filter(function(task)
            return romaji.matches(task.text, opts.filter)
        end, M.collect(opts))
        if opts.group then
            local groups = M.group(shown, opts.group)
            local width = 0
            for _, g in ipairs(groups) do
                width = math.max(width, vim.fn.strdisplaywidth(g.label))
            end
            for _, g in ipairs(groups) do
                for _, task in ipairs(g.tasks) do
                    cb(to_entry(task, g, width))
                end
            end
        else
            for _, task in ipairs(shown) do
                cb(to_entry(task))
            end
        end
        cb()
    end

    local function open(selected)
        if not selected or #selected == 0 then return end
        local entry = fzf.path.entry_to_file(selected[1], { cwd = config.options.home })
        if not entry.path then return end
        buffer.edit(entry.path)
        if entry.line then
            -- Jump to the head of the task line. Entries carry no meaningful
            -- column, and a `:` in the task text (a time like 15:00, a URL)
            -- makes `entry_to_file` read a bogus, out-of-range column that
            -- `nvim_win_set_cursor` rejects -- so ignore `entry.col` entirely.
            local last = vim.api.nvim_buf_line_count(0)
            local line = math.min(entry.line, last)
            vim.api.nvim_win_set_cursor(0, { line, 0 })
        end
    end

    -- The ordering goes in the prompt, not the header: it is state, and it has
    -- to be readable at a glance to tell "nothing urgent" from "sorted by
    -- something else". The default ordering is left unsaid -- a prompt that
    -- always carries a tag is one you stop reading.
    -- The filters and the grouping go there too, for the same reason: a list
    -- narrowed to `#budget` that does not say so reads as all there is.
    local label = opts.inbox and "Inbox" or "Tasks"
    local flags = {}
    if (opts.sort and opts.sort ~= SORTS[1]) or opts.reverse then
        table.insert(flags, (opts.sort or SORTS[1]) .. (opts.reverse and ", reversed" or ""))
    end
    vim.list_extend(flags, M.view_flags(opts))
    if #flags > 0 then
        label = label .. " (" .. table.concat(flags, ", ") .. ")"
    end
    -- Two lines: what the keys do to a task, then what they do to the view.
    local header = (config.options.tasks.require_tag and opts.inbox
        and "<ctrl-t> tag as task   <ctrl-x> mark done   <ctrl-d> cancel   <alt-a> add   <alt-u> undo"
        or "<ctrl-x> mark done   <ctrl-d> cancel   <alt-a> add   <alt-u> undo")
        .. "\n" .. romaji.header_hint(
            "<alt-s> sort   <alt-r> reverse   <alt-t> tag   <alt-e> due   <alt-x> closed   <alt-g> group")

    -- Reopen with `changed` merged in, carrying the fzf query over so changing
    -- the order doesn't throw away what you had typed to narrow the list.
    local function reopen(changed, query)
        local next_opts = vim.tbl_extend("force", opts, changed)
        next_opts.query = query
        after_fzf(function() M.pick(next_opts) end)
    end

    fzf.fzf_exec(contents, vim.tbl_deep_extend("force", config.options.fzf, {
        prompt = romaji.prompt(label, opts.filter),
        -- Entries carry paths relative to `home`; without this the previewer
        -- resolves them against Neovim's cwd and fails to stat the note.
        cwd = config.options.home,
        previewer = "builtin",
        fzf_opts = {
            ["--delimiter"] = ":",
            ["--with-nth"] = "3..",
            ["--no-sort"] = "",
            ["--header"] = header,
            -- Restored when the picker reopens itself (a sort change); nil on a
            -- fresh open, which fzf reads as no query.
            ["--query"] = opts.query,
        },
        actions = {
            ['default'] = open,
            -- Promote an inbox entry: tag it, and it moves to the task list.
            ['ctrl-t'] = {
                fn = function(selected)
                    if not selected or #selected == 0 then return end
                    local entry = fzf.path.entry_to_file(selected[1], { cwd = config.options.home })
                    if entry.path and (entry.line or 0) > 0 then
                        M.tag_at(entry.path, entry.line)
                    end
                end,
                reload = true,
            },
            -- `reload` re-runs `contents` in place: fzf keeps the cursor index,
            -- so the task below the one just completed moves up under it and
            -- you can work down the list without losing your place.
            ['ctrl-x'] = {
                fn = function(selected)
                    if not selected or #selected == 0 then return end
                    local entry = fzf.path.entry_to_file(selected[1], { cwd = config.options.home })
                    -- `entry.line` is 0 when the entry carried no line number,
                    -- and 0 is truthy in Lua.
                    if entry.path and (entry.line or 0) > 0 then
                        M.toggle_at(entry.path, entry.line)
                    end
                end,
                reload = true,
            },
            -- Reach for this the moment a keypress lands on the wrong row:
            -- the task is gone from the list and `u` cannot help, because
            -- the note was written, not the buffer.
            ['alt-u'] = {
                fn = function() M.undo() end,
                reload = true,
            },
            -- Drop a task without deleting the line: it leaves the list the
            -- same way a completed one does, and the note still says you
            -- once meant to do it.
            ['ctrl-d'] = {
                fn = function(selected)
                    if not selected or #selected == 0 then return end
                    local entry = fzf.path.entry_to_file(selected[1], { cwd = config.options.home })
                    if entry.path and (entry.line or 0) > 0 then
                        M.cancel_at(entry.path, entry.line)
                    end
                end,
                reload = true,
            },
            -- Capture a new task with the guided input: text, then tags picked
            -- from those your notes already use, then a due date that takes
            -- `tomorrow`/`+3d`/`fri`. `field_index = "{q}"` hands the fzf query
            -- over as the seed, so whatever you had typed prefills the task.
            --
            -- Not `<ctrl-a>`: that is fzf's own "jump to line start" and worth
            -- keeping. This closes the picker (no `reload`), and `M.capture`
            -- reopens it via `on_done` once the task is written, so the new
            -- task lands back in the list -- the query and cursor reset, which
            -- is the cost of stepping out to a real input with completion.
            ['alt-a'] = {
                fn = function(selected)
                    local seed = (selected and selected[1]) or ""
                    -- Wait for this picker to close before opening the input,
                    -- or it races the teardown -- see `after_fzf`.
                    after_fzf(function()
                        -- Reopen without the query: the new task has to be
                        -- visible for the reopen to be worth anything, and
                        -- whatever narrowed the list before probably hides it.
                        local next_opts = vim.tbl_extend("force", opts, {})
                        next_opts.query = nil
                        M.capture(seed, function() M.pick(next_opts) end)
                    end)
                end,
                field_index = "{q}",
            },
            -- Cycle the ordering: priority -> due -> added -> priority. Not a
            -- `reload`, which would re-run `contents` but leave the prompt
            -- claiming the old order; reopening is what keeps the two agreeing.
            -- `field_index = "{q}"` hands the query over so it survives the trip.
            ['alt-s'] = {
                fn = function(selected)
                    reopen({ sort = M.next_sort(opts.sort) }, selected and selected[1])
                end,
                field_index = "{q}",
            },
            -- Flip the order. Independent of which ordering is in force, so
            -- "least urgent first" and "oldest first" are each one more key.
            ['alt-r'] = {
                fn = function(selected)
                    reopen({ reverse = not opts.reverse }, selected and selected[1])
                end,
                field_index = "{q}",
            },
            -- Narrow to one tag, chosen from the tags the tasks in view carry.
            -- The chooser is a second picker, so this one closes first.
            ['alt-t'] = {
                fn = function(selected)
                    local query = selected and selected[1]
                    after_fzf(function()
                        M.choose_tag(opts, function(tag)
                            local next_opts = vim.tbl_extend("force", opts, {})
                            next_opts.tag = tag
                            next_opts.query = query
                            M.pick(next_opts)
                        end)
                    end)
                end,
                field_index = "{q}",
            },
            -- Cycle the due filter: overdue -> due by today -> this week -> no
            -- due date -> off. Not `<alt-d>`, which is fzf's kill-word.
            ['alt-e'] = {
                fn = function(selected)
                    reopen({ due = M.next_due_filter(opts.due) or false }, selected and selected[1])
                end,
                field_index = "{q}",
            },
            -- Cycle what is shown: open -> closed too -> closed only -> open.
            -- On a closed row `<ctrl-x>` reopens a done task and `<ctrl-d>` a
            -- cancelled one, the same keys that closed them.
            ['alt-x'] = {
                fn = function(selected)
                    reopen({ state = M.next_state(opts.state) }, selected and selected[1])
                end,
                field_index = "{q}",
            },
            -- Cycle the grouping: by note -> by tag -> by due -> flat.
            ['alt-g'] = {
                fn = function(selected)
                    reopen({ group = M.next_group(opts.group) or false }, selected and selected[1])
                end,
                field_index = "{q}",
            },
            -- Narrow the list by romaji: the backend turns what you type into a Vim
            -- regex over the task text (matched in `contents`), so `kaigi` finds
            -- 会議. Reopens the picker with the new filter in `opts.filter`.
            ['alt-/'] = romaji.action(function(re)
                local next_opts = vim.tbl_extend("force", opts, {})
                next_opts.filter = re
                -- The romaji query is what narrows now; keeping the fzf query
                -- that seeded it would filter the results a second time, by
                -- romaji they don't contain, and show nothing.
                next_opts.query = nil
                M.pick(next_opts)
            end, opts.filter),
        },
    }))
end

-- Pure helpers exposed for the test suite (tests/tasks_spec.lua). These do the
-- fragile string surgery -- rewriting a mark, wrapping a strike inside a
-- priority, stripping a stamp -- that has regressed before, so they are pinned
-- down by tests. Underscore-prefixed and not part of the public API.
M._test = {
    unstrike = unstrike,
    parse_task_text = parse_task_text,
    split_checkbox = split_checkbox,
    toggle_line = toggle_line,
    toggle_lines = toggle_lines,
    move_block = move_block,
    block_last = block_last,
    cancel_line = cancel_line,
    tag_line = tag_line,
    new_task_line = new_task_line,
    valid_due = valid_due,
    resolve_due = resolve_due,
    due_line = due_line,
    has_tag = has_tag,
    scannable_lines = scannable_lines,
    parse_frontmatter = parse_frontmatter,
    sort_tasks = sort_tasks,
    note_date = note_date,
    -- The undo stack is module state, so a suite that exercises the writers has
    -- to be able to start each case from empty -- otherwise one case's rewrite
    -- is what the next case's undo puts back.
    reset_history = function() history = {} end,
    history_size = function() return #history end,
    HISTORY_MAX = HISTORY_MAX,
    indent_width = indent_width,
    bullet_text = bullet_text,
    next_sort = M.next_sort,
    sort_fields = sort_fields,
    SORTS = SORTS,
    display_text = display_text,
    truncate = truncate,
    to_entry = to_entry,
}

return M
