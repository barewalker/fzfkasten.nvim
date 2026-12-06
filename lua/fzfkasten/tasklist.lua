-- The task list as a buffer you work in with Vim keys.
--
-- The picker (`:FzfKastenTasks`) is the right tool for finding one task fast:
-- you type, you press enter, and its ctrl/alt bindings never come up. It is the
-- wrong tool for working down a list, where you want `j`, `k`, `/`, `gg` and
-- everything else you already know -- and cannot have them, because fzf's
-- prompt owns every unmodified key. There is no key scheme that fixes that; the
-- input field is the reason.
--
-- So this renders the same `tasks.collect` into an ordinary scratch buffer,
-- where the only keys defined are the actions themselves. Movement, search and
-- scrolling are Vim's, untouched.
--
-- The buffer is never written and is not the ledger -- the notes still are.
-- Every action goes through the same `tasks.*_at` writers the picker uses, and
-- the buffer is redrawn from disk afterwards. Close it and nothing is lost.

local tasks = require('fzfkasten.tasks')
local config = require('fzfkasten.config')
local buffer = require('fzfkasten.buffer')
local utils = require('fzfkasten.utils')

local M = {}

local NAME = "fzfkasten://tasks"
local ns = vim.api.nvim_create_namespace("fzfkasten-tasklist")

-- The list has no syntax file and no parser -- it is drawn, not parsed -- so
-- what a note's highlighting would have coloured, `decorate` colours by hand.
-- Groups of its own, linked to standard ones by default, so a colorscheme or
-- a `vim.api.nvim_set_hl(0, "FzfkastenTag", ...)` in your config can restyle
-- them without reaching into this file. `default = true` keeps a link the
-- user set first.
local GROUPS = {
    FzfkastenTag = "Special",        -- #todo, #budget: the tags on a task
    -- The priority column. A, B and C get a colour each, so a list ordered by
    -- priority reads as three bands down its left edge before a letter is
    -- read; any other letter falls back to the plain group.
    FzfkastenPriority = "Statement",
    FzfkastenPriorityA = "DiagnosticError",
    FzfkastenPriorityB = "DiagnosticWarn",
    FzfkastenPriorityC = "DiagnosticInfo",
    -- The due column, by how near the day is: gone, today, within the week,
    -- further off. Nearer is louder, so what is running out is what you see.
    FzfkastenOverdue = "Error",
    FzfkastenDueToday = "WarningMsg",
    FzfkastenDue = "Constant",
    FzfkastenDueLater = "Comment",
    FzfkastenMeta = "Comment",       -- ▸, ↳, [1/3], ← context, and the source
    FzfkastenClosed = "Comment",     -- a done or cancelled row, when shown at all
    FzfkastenGroup = "Title",        -- a group's heading, when the list is divided
}

-- Mix `alpha` of colour `over` into colour `under`, both 0xRRGGBB.
local function blend(over, under, alpha)
    local out = 0
    for shift = 16, 0, -8 do
        local a = math.floor(over / 2 ^ shift) % 256
        local b = math.floor(under / 2 ^ shift) % 256
        out = out * 256 + math.floor(a * alpha + b * (1 - alpha) + 0.5)
    end
    return out
end

-- Define the groups: the links above, and the ones that are a background
-- rather than a text colour, which no standard group can be linked to because
-- no colorscheme promises a faint red to put behind a line. Those are mixed
-- from what the scheme does have -- its error and warning colours, thinned
-- into its own background -- so they sit in any scheme without being chosen
-- for one.
--
--   FzfkastenOverdueLine / TodayLine   behind a whole row that is running out
--   FzfkastenOverdueChip / TodayChip   the counts in the heading
--   FzfkastenBar                       behind the heading
--   FzfkastenPriorityBar, ...A/B/C     the block of colour at a row's left edge
--
-- All `default`, so a group the user set is left as they set it. Run again
-- on `ColorScheme`, which clears every group it did not define itself.
local function define_highlights()
    for group, link in pairs(GROUPS) do
        vim.api.nvim_set_hl(0, group, { link = link, default = true })
    end
    local function colour(name, key)
        local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
        return ok and hl[key] or nil
    end
    local dark = vim.o.background ~= "light"
    local bg = colour("Normal", "bg") or (dark and 0x000000 or 0xffffff)
    local fg = colour("Normal", "fg") or (dark and 0xffffff or 0x000000)
    local function set(group, spec)
        spec.default = true
        vim.api.nvim_set_hl(0, group, spec)
    end
    local error, warn = colour("DiagnosticError", "fg"), colour("DiagnosticWarn", "fg")
    if error then
        set("FzfkastenOverdueLine", { bg = blend(error, bg, 0.16) })
        set("FzfkastenOverdueChip", { fg = bg, bg = error, bold = true })
    end
    if warn then
        set("FzfkastenTodayLine", { bg = blend(warn, bg, 0.14) })
        set("FzfkastenTodayChip", { fg = bg, bg = warn, bold = true })
    end
    set("FzfkastenBar", { bg = blend(fg, bg, 0.1) })
    for _, suffix in ipairs({ "", "A", "B", "C" }) do
        local from = colour("FzfkastenPriority" .. suffix, "fg")
        if from then
            set("FzfkastenPriority" .. suffix .. "Bar", { bg = from })
        end
    end
end
define_highlights()
vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("fzfkasten-tasklist-colours", { clear = true }),
    callback = define_highlights,
})

-- The tint behind a row lives in a namespace of its own, because it is redrawn
-- every time the cursor moves (see `tint_rows`) and the rest is not.
local ns_tint = vim.api.nvim_create_namespace("fzfkasten-tasklist-tint")

-- The one list buffer, and what it is currently showing. Reopening reuses it
-- rather than stacking up buffers that all say the same thing.
local buf = nil
local view = nil -- { opts, rows = { [lineno] = task }, origin = winid, win = winid }

-- The preview split under the list. `shown` is the task it is currently
-- displaying ("path:lineno"), so moving the cursor within one row -- or back
-- onto a row that is already up -- doesn't re-read the note.
local preview = { win = nil, buf = nil, shown = nil }

local augroup = vim.api.nvim_create_augroup("fzfkasten-tasklist", { clear = true })

-- Set while `M.open` is putting the list up. Displaying the buffer fires
-- `BufWinEnter`, whose whole job is to catch the list coming back *without*
-- `M.open` -- switched to from the bufferline, say -- so it has to stand aside
-- while `M.open` is doing the same work itself, from stale state.
local opening = false

-- Rows start here: line 1 is the heading, line 2 is blank.
local FIRST_ROW = 3

local function options()
    return (config.options.tasks or {}).list or {}
end

local function keys()
    return options().keys or {}
end

local function preview_options()
    return options().preview or {}
end

-- The keys configured for an action, as a list. A single string is the usual
-- case; a list binds several to the same action, for when two keys both feel
-- right and there is no reason to make you pick. `false`/nil/"" means "leave
-- that key to Vim".
local function keys_for(name)
    local configured = keys()[name]
    if configured == nil or configured == false or configured == "" then
        return {}
    end
    if type(configured) == "table" then
        return configured
    end
    return { configured }
end

-- An action's description, calling it when it has to read the config.
local function describe(action)
    if type(action.desc) == "function" then
        return action.desc()
    end
    return action.desc
end

local function map(lhs, action, target)
    vim.keymap.set("n", lhs, action.fn, {
        buffer = target,
        nowait = true,
        desc = describe(action),
    })
end

local function alive()
    return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

local function preview_alive()
    return preview.win ~= nil and vim.api.nvim_win_is_valid(preview.win)
end

-- The task under the cursor, or nil on the heading, a blank line or the "empty"
-- notice. Every action starts here, so none of them can act on a row that isn't
-- a task.
--
-- Reads the list window rather than the current one: the preview update runs
-- from an autocmd, and the scroll keys run while the preview holds focus.
local function current_task()
    if not alive() or not view then return nil end
    local win = view.win
    if not win or not vim.api.nvim_win_is_valid(win) then
        return nil
    end
    return view.rows[vim.api.nvim_win_get_cursor(win)[1]]
end

-- Draw `lines` into the buffer, which is otherwise kept unmodifiable: this is a
-- view of the notes, and typing into it would edit nothing.
local function set_lines(lines)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
end

-- What the due column says for a date. The day you are reading the list on
-- is the reference, so the two nearest days are named rather than left for
-- you to work out, and the year is dropped while it is this one. The weekday
-- is there because "the 24th" is a number and "Tuesday" is a plan.
local function due_label(due)
    local day, time = due:sub(1, 10), due:sub(12)
    local label
    if day == os.date("%Y-%m-%d") then
        label = "today"
    elseif day == os.date("%Y-%m-%d", utils.days_from(nil, 1)) then
        label = "tomorrow"
    else
        local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
        if y == os.date("%Y") then
            local at = os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
            label = string.format("%s/%s %s", m, d, os.date("%a", at))
        else
            label = day
        end
    end
    return time ~= "" and (label .. " " .. time) or label
end

local DUE_GROUPS = {
    overdue = "FzfkastenOverdue",
    today = "FzfkastenDueToday",
    week = "FzfkastenDue",
    later = "FzfkastenDueLater",
}

-- Inline virtual text, which the colour block at a row's left edge is drawn
-- with, arrived in Neovim 0.10; before that the block is simply not drawn.
local INLINE = vim.fn.has("nvim-0.10") == 1

local function pad(text, width)
    return text .. string.rep(" ", width - vim.fn.strdisplaywidth(text))
end

-- One row: its text, and which stretches of it are which highlight group.
--
-- Priority and due lead the row in columns of their own, each as wide as the
-- widest thing in it (`layout`), so the task text starts at the same place on
-- every row and the eye runs down one edge. A column nobody uses in this view
-- is not drawn at all. The text itself is left as it was written, tags
-- included: a tag is as often a word in the sentence as it is a label.
--
-- Between the columns and the text sits a two-column slot saying what the row
-- is in the outline: `▸`/`▾` for a task whose steps are folded away or shown,
-- `↳` for a step, nothing for a task that is neither.
--
-- The spans are collected as the row is built rather than matched back out of
-- it afterwards, so a `(A)` or a date that is part of somebody's sentence is
-- never mistaken for the column.
local function build_row(entry, layout)
    local task, p = entry.task, entry.parts
    local chunks, spans, col = {}, {}, 0
    local function add(text, group)
        if text == "" then return end
        chunks[#chunks + 1] = text
        if group then
            spans[#spans + 1] = { col, col + #text, group }
        end
        col = col + #text
    end

    if layout.priority then
        add(p.priority or " ", p.priority
            and (GROUPS["FzfkastenPriority" .. p.priority] and ("FzfkastenPriority" .. p.priority)
                or "FzfkastenPriority"))
        add("  ")
    end
    if layout.due > 0 then
        if p.due then
            add(pad(entry.due, layout.due), DUE_GROUPS[tasks.due_bucket(p.due)])
        else
            add(string.rep(" ", layout.due))
        end
        add("  ")
    end

    add(string.rep("  ", p.depth))
    if entry.foldable then
        add(entry.open and "▾ " or "▸ ", "FzfkastenMeta")
    elseif p.nested then
        add("↳ ", "FzfkastenMeta")
    else
        add("  ")
    end
    add(p.mark)

    -- The same pattern the scanner reads tags by, so what counts as a tag here
    -- is what counted as one there. Only in the task's own text: what it hangs
    -- off is coloured as context whole, tags and all.
    local tag = config.options.patterns.tag
    local at = 1
    local from, to = p.text:find(tag, at)
    while from do
        add(p.text:sub(at, from - 1))
        add(p.text:sub(from, to), "FzfkastenTag")
        at = to + 1
        from, to = p.text:find(tag, at)
    end
    add(p.text:sub(at))

    if p.progress then
        add("  ")
        add(p.progress, "FzfkastenMeta")
    end
    if p.context then
        add("  ")
        add("← " .. p.context, "FzfkastenMeta")
    end

    local line = table.concat(chunks)
    -- A closed row is shown for the record, not to be acted on: greyed whole,
    -- so it reads as past at a glance and no tag or date on it draws the eye.
    if task.done or task.cancelled then
        spans = { { 0, #line, "FzfkastenClosed" } }
    end
    return line, spans
end

-- Colour a drawn row, and hang the task's note and line off the right edge as
-- virtual text -- there, but never in the way of reading the task, and never
-- something a yank picks up.
local function decorate(lineno, spans, task)
    if options().source ~= false then
        vim.api.nvim_buf_set_extmark(buf, ns, lineno - 1, 0, {
            virt_text = { { string.format("%s:%d", task.rel, task.lineno), "FzfkastenMeta" } },
            virt_text_pos = "right_align",
        })
    end
    for _, span in ipairs(spans) do
        vim.api.nvim_buf_set_extmark(buf, ns, lineno - 1, span[1], {
            end_col = span[2],
            hl_group = span[3],
        })
    end
    -- A block of the priority's colour down the left edge, so a list ordered
    -- by priority reads as bands before a letter is read. A coloured space
    -- rather than a block character: those are ambiguous-width, and come out
    -- two columns wide in a CJK font. Virtual, so the row's own text -- what
    -- `/` searches and a yank takes -- starts at column 0 as before.
    if INLINE and not (task.done or task.cancelled) then
        local group = task.priority
            and (GROUPS["FzfkastenPriority" .. task.priority]
                and ("FzfkastenPriority" .. task.priority .. "Bar") or "FzfkastenPriorityBar")
        vim.api.nvim_buf_set_extmark(buf, ns, lineno - 1, 0, {
            -- The gap after it carries no group, so a tint or the cursor line
            -- runs through it unbroken.
            virt_text = { group and { " ", group } or { " " }, { " " } },
            virt_text_pos = "inline",
            right_gravity = false,
        })
    end
end

-- Which rows get a background, and which: a task that is overdue or due today
-- is tinted whole, so it is found by looking at the list rather than by
-- reading its date column. Only those two -- a background on every row would
-- be a background on none.
local function tint_of(task)
    if task.done or task.cancelled or not task.due then return nil end
    local bucket = tasks.due_bucket(task.due)
    return bucket == "overdue" and "FzfkastenOverdueLine"
        or bucket == "today" and "FzfkastenTodayLine"
        or nil
end

-- Put the tints on, leaving out the row the cursor is on. A line highlight
-- from an extmark is drawn over `CursorLine` in most colorschemes, so a tinted
-- row would be the one place the cursor could not be seen -- and the cursor
-- is what every key in this buffer acts on.
local function tint_rows()
    if not alive() or not view then return end
    vim.api.nvim_buf_clear_namespace(buf, ns_tint, 0, -1)
    local win = view.win
    local at = win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_cursor(win)[1] or 0
    for lineno, group in pairs(view.tints or {}) do
        if lineno ~= at then
            pcall(vim.api.nvim_buf_set_extmark, buf, ns_tint, lineno - 1, 0, { line_hl_group = group })
        end
    end
end

-- Folding. A task's steps are kept out of the list until asked for: the
-- `[0/7]` on the parent already says they are there, and seven rows of what
-- to pack between two things due this week is seven rows of not seeing the
-- second one.
--
-- Not Vim's folds, which hide lines of a buffer: here a folded step is simply
-- not drawn, so the row map, the cursor arithmetic and `/` all see exactly
-- what is on screen. Keyed by the note and the task's text rather than its
-- line number, which moves every time something above it is ticked off.
local function fold_key(task)
    return task.path .. "\n" .. task.text
end

local function is_open(task)
    local set = view.fold.set[fold_key(task)]
    if set ~= nil then
        return set
    end
    return view.fold.all
end

-- The note's lines, from the buffer when one is loaded and from disk otherwise.
--
-- Preferring the buffer matters: with the note open and edited but unsaved, the
-- file on disk is behind, and a preview showing the old text would be lying
-- about the very line you are about to act on.
local function note_lines(path)
    local bufnr = vim.fn.bufnr(path)
    if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
        return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    end
    local ok, lines = pcall(vim.fn.readfile, path)
    return ok and lines or {}
end

local function close_preview()
    if preview_alive() then
        pcall(vim.api.nvim_win_close, preview.win, true)
    end
    preview.win, preview.shown = nil, nil
end

-- Show the task's note around its line, with the task line marked.
--
-- The window is not focused: this runs as the cursor moves through the list, so
-- everything here goes through `nvim_win_*` on the preview window explicitly.
local function draw_preview(task)
    if not preview_alive() then return end
    if not task then
        -- Between tasks (the heading, the blank line): leave the last note up
        -- rather than flashing an empty window on the way past.
        return
    end
    local key = task.path .. ":" .. task.lineno
    if preview.shown == key then return end
    preview.shown = key

    local lines = note_lines(task.path)
    vim.bo[preview.buf].modifiable = true
    vim.api.nvim_buf_set_lines(preview.buf, 0, -1, false, lines)
    vim.bo[preview.buf].modifiable = false
    vim.bo[preview.buf].modified = false

    local filetype = vim.filetype.match({ filename = task.path }) or "markdown"
    if vim.bo[preview.buf].filetype ~= filetype then
        vim.bo[preview.buf].filetype = filetype
    end

    vim.api.nvim_buf_clear_namespace(preview.buf, ns, 0, -1)
    local lineno = math.min(task.lineno, math.max(#lines, 1))
    if #lines > 0 then
        vim.api.nvim_buf_set_extmark(preview.buf, ns, lineno - 1, 0, {
            line_hl_group = "Visual",
        })
    end
    pcall(vim.api.nvim_win_set_cursor, preview.win, { lineno, 0 })
    -- Centre it, so the lines above the task -- the heading it sits under, the
    -- bullet it hangs off -- are what the window is actually for.
    vim.api.nvim_win_call(preview.win, function() vim.cmd("normal! zz") end)
end

-- Split the preview under the list. `height` is a fraction of the list window
-- when below 1, and a line count otherwise.
local function open_preview()
    if preview_alive() or preview_options().enabled == false then return end
    local list_win = vim.api.nvim_get_current_win()
    local total = vim.api.nvim_win_get_height(list_win)
    local height = preview_options().height or 0.5
    if height < 1 then
        height = math.floor(total * height)
    end
    height = math.max(3, math.min(math.floor(height), total - 3))

    if preview.buf == nil or not vim.api.nvim_buf_is_valid(preview.buf) then
        preview.buf = vim.api.nvim_create_buf(false, true)
        -- A note under another name: coloured as one (tags, due, ids).
        vim.b[preview.buf].fzfkasten_note = true
        vim.bo[preview.buf].buftype = "nofile"
        vim.bo[preview.buf].swapfile = false
        vim.bo[preview.buf].buflisted = false
        vim.bo[preview.buf].modifiable = false
        -- Out of the preview and back to the list. `keys.preview_back` like
        -- everything else, and `false` leaves the keys alone -- `<c-w>p` still
        -- works regardless, the preview being an ordinary window.
        local back = {
            desc = "Back to the task list",
            fn = function()
                if view and view.win and vim.api.nvim_win_is_valid(view.win) then
                    vim.api.nvim_set_current_win(view.win)
                end
            end,
        }
        for _, lhs in ipairs(keys_for("preview_back")) do
            map(lhs, back, preview.buf)
        end
    end

    vim.cmd("belowright split")
    preview.win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(preview.win, preview.buf)
    vim.api.nvim_win_set_height(preview.win, height)
    vim.wo[preview.win][0].number = true
    vim.wo[preview.win][0].wrap = false
    vim.wo[preview.win][0].winfixheight = true
    vim.api.nvim_set_current_win(list_win)
    preview.shown = nil
end

-- Close the preview once the list is no longer on screen anywhere.
--
-- The preview belongs to the list, not to the window it happens to sit under:
-- switch that window to something else -- `<enter>` onto a note, a walk back
-- through the jumplist, `:bnext` -- and a split still showing a note nobody is
-- pointing at is left behind. It is not enough to watch for the buffer being
-- wiped, because leaving it merely hides it.
--
-- Deferred, because `BufWinLeave` fires *before* the buffer leaves and closing
-- a window from inside it is refused. By the time the schedule runs the layout
-- has settled, so "is the list displayed at all?" is a question worth asking --
-- and it answers the case of the list being open in two windows for free.
local function close_preview_unless_shown()
    vim.schedule(function()
        if not alive() or #vim.fn.win_findbuf(buf) == 0 then
            close_preview()
        end
    end)
end

-- Scroll the preview without leaving the list. `command` is a normal-mode
-- scroll command, run in the preview window: `<c-d>`, `<c-f>` and the rest mean
-- there exactly what they mean anywhere in Vim, and only the window they act on
-- is different. All six of Vim's scroll pairs point here, so the rule is one
-- line -- scrolling is the preview, the list moves by cursor -- rather than
-- some keys going one way and some the other.
--
-- With no preview up (`preview.enabled = false`, or `P` pressed) the key falls
-- through to what Vim would have done with it in the list. Swallowing it to
-- report the obvious would take away the scrolling and give nothing back.
local function scroll_preview(command)
    local win = preview_alive() and preview.win or 0
    vim.api.nvim_win_call(win, function()
        vim.cmd.normal({ vim.keycode(command), bang = true })
    end)
end

-- Rebuild the buffer from the notes on disk.
--
-- The cursor is kept on its line number rather than on the task that was under
-- it: complete one and the next moves up into place, so a run of them is one
-- keypress each. That is the picker's `reload` behaviour, and the reason it is
-- worth keeping here.
local function render()
    local collected = tasks.collect(view.opts)
    local label = view.opts.inbox and "Inbox" or "Tasks"
    local order = view.opts.sort or "priority"
    -- The filters and the grouping in force, after the ordering: a list
    -- narrowed to `#budget` that does not say so reads as all there is.
    local flags = tasks.view_flags(view.opts)
    local lines = {
        string.format("%s — %d   ·   %s%s%s", label, #collected, order,
            view.opts.reverse and ", reversed" or "",
            #flags > 0 and ("   ·   " .. table.concat(flags, " · ")) or ""),
        "",
    }

    -- What gets a row, in order: `{ head = label }` for a group's heading,
    -- `{ blank = true }` between groups, and one entry per task that is not
    -- folded away. Gathered before anything is drawn because the columns are
    -- as wide as the widest row that made it.
    local items = {}
    local function gather(list, orphaned_in)
        local function nested(task)
            local orphaned = orphaned_in and orphaned_in[task]
            if orphaned == nil then orphaned = task.orphaned end
            return (task.depth or 0) > 0 and task.parent ~= nil and not orphaned, orphaned
        end
        -- A task is foldable when a step of it has a row to hide, which is
        -- not the same as having steps: they may all be done, or filtered out.
        local foldable = {}
        for _, task in ipairs(list) do
            if nested(task) then
                foldable[task.parent] = true
            end
        end
        for _, task in ipairs(list) do
            local shown, at = true, task
            while shown and nested(at) do
                shown = is_open(at.parent)
                at = at.parent
            end
            if shown then
                local _, orphaned = nested(task)
                local parts = tasks.entry_parts(task, orphaned)
                table.insert(items, {
                    task = task,
                    parts = parts,
                    due = parts.due and due_label(parts.due) or nil,
                    foldable = foldable[task] or false,
                    open = foldable[task] and is_open(task) or false,
                })
            end
        end
    end
    if view.opts.group then
        -- A heading per group, with a blank line between them. The headings
        -- are not rows, so every action passes over them as it does the
        -- list's own heading.
        for i, group in ipairs(tasks.group(collected, view.opts.group)) do
            if i > 1 then
                table.insert(items, { blank = true })
            end
            table.insert(items, { head = string.format("%s  (%d)", group.label, #group.tasks) })
            gather(group.tasks, group.orphaned)
        end
    else
        gather(collected)
    end

    local layout = { priority = false, due = 0 }
    for _, item in ipairs(items) do
        if item.task then
            layout.priority = layout.priority or item.parts.priority ~= nil
            if item.due then
                layout.due = math.max(layout.due, vim.fn.strdisplaywidth(item.due))
            end
        end
    end

    local rows, heads, marks = {}, {}, {}
    for _, item in ipairs(items) do
        if item.blank then
            table.insert(lines, "")
        elseif item.head then
            table.insert(lines, item.head)
            heads[#lines] = true
        else
            local line, spans = build_row(item, layout)
            table.insert(lines, line)
            rows[#lines] = item.task
            marks[#lines] = spans
        end
    end
    if #collected == 0 then
        table.insert(lines, #flags > 0 and "  Nothing in this view."
            or view.opts.inbox and "  Nothing waiting to be triaged."
            or "  No open tasks.")
    end

    local cursor = vim.api.nvim_win_get_cursor(0)[1]
    set_lines(lines)
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_col = #lines[1], hl_group = "Title" })
    -- The heading is a bar across the window, with what is running out counted
    -- on it: how many are overdue and how many are due today is the first
    -- thing the list is opened to find out, and it should not take a scroll.
    -- Virtual text, so the heading's own words stay what they were.
    local counts = { overdue = 0, today = 0, week = 0 }
    for _, task in ipairs(collected) do
        if task.due and not (task.done or task.cancelled) then
            local bucket = tasks.due_bucket(task.due)
            if counts[bucket] then
                counts[bucket] = counts[bucket] + 1
            end
        end
    end
    local chips = {}
    if counts.overdue > 0 then
        vim.list_extend(chips, { { "  ", "FzfkastenBar" },
            { string.format(" overdue %d ", counts.overdue), "FzfkastenOverdueChip" } })
    end
    if counts.today > 0 then
        vim.list_extend(chips, { { "  ", "FzfkastenBar" },
            { string.format(" today %d ", counts.today), "FzfkastenTodayChip" } })
    end
    if counts.week > 0 then
        vim.list_extend(chips, { { string.format("  this week %d", counts.week), { "FzfkastenBar", "FzfkastenMeta" } } })
    end
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, {
        line_hl_group = "FzfkastenBar",
        virt_text = #chips > 0 and chips or nil,
        virt_text_pos = "eol",
    })
    for lineno in pairs(heads) do
        -- A rule runs from a group's heading to the window's edge, so the
        -- groups are separated by something drawn rather than by a blank
        -- line alone. Longer than any window; `nowrap` cuts it.
        vim.api.nvim_buf_set_extmark(buf, ns, lineno - 1, 0, {
            end_col = #lines[lineno],
            hl_group = "FzfkastenGroup",
            virt_text = { { "  " .. string.rep("─", 400), "FzfkastenMeta" } },
            virt_text_pos = "eol",
        })
    end
    local tints = {}
    for lineno, task in pairs(rows) do
        decorate(lineno, marks[lineno], task)
        tints[lineno] = tint_of(task)
    end
    view.rows = rows
    view.tints = tints
    view.rows_foldable = {}
    for _, item in ipairs(items) do
        if item.foldable then
            view.rows_foldable[item.task] = true
        end
    end

    -- Clamp, so finishing the last task doesn't leave the cursor past the end.
    vim.api.nvim_win_set_cursor(0, { math.max(FIRST_ROW, math.min(cursor, #lines)), 0 })

    tint_rows()

    -- The row under the cursor is a different task now, even when the cursor
    -- did not move, so the preview is redrawn unconditionally.
    preview.shown = nil
    draw_preview(current_task())
end

--- Redraw the list from the notes, in every window showing it.
---
--- Called by every writer in `tasks` (see its `changed`), so the list keeps up
--- with the notes whoever wrote them: its own keys, the picker, or
--- `:FzfKastenTaskAdd` typed in the note you were writing. A view that lags the
--- ledger is worse than no view -- you capture a task and the list you captured
--- it for still says it isn't there.
---
--- Each window is drawn from inside itself, so `render`'s cursor reads and
--- writes belong to the list rather than to wherever the write came from -- a
--- note in the window beside it, the preview underneath, fzf's own window.
---
--- Off screen this does nothing, and deliberately: an action can send you into
--- a note (`<CR>`), redrawing then would move a cursor that is no longer ours,
--- and the list re-scans on `BufWinEnter` anyway when you come back to it.
function M.refresh()
    if not alive() or not view then return end
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_call(win, render)
        end
    end
end

local refresh = M.refresh

-- Change what the list is showing and draw it again.
local function reshape(changed)
    view.opts = vim.tbl_extend("force", view.opts, changed)
    render()
end

-- Open the note this row came from. In a split the note replaces what you were
-- reading, not the list -- keeping both on screen is the reason you asked for a
-- split. Taking the whole window means the list steps aside, and `<C-o>` brings
-- it back.
local function open_task()
    local task = current_task()
    if not task then return end
    if view.origin and vim.api.nvim_win_is_valid(view.origin)
        and view.origin ~= vim.api.nvim_get_current_win() then
        vim.api.nvim_set_current_win(view.origin)
    end
    buffer.edit(task.path)
    local last = vim.api.nvim_buf_line_count(0)
    vim.api.nvim_win_set_cursor(0, { math.min(task.lineno, last), 0 })
end

-- Wrap an action that rewrites a note. `fn` gets the task under the cursor and
-- is not called when there isn't one.
--
-- The redraw is not here: the `tasks` writers announce their own writes, so a
-- second one from this side would only re-read every note to draw what is
-- already on screen.
local function on_task(fn)
    return function()
        local task = current_task()
        if not task then return end
        fn(task)
    end
end

-- What each key does, and how it reads.
--
-- `desc` is what which-key and `:map` show, so it is written for whoever is
-- looking at the popup wondering what the key does -- not the internal name of
-- the action. "close" is a field name; "Close the task list" is an answer.
-- A function is called at mapping time, for a description that has to read
-- something out of the config.
local ACTIONS = {
    open = {
        desc = "Open the note here",
        fn = open_task,
    },
    done = {
        desc = "Tick this task off",
        fn = on_task(function(task) tasks.toggle_at(task.path, task.lineno) end),
    },
    cancel = {
        desc = "Drop this task (keeps the line)",
        fn = on_task(function(task) tasks.cancel_at(task.path, task.lineno) end),
    },
    tag = {
        desc = function()
            local tag = config.options.tasks.require_tag
            return tag and ("Make this mine (#" .. tag .. ")") or "Tag as a task"
        end,
        fn = on_task(function(task) tasks.tag_at(task.path, task.lineno) end),
    },
    move = {
        desc = "Move this task to the capture note",
        fn = on_task(function(task) tasks.move_at(task.path, task.lineno) end),
    },
    due = {
        desc = "Set the due date (empty clears it)",
        -- Deferred for the same reason as `add`: it steps out to an input.
        -- The row is looked up before asking, so the date lands on the task
        -- the key was pressed on even if the list is redrawn meanwhile.
        fn = on_task(function(task)
            vim.schedule(function()
                vim.ui.input({ prompt = "Due: ", default = task.due or "" }, function(date)
                    if date == nil then return end
                    tasks.due_at(task.path, task.lineno, vim.trim(date))
                end)
            end)
        end),
    },
    undo = {
        desc = "Put back the last line changed",
        fn = tasks.undo,
    },
    add = {
        desc = "Capture a new task",
        -- The capture steps out to a real input, which cannot run while this
        -- buffer's mapping is still on the stack in some setups, so defer it.
        -- The redraw comes from the capture itself, wherever it was started.
        fn = function()
            vim.schedule(function()
                tasks.capture()
            end)
        end,
    },
    sort = {
        desc = "Order by priority / due / added",
        fn = function() reshape({ sort = tasks.next_sort(view.opts.sort) }) end,
    },
    reverse = {
        desc = "Reverse the order",
        fn = function() reshape({ reverse = not view.opts.reverse }) end,
    },
    inbox = {
        desc = "Switch between tasks and inbox",
        fn = function()
            if not config.options.tasks.require_tag then
                vim.notify(
                    "[Fzfkasten] The inbox needs tasks.require_tag set; without it "
                    .. "every checkbox is already a task.",
                    vim.log.levels.WARN
                )
                return
            end
            reshape({ inbox = not view.opts.inbox })
        end,
    },
    filter_tag = {
        desc = "Show only one tag's tasks",
        -- The chooser is an fzf window, and it hands the tag back once it has
        -- closed -- by then the cursor may be anywhere, so the redraw goes
        -- through `refresh`, which draws inside the list's own windows.
        fn = function()
            tasks.choose_tag(view.opts, function(tag)
                if not view then return end
                view.opts.tag = tag or false
                refresh()
            end)
        end,
    },
    filter_due = {
        desc = "Filter by due: overdue / today / week / none / all",
        fn = function() reshape({ due = tasks.next_due_filter(view.opts.due) or false }) end,
    },
    closed = {
        desc = "Show open / also closed / only closed",
        fn = function() reshape({ state = tasks.next_state(view.opts.state) }) end,
    },
    group = {
        desc = "Group by note / tag / due / not at all",
        fn = function() reshape({ group = tasks.next_group(view.opts.group) or false }) end,
    },
    fold = {
        desc = "Show or hide this task's steps",
        -- On a step, the fold is its parent's: folding takes you up to the
        -- row that is left, the way `zc` does inside a fold.
        fn = on_task(function(task)
            local target = task
            if not view.rows_foldable[task] then
                target = task.parent
                if not target or not view.rows_foldable[target] then return end
            end
            view.fold.set[fold_key(target)] = not is_open(target)
            render()
            for lineno, row in pairs(view.rows) do
                if row == target or (row.path == target.path and row.lineno == target.lineno) then
                    vim.api.nvim_win_set_cursor(0, { lineno, 0 })
                    break
                end
            end
            preview.shown = nil
            draw_preview(current_task())
        end),
    },
    fold_all = {
        desc = "Show or hide every task's steps",
        fn = function()
            view.fold = { all = not view.fold.all, set = {} }
            render()
        end,
    },
    refresh = {
        desc = "Re-scan the notes",
        fn = refresh,
    },
    close = {
        desc = "Close the task list",
        fn = function()
            close_preview()
            -- `:bdelete` rather than closing the window: in a split that leaves
            -- the split you were reading in, and taking the whole window it puts
            -- back whatever was there before.
            pcall(vim.cmd, "bdelete " .. buf)
        end,
    },

    preview = {
        desc = "Go into the preview",
        -- Every Vim key works in there because it is an ordinary window: `j`,
        -- `gg`, `/`, `<c-d>`. `preview_back` (or `<c-w>p`) comes out again.
        fn = function()
            if not preview_alive() then
                open_preview()
                draw_preview(current_task())
            end
            if preview_alive() then
                vim.api.nvim_set_current_win(preview.win)
            end
        end,
    },
    preview_toggle = {
        desc = "Show or hide the preview",
        fn = function()
            if preview_alive() then
                close_preview()
            else
                open_preview()
                preview.shown = nil
                draw_preview(current_task())
            end
        end,
    },
    -- Vim's three scroll pairs, all pointed at the preview. `<c-d>`/`<c-u>` is
    -- the one hands actually reach for, so leaving it on the list -- which is a
    -- dozen rows you move through with `j` -- spent it on the wrong window.
    preview_half_page_down = {
        desc = "Preview: half page down",
        fn = function() scroll_preview("<C-d>") end,
    },
    preview_half_page_up = {
        desc = "Preview: half page up",
        fn = function() scroll_preview("<C-u>") end,
    },
    preview_page_down = {
        desc = "Preview: page down",
        fn = function() scroll_preview("<C-f>") end,
    },
    preview_page_up = {
        desc = "Preview: page up",
        fn = function() scroll_preview("<C-b>") end,
    },
    preview_down = {
        desc = "Preview: one line down",
        fn = function() scroll_preview("<C-e>") end,
    },
    preview_up = {
        desc = "Preview: one line up",
        fn = function() scroll_preview("<C-y>") end,
    },
}

-- Where the list opens. Everything but "full" leaves the window you were in, so
-- `<CR>` has somewhere to put the note.
local function open_window(where)
    if where == "split" then
        vim.cmd("split")
    elseif where == "vsplit" then
        vim.cmd("vsplit")
    elseif where == "tab" then
        vim.cmd("tabnew")
    end
end

-- The window in this tab already showing the list, if there is one.
local function window_showing()
    if not alive() then return nil end
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.api.nvim_win_get_buf(win) == buf then
            return win
        end
    end
    return nil
end

-- Where `<enter>` should put a note: the window you came from -- unless you came
-- from the list itself, in which case the one it already had, or coming back to
-- the list and pressing `<enter>` would open the note straight over it. Under
-- `open = "full"` the list *is* its own origin, and `open_task` edits in place.
local function resolve_origin(from, list_win)
    if from ~= list_win then
        return from
    end
    local previous = view and view.origin
    if previous and previous ~= list_win and vim.api.nvim_win_is_valid(previous) then
        return previous
    end
    return from
end

local function create_buffer()
    local created = vim.api.nvim_create_buf(false, true)
    pcall(vim.api.nvim_buf_set_name, created, NAME)
    vim.bo[created].buftype = "nofile"
    vim.bo[created].swapfile = false
    -- Listed, so it sits in the buffer list like any file you have open and
    -- your bufferline shows it as a tab. That is what makes the list something
    -- you switch back to rather than something you have to summon: a keystroke
    -- to reopen it is a keystroke too many for a view you keep glancing at.
    vim.bo[created].buflisted = options().listed ~= false
    vim.bo[created].modifiable = false
    vim.bo[created].filetype = "fzfkasten-tasks"
    return created
end

local function apply_keys()
    for name, action in pairs(ACTIONS) do
        for _, lhs in ipairs(keys_for(name)) do
            map(lhs, action, buf)
        end
    end
end

--- Open the task list buffer.
---
--- Reuses the one buffer if it is already around, so this doubles as "bring the
--- list back" -- including after `<CR>` sent you into a note.
--- @param opts table|nil forwarded to `tasks.collect`; `{ inbox = true }` opens
---   the triage list, `sort`/`reverse` pick the ordering to start from.
function M.open(opts)
    opts = opts or {}
    opening = true
    local ok, err = pcall(M._open, opts)
    opening = false
    if not ok then error(err, 0) end
end

function M._open(opts)
    local origin = vim.api.nvim_get_current_win()

    -- Already on screen: focus it. Reopening is how you come back to the list,
    -- and coming back to something you are already looking at should not split
    -- the screen a second time onto the same buffer.
    local shown = window_showing()
    if shown then
        origin = resolve_origin(origin, shown)
        vim.api.nvim_set_current_win(shown)
    else
        open_window(options().open or "full")
        if not alive() then
            buf = create_buffer()
        end
        vim.api.nvim_win_set_buf(0, buf)
    end

    -- Keep the ordering you were last looking at when reopening, unless this
    -- call asks for something specific: reopening the list should hand it back
    -- as you left it.
    local previous = view and view.opts or {}
    view = {
        opts = vim.tbl_extend("force", previous, opts),
        -- Which tasks have their steps showing: `all` is the rule, `set` the
        -- exceptions to it. Kept across a reopen like the ordering is.
        fold = view and view.fold or { all = options().fold == false, set = {} },
        rows = {},
        rows_foldable = {},
        -- In a full-window list the window we are in *is* the origin, and
        -- `open_task` notices they are the same and edits in place.
        origin = origin,
        win = vim.api.nvim_get_current_win(),
    }

    -- Reading a list, not writing one: the cursor sits on rows, and a stray
    -- keystroke should do nothing rather than something.
    vim.wo[0].wrap = false
    vim.wo[0].cursorline = true
    vim.wo[0].number = false
    vim.wo[0].relativenumber = false
    vim.wo[0].signcolumn = "no"

    apply_keys()

    -- The preview follows the cursor, and goes away with the list: a split left
    -- behind showing a note you are no longer looking at is worse than no
    -- preview at all.
    vim.api.nvim_clear_autocmds({ group = augroup })
    vim.api.nvim_create_autocmd("CursorMoved", {
        group = augroup,
        buffer = buf,
        callback = function()
            tint_rows()
            draw_preview(current_task())
        end,
    })
    vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
        group = augroup,
        buffer = buf,
        callback = close_preview,
    })
    -- The list leaving its window, by whatever route.
    vim.api.nvim_create_autocmd("BufWinLeave", {
        group = augroup,
        buffer = buf,
        callback = close_preview_unless_shown,
    })
    -- ...and coming back, by a route that isn't `M.open`: switched to from the
    -- bufferline, `:b`, `<c-^>`. The list is a listed buffer, so this is the
    -- ordinary way back to it and has to leave it as usable as `M.open` does --
    -- adopt whichever window it landed in, put the preview back, and re-scan,
    -- because what you come back to should be the notes as they are now.
    vim.api.nvim_create_autocmd("BufWinEnter", {
        group = augroup,
        buffer = buf,
        callback = function()
            if opening or not view then return end
            view.win = vim.api.nvim_get_current_win()
            if not (view.origin and vim.api.nvim_win_is_valid(view.origin)) then
                view.origin = view.win
            end
            open_preview()
            render()
        end,
    })
    -- ...and the window itself being closed, which `BufWinLeave` does not cover
    -- when it is the preview that goes: this then finds the list still up and
    -- leaves it alone, which is the point of asking rather than just closing.
    vim.api.nvim_create_autocmd("WinClosed", {
        group = augroup,
        callback = close_preview_unless_shown,
    })

    open_preview()
    render()
end

--- Open the list showing the checkboxes `require_tag` leaves out.
function M.inbox()
    M.open({ inbox = true })
end

--- True when the list -- or the preview belonging to it -- is the buffer you
--- are in. `:FzfKastenTaskDue` asks before it edits, so that the same key does
--- the same thing from a row as it does from the note: the list is a view, and
--- writing into it would edit nothing.
function M.is_current()
    if not alive() then return false end
    local cur = vim.api.nvim_get_current_buf()
    return cur == buf or (preview.buf ~= nil and cur == preview.buf)
end

--- Set, replace or clear the due date on the task under the cursor, writing the
--- note the row came from. Takes the same date forms as `:FzfKastenTaskDue`,
--- and is put back by `undo` (`u`), not by Vim's.
--- @param date string|nil the new due date, or nil/"" to clear
function M.set_due(date)
    local task = current_task()
    if not task then
        vim.notify("[Fzfkasten] No task on this line.", vim.log.levels.WARN)
        return
    end
    tasks.due_at(task.path, task.lineno, date)
end

-- Test hooks (see tests/tasklist_spec.lua). `reset` forgets the buffer and what
-- it was showing, so one case's ordering can't leak into the next -- the
-- remembered `opts` that makes reopening feel right is what makes a suite
-- order-dependent without this.
M._test = {
    reset = function()
        close_preview()
        if preview.buf and vim.api.nvim_buf_is_valid(preview.buf) then
            pcall(vim.api.nvim_buf_delete, preview.buf, { force = true })
        end
        preview.buf = nil
        if alive() then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end
        buf, view = nil, nil
    end,
    rows = function() return view and view.rows or {} end,
    bufnr = function() return buf end,
    preview = function() return preview end,
}

return M
