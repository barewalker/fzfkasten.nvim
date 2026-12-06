-- What points at the note you are in, shown under its last line.
--
-- The backlink picker answers "what links here" when asked. This answers it
-- without being asked: every note carries, below its last line, the lines in
-- other notes that link to it, each with the list items it sits under and the
-- ones nested under it -- a line pulled out of an outline means little on its
-- own. Below those, the lines that name the note without linking to it, which
-- are where a link is missing.
--
-- Drawn as virtual lines, so nothing is written into the note: git, the task
-- scan and anything else reading the file see only what you wrote. A virtual
-- line cannot hold the cursor, so the same rows also exist as a real buffer,
-- opened under the note when you go down into them. Both are worked with the
-- fold keys:
--
--   zj   below the last fold of a note, goes down into the references
--   zk   at the top of the references, comes back up into the note
--   za zo zc zR zM   inside, fold as anywhere else: each section and each
--        note referring is a fold
--   zM zR in the note close and open the references along with its own folds
--
-- What is folded inside is what is drawn under the note when you come back up:
-- the two are one view, one of which happens to hold a cursor.
--
-- One `rg` per note shown, off the main loop. The collection is read nowhere
-- else: on the machine where a syscall costs a hundred times what it does here,
-- a walk of the tree per note opened would be seconds.
local config = require('fzfkasten.config')
local utils = require('fzfkasten.utils')

local M = {}

local uv = vim.uv or vim.loop
local ns = vim.api.nvim_create_namespace("fzfkasten-references")
local ns_view = vim.api.nvim_create_namespace("fzfkasten-references-view")
local BAR = "▎ "

local function define_groups()
    local set = function(name, link)
        vim.api.nvim_set_hl(0, name, { link = link, default = true })
    end
    set("FzfkastenRefSection", "Title")
    set("FzfkastenRefNote", "Directory")
    set("FzfkastenRefBorder", "Comment")
    set("FzfkastenRefContext", "Comment")
    set("FzfkastenRefText", "Normal")
    set("FzfkastenRefMention", "Search")
end

local function options()
    return config.options.references or {}
end

local function labels()
    return vim.tbl_extend("force", {
        notes = "Notes tagged",
        linked = "Linked references",
        unlinked = "Unlinked mentions",
    }, options().labels or {})
end

-- ---------------------------------------------------------------------------
-- Reading a line

local function is_list_item(line)
    return line:match("^%s*[-*+]%s") ~= nil or line:match("^%s*%d+[.)]%s") ~= nil
end

local function indent_of(line)
    return vim.fn.strdisplaywidth((line:gsub("\t", "    ")):match("^%s*"))
end

local function is_heading(line)
    return line:match("^#+%s") ~= nil
end

--- Whether `line` links to the note called `name`. The same reading of a link
--- the backlink picker, following and renaming use: `[[name]]`,
--- `[[name|alias]]`, `[[name#anchor]]`, `[[dir/name]]` and `[[name.md]]` all
--- count, and `[[name-old]]` does not.
--- @param line string
--- @param name string
--- @return boolean
function M.links_to(line, name)
    for inner in line:gmatch(config.options.patterns.link) do
        if utils.split_link(inner) == name then
            return true
        end
    end
    return false
end

-- Where the links of a line are, as { first, last } byte positions.
local function link_spans(line)
    local spans = {}
    for s, _, e in line:gmatch("()" .. config.options.patterns.link .. "()") do
        spans[#spans + 1] = { s, e - 1 }
    end
    return spans
end

local function is_word_byte(c)
    return c ~= "" and c:match("[%w_]") ~= nil
end

--- Where `line` names `name` without linking to it, as { first, last } byte
--- positions. Case is ignored (in ASCII: `atlas` names `Atlas`). A name that
--- begins or ends with a letter or digit has to stand as a word at that end,
--- so `B12` is not found in `B120`; Japanese has no spaces to stand between,
--- so a name in it is found wherever it is written. Text inside any `[[...]]`
--- is passed over -- `[[Atlas-old]]` is a link to something else, not a mention
--- -- and so is a #tag: `#atlas` files the line under a topic, and linking the
--- name in it would turn the tag into `#[[Atlas|atlas]]`.
--- @param line string
--- @param name string
--- @return table[]
function M.mentions(line, name)
    local out = {}
    if name == "" then
        return out
    end
    local lower, needle = line:lower(), name:lower()
    local spans = link_spans(line)
    for _, t in ipairs(require('fzfkasten.topics').tags_in(line)) do
        spans[#spans + 1] = { t.s, t.e }
    end
    local word_start = is_word_byte(name:sub(1, 1))
    local word_end = is_word_byte(name:sub(-1))
    local init = 1
    while true do
        local s, e = lower:find(needle, init, true)
        if not s then
            return out
        end
        local ok = not (word_start and is_word_byte(line:sub(s - 1, s - 1)))
            and not (word_end and is_word_byte(line:sub(e + 1, e + 1)))
        if ok then
            for _, span in ipairs(spans) do
                if s <= span[2] and e >= span[1] then
                    ok = false
                    break
                end
            end
        end
        if ok then
            out[#out + 1] = { s, e }
        end
        init = e + 1
    end
end

--- The lines that give the line at `lnum` its sense: the heading it is under
--- and the list items it is nested under (outermost first), and the last line
--- of what is nested under it. The walk up through list items stops at a
--- heading; that heading is the one taken.
--- `max` caps how many nested lines come along; 0 for all.
--- @param lines string[]
--- @param lnum integer
--- @param max integer|nil
--- @return integer[] parents, integer last
function M.context(lines, lnum, max)
    local line = lines[lnum]
    local parents = {}
    local want = indent_of(line)
    if want > 0 then
        for j = lnum - 1, 1, -1 do
            local l = lines[j]
            if is_heading(l) then
                break
            end
            if not l:match("^%s*$") then
                local i = indent_of(l)
                if i < want then
                    if not is_list_item(l) then
                        break
                    end
                    table.insert(parents, 1, j)
                    want = i
                    if i == 0 then
                        break
                    end
                end
            end
        end
    end
    -- The heading the line is under, over its list items: a link written
    -- straight under "# Project Atlas" says little until you see that.
    if not is_heading(line) then
        for j = (parents[1] or lnum) - 1, 1, -1 do
            if is_heading(lines[j]) then
                table.insert(parents, 1, j)
                break
            end
        end
    end

    local last = lnum
    if is_list_item(line) then
        local base = indent_of(line)
        for j = lnum + 1, #lines do
            local l = lines[j]
            if l:match("^%s*$") then
                -- Blank: part of the item only if something deeper follows.
            elseif indent_of(l) > base then
                last = j
            else
                break
            end
        end
    end
    max = tonumber(max) or 8
    if max > 0 and last - lnum > max then
        last = lnum + max
    end
    return parents, last
end

-- ---------------------------------------------------------------------------
-- The model: what refers to a note, as rows

-- When a note is from, for ordering: newest first, as a journal reads. Read
-- off the name (2026-11-18 ..., 2026-W47) and never off mtime, which a git
-- checkout rewrites.
local function note_day(rel)
    local base = rel:match("[^/]+$") or rel
    local y, m, d = base:match("(%d%d%d%d)%-(%d%d)%-(%d%d)")
    if y then
        return y .. "-" .. m .. "-" .. d
    end
    local wy, w = base:match("(%d%d%d%d)%-W(%d%d)")
    if wy then
        -- The Sunday the ISO week ends on: 4 January is always in week 1.
        local jan4 = os.time({ year = tonumber(wy), month = 1, day = 4, hour = 12 })
        local wday = (tonumber(os.date("%w", jan4)) + 6) % 7 -- Monday = 0
        return os.date("%Y-%m-%d", jan4 + ((tonumber(w) - 1) * 7 - wday + 6) * 86400)
    end
    return nil
end

local function by_date(a, b)
    local da, db = note_day(a.rel), note_day(b.rel)
    if da and db and da ~= db then
        return da > db
    elseif da and not db then
        return true
    elseif db and not da then
        return false
    end
    return a.rel < b.rel
end

local function shown_text(line)
    return (utils.strip_block_id(line):gsub("\t", "    "):gsub("%s+$", ""))
end

-- The colours of a run of lines, parsed as markdown the way an embed is.
local function colours(texts)
    if options().highlight == false then
        return {}
    end
    local ok, marks = pcall(function() return require('fzfkasten.embed').highlight(texts) end)
    marks = ok and marks or {}
    if (config.options.note_buffer or {}).highlight_tags ~= false then
        local tag = require('fzfkasten.tag_highlight')
        for i, text in ipairs(texts) do
            local ranges = tag.ranges(text, config.options.patterns.tag)
            if #ranges > 0 then
                marks[i] = vim.deepcopy(marks[i] or {})
                for _, r in ipairs(ranges) do
                    for col = r[1] + 1, r[2] do
                        marks[i][col] = "FzfkastenNoteTag"
                    end
                end
            end
        end
    end
    return marks
end

--- Whether `line` carries `name` as a #tag (any case).
function M.tags(line, name)
    local key = name:lower()
    for _, t in ipairs(require('fzfkasten.topics').tags_in(line)) do
        if t.name:lower() == key then
            return true
        end
    end
    return false
end

--- Whether line `lnum` of `lines` tags the whole note `name`, rather than
--- the line: a line of tags and nothing else (a "# Tag" section at the end
--- of a note), or the `tags:` of its frontmatter (`tags: [a, b]`, `tags: a`,
--- or a list under it).
---
--- In a note named by a date (a daily, a weekly) a line of tags is the day's
--- line, not the note's tags, unless it is under a heading "Tag" or "Tags":
--- such a note is about many things, and taking `#Atlas` written alone on a
--- line for the whole day would hide the lines under it behind the note's
--- first line.
--- @param rel string|nil the note's path, to tell a dated note
function M.note_tag(lines, lnum, name, rel)
    local line = lines[lnum] or ""
    local key = name:lower()
    local tags = require('fzfkasten.topics').tags_in(line)
    local dated = rel and note_day(rel) ~= nil and (utils.note_name(rel) or ""):match("^%d%d%d%d%-[%dW][%d%-]*$")
    if dated and #tags > 0 then
        local heading
        for j = lnum - 1, 1, -1 do
            heading = lines[j]:match("^#+%s+(.-)%s*$")
            if heading then break end
        end
        if not (heading and (heading:lower() == "tag" or heading:lower() == "tags" or heading == "タグ")) then
            tags = {}
        end
    end
    if #tags > 0 then
        local rest, has = line, false
        for i = #tags, 1, -1 do
            local t = tags[i]
            has = has or t.name:lower() == key
            rest = rest:sub(1, t.s - 1) .. rest:sub(t.e + 1)
        end
        if has and rest:match("^[%s,;・]*$") then
            return true
        end
    end
    -- Frontmatter: between a first line of --- and the next ---.
    if lines[1] ~= "---" or lnum == 1 then
        return false
    end
    for j = 2, lnum - 1 do
        if lines[j] == "---" then
            return false
        end
    end
    local function names_in(text)
        for word in text:gmatch("[^%s,%[%]\"']+") do
            if word:gsub("^#", ""):lower() == key then
                return true
            end
        end
        return false
    end
    local value = line:match("^tags%s*:(.*)$")
    if value then
        return names_in(value)
    end
    local item = line:match("^%s*%-%s+(.*)$")
    if item then
        for j = lnum - 1, 2, -1 do
            local l = lines[j]
            if l:match("^tags%s*:%s*$") then
                return names_in(item)
            elseif not l:match("^%s*%-") then
                return false
            end
        end
    end
    return false
end

-- The first lines of what a note says, for showing it as an entry: past its
-- frontmatter, headings, lines of tags alone and empty list items.
local function opening(lines, count)
    local out, start = {}, 1
    if lines[1] == "---" then
        for j = 2, #lines do
            if lines[j] == "---" then start = j + 1; break end
        end
    end
    for j = start, #lines do
        local l = lines[j]
        local tags = require('fzfkasten.topics').tags_in(l)
        local bare = l
        for i = #tags, 1, -1 do bare = bare:sub(1, tags[i].s - 1) .. bare:sub(tags[i].e + 1) end
        if not l:match("^%s*$") and not l:match("^#+%s") and not l:match("^%s*[-*+]%s*$")
            and not bare:match("^[%s,;]*$") then
            out[#out + 1] = j
            if #out >= count then break end
        end
    end
    return out
end

--- Rows for `name`, from the lines of the collection that hold it.
--- @param name string the note's name
--- @param self_rel string|nil the note's own path under home, left out
--- @param hits table[] { rel, lnum, text }, as rg found them
--- @param read fun(rel: string): string[]|nil the lines of a note
--- @return table model { name, linked, unlinked, rows }
function M.build(name, self_rel, hits, read)
    local o = options()
    local min = tonumber(o.unlinked_min_length) or 3
    -- A note named by a date alone (a daily, a weekly) is not looked for as
    -- a mention: its name is written all over the collection as due dates and
    -- completion stamps, none of which mean the day's note.
    local is_date = name:match("^%d%d%d%d%-%d%d%-%d%d$") or name:match("^%d%d%d%d%-W%d%d$")
    local unlinked_on = o.unlinked ~= false and vim.fn.strchars(name) >= min
        and not (is_date and o.unlinked_dates ~= true)
    local linked, unlinked, notes = {}, {}, {}
    local n_linked, n_unlinked, n_notes = 0, 0, 0
    local lines_of = {}
    local function lines(rel)
        if lines_of[rel] == nil then lines_of[rel] = read(rel) or false end
        return lines_of[rel] or {}
    end
    -- All of them are kept, for the note read whole; `max_unlinked` is how
    -- many are drawn under the note. This is only a guard against a name
    -- found everywhere.
    local cap = math.max(tonumber(o.max_unlinked) or 200, 5000)

    for _, hit in ipairs(hits) do
        if hit.rel ~= self_rel then
            local tagged = M.tags(hit.text, name)
            -- Only a tag, or what could be frontmatter, needs the note read to
            -- tell whether it tags the whole note.
            local maybe = tagged or hit.text:match("^tags%s*:") or hit.text:match("^%s*%-%s")
            local whole = maybe and M.note_tag(lines(hit.rel), hit.lnum, name, hit.rel)
            if whole then
                -- Listed once, however many lines tag it.
                if not notes[hit.rel] then
                    notes[hit.rel] = true
                    n_notes = n_notes + 1
                end
            elseif tagged or M.links_to(hit.text, name) then
                linked[hit.rel] = linked[hit.rel] or {}
                table.insert(linked[hit.rel], hit.lnum)
                n_linked = n_linked + 1
            elseif unlinked_on and n_unlinked < cap and #M.mentions(hit.text, name) > 0 then
                unlinked[hit.rel] = unlinked[hit.rel] or {}
                table.insert(unlinked[hit.rel], { lnum = hit.lnum, text = hit.text })
                n_unlinked = n_unlinked + 1
            end
        end
    end

    local rows = {}
    local function add(row)
        rows[#rows + 1] = row
    end
    local L = labels()

    -- Notes tagged as a whole: each note by name, with its opening lines.
    local tagged_notes = {}
    for rel in pairs(notes) do
        tagged_notes[#tagged_notes + 1] = { rel = rel }
    end
    table.sort(tagged_notes, by_date)
    if n_notes > 0 then
        add({ kind = "section", key = "notes", text = ("%s (%d)"):format(L.notes, n_notes) })
    end
    for _, g in ipairs(tagged_notes) do
        local body = lines(g.rel)
        local first = opening(body, 2)
        add({ kind = "group", key = "notes\0" .. g.rel, rel = g.rel, lnum = first[1] or 1,
            text = utils.note_name(g.rel) or g.rel })
        local texts = {}
        for i, lnum in ipairs(first) do texts[i] = shown_text(body[lnum]) end
        local marks = colours(texts)
        for i, lnum in ipairs(first) do
            add({ kind = "line", role = "child", rel = g.rel, lnum = lnum, text = texts[i], marks = marks[i] or {} })
        end
    end

    -- Linked: each line with what it is nested under and what is nested
    -- under it, lines shared between two hits shown once.
    local groups = {}
    for rel, lnums in pairs(linked) do
        groups[#groups + 1] = { rel = rel, lnums = lnums }
    end
    table.sort(groups, by_date)
    if n_linked > 0 then
        add({ kind = "section", key = "linked", text = ("%s (%d)"):format(L.linked, n_linked) })
    end
    for _, g in ipairs(groups) do
        local lines = lines(g.rel)
        table.sort(g.lnums)
        add({ kind = "group", key = "linked\0" .. g.rel, rel = g.rel, lnum = g.lnums[1],
            text = utils.note_name(g.rel) or g.rel })
        local shown = {}
        for _, lnum in ipairs(g.lnums) do
            if lines[lnum] and not shown[lnum] then
                local parents, last = M.context(lines, lnum, o.context_lines)
                local block = {}
                for _, p in ipairs(parents) do
                    if not shown[p] then
                        block[#block + 1] = { lnum = p, role = "parent" }
                    end
                end
                for j = lnum, last do
                    if not shown[j] then
                        block[#block + 1] = { lnum = j, role = j == lnum and "hit" or "child" }
                    end
                end
                local texts = {}
                for i, b in ipairs(block) do
                    shown[b.lnum] = true
                    texts[i] = shown_text(lines[b.lnum])
                end
                local marks = colours(texts)
                for i, b in ipairs(block) do
                    add({ kind = "line", role = b.role, rel = g.rel, lnum = b.lnum,
                        text = texts[i], marks = marks[i] or {} })
                end
            end
        end
    end

    -- Unlinked: the line alone, the name marked where it stands.
    groups = {}
    for rel, items in pairs(unlinked) do
        groups[#groups + 1] = { rel = rel, items = items }
    end
    table.sort(groups, by_date)
    if n_unlinked > 0 then
        add({ kind = "section", key = "unlinked", text = ("%s (%d)"):format(L.unlinked, n_unlinked) })
    end
    for _, g in ipairs(groups) do
        table.sort(g.items, function(a, b) return a.lnum < b.lnum end)
        add({ kind = "group", key = "unlinked\0" .. g.rel, rel = g.rel, lnum = g.items[1].lnum,
            text = utils.note_name(g.rel) or g.rel })
        for _, item in ipairs(g.items) do
            local text = shown_text(item.text)
            local marks = colours({ text })[1] or {}
            marks = vim.deepcopy(marks)
            for _, m in ipairs(M.mentions(text, name)) do
                for col = m[1], m[2] do
                    marks[col] = "FzfkastenRefMention"
                end
            end
            add({ kind = "line", role = "mention", rel = g.rel, lnum = item.lnum,
                text = text, raw = item.text, marks = marks })
        end
    end

    return { name = name, notes = n_notes, linked = n_linked, unlinked = n_unlinked, rows = rows }
end

-- ---------------------------------------------------------------------------
-- Folded or not: one answer for the virtual lines and the buffer

-- Sections are folded alike in every note: close the unlinked mentions once
-- and they stay closed. A note's own groups are remembered per note. Held for
-- the session only.
local state = { sections = { notes = false, linked = false, unlinked = true }, groups = {} }

local function collapsed(name, row)
    if row.kind == "section" then
        return state.sections[row.key] == true
    end
    return ((state.groups[name] or {})[row.key]) == true
end

local function set_collapsed(name, row, value)
    if row.kind == "section" then
        state.sections[row.key] = value
    else
        state.groups[name] = state.groups[name] or {}
        state.groups[name][row.key] = value or nil
    end
end

-- ---------------------------------------------------------------------------
-- Finding the lines: one rg

local cache = {}   -- name -> model
local running = {} -- name -> { again = bool, done = { fn } }

local function read_note(rel)
    local fd = io.open(utils.join_path(config.options.home, rel), "r")
    if not fd then
        return nil
    end
    local text = fd:read("*a") or ""
    fd:close()
    local lines = vim.split(text:gsub("\r\n", "\n"), "\n", { plain = true })
    if lines[#lines] == "" then
        lines[#lines] = nil
    end
    return lines
end

--- The rg command that finds every line holding `name`, links and mentions
--- alike: a link holds the name too, so one search serves both and the lines
--- are told apart afterwards.
function M.command(name)
    local cmd = { "rg", "--line-number", "--with-filename", "--no-heading", "--null",
        "--no-messages", "--no-ignore-vcs", "--color", "never", "--ignore-case", "--fixed-strings",
        "--glob", "*." .. config.options.extension }
    for _, dir in ipairs(options().ignore_dirs or {}) do
        vim.list_extend(cmd, { "--glob", "!" .. dir .. "/**" })
    end
    vim.list_extend(cmd, { "-e", name })
    return cmd
end

--- Parse rg's output into { rel, lnum, text }.
function M.parse(stdout)
    local hits = {}
    for line in (stdout or ""):gmatch("[^\n]+") do
        local rel, lnum, text = line:match("^(.-)%z(%d+):(.*)$")
        if rel then
            hits[#hits + 1] = { rel = rel:gsub("^%./", ""), lnum = tonumber(lnum), text = (text:gsub("\r$", "")) }
        end
    end
    return hits
end

local function self_rel(path)
    local home = vim.fs.normalize(vim.fn.resolve(config.options.home)):gsub("/+$", "")
    local full = vim.fs.normalize(vim.fn.resolve(path))
    if full:sub(1, #home + 1) == home .. "/" then
        return full:sub(#home + 2)
    end
    return nil
end

--- Look up what refers to the note at `path`, then call `done(model)`.
function M.fetch(path, done)
    local name = utils.note_name(path)
    if not name or vim.fn.executable("rg") == 0 then
        return
    end
    local run = running[name]
    if run then
        run.again = true
        if done then table.insert(run.done, done) end
        return
    end
    run = { again = false, done = { done } }
    running[name] = run
    local own = self_rel(path)
    local ok = pcall(vim.system, M.command(name), { cwd = config.options.home, text = true },
        vim.schedule_wrap(function(res)
            running[name] = nil
            if res.code <= 1 then
                cache[name] = M.build(name, own, M.parse(res.stdout), read_note)
            end
            for _, fn in ipairs(run.done) do
                pcall(fn, cache[name])
            end
            if run.again then
                M.fetch(path)
            end
        end))
    if not ok then
        running[name] = nil
    end
end

-- ---------------------------------------------------------------------------
-- Drawing under the note

local function is_note(buf)
    if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
        return false
    end
    local o = config.options
    return require('fzfkasten.tag_highlight').is_note(vim.api.nvim_buf_get_name(buf), o.home or "", o.extension or "md")
end

local views = {} -- note buf -> the references buffer open for it

-- `text` as chunks, coloured by `marks` (byte -> group).
local function chunks_of(text, marks, base)
    local out, a = {}, 1
    while a <= #text do
        local group, b = marks[a], a
        while b < #text and marks[b + 1] == group do
            b = b + 1
        end
        out[#out + 1] = { text:sub(a, b), group and { base, group } or base }
        a = b + 1
    end
    return out
end

-- Chunks cut to `width` cells. A virtual line is not wrapped, so one longer
-- than the window would run off it; the buffer, opened, shows the rest.
local function fit(chunks, width)
    local out, used = {}, 0
    for _, c in ipairs(chunks) do
        local w = vim.fn.strdisplaywidth(c[1])
        if used + w <= width then
            out[#out + 1] = c
            used = used + w
        else
            local room, acc = width - used - 1, {}
            for ch in c[1]:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
                local cw = vim.fn.strdisplaywidth(ch)
                if cw > room then break end
                acc[#acc + 1] = ch
                room = room - cw
            end
            out[#out + 1] = { table.concat(acc) .. "…", c[2] }
            break
        end
    end
    return out
end

local function line_base(row)
    return row.role == "parent" and "FzfkastenRefContext" or "FzfkastenRefText"
end

--- The rows of `model` left showing, folds honoured.
local function visible(model)
    local out, skip_section, skip_group = {}, false, false
    for _, row in ipairs(model.rows) do
        if row.kind == "section" then
            skip_section, skip_group = collapsed(model.name, row), false
            out[#out + 1] = row
        elseif not skip_section then
            if row.kind == "group" then
                skip_group = collapsed(model.name, row)
                out[#out + 1] = row
            elseif not skip_group then
                out[#out + 1] = row
            end
        end
    end
    return out
end

-- The key that reads a note whole, as the user mapped it: the plugin maps
-- none, so the hint says what is there, or the command.
local function read_key()
    for _, map in ipairs(vim.api.nvim_get_keymap("n")) do
        local rhs = map.rhs or ""
        if rhs:find("FzfKastenRead", 1, true) then
            return (map.lhs:gsub("^ ", "<Space>"))
        end
    end
    return ":FzfKastenRead"
end

--- The line that says how to get into the references, which the cursor
--- cannot reach where they are drawn. nil when `references.hint = false`.
function M.hint()
    local h = options().hint
    if h == false then
        return nil
    end
    if type(h) == "string" then
        return h
    end
    return ("zj (on the last line) steps in · %s reads the note and these as one"):format(read_key())
end

--- The virtual lines drawn under a note. At most `max_unlinked` mentions:
--- the rest are counted, to be read in the note read whole.
function M.virt_lines(model, width)
    local virt = { { { "", "Normal" } } }
    local hint = M.hint()
    if hint then
        virt[#virt + 1] = fit({ { "   " .. hint, "FzfkastenRefContext" } }, width)
    end
    local max = tonumber(options().max_unlinked) or 200
    local mentions, left = 0, 0
    for _, row in ipairs(visible(model)) do
        if row.role == "mention" then
            mentions = mentions + 1
        end
        local over = row.role == "mention" and mentions > max
            or row.kind == "group" and row.key:sub(1, 9) == "unlinked\0" and mentions >= max
        if over then
            if row.role == "mention" then left = left + 1 end
            goto continue
        end
        local closed = row.kind ~= "line" and collapsed(model.name, row)
        local mark = closed and "▸ " or "▾ "
        if row.kind == "section" then
            virt[#virt + 1] = fit({ { "── " .. mark, "FzfkastenRefBorder" },
                { row.text, "FzfkastenRefSection" }, { " ──", "FzfkastenRefBorder" } }, width)
        elseif row.kind == "group" then
            virt[#virt + 1] = fit({ { "   " .. (closed and "▸ " or "  "), "FzfkastenRefBorder" },
                { row.text, "FzfkastenRefNote" } }, width)
        else
            local chunks = { { "     " .. BAR, "FzfkastenRefBorder" } }
            vim.list_extend(chunks, chunks_of(row.text, row.marks or {}, line_base(row)))
            virt[#virt + 1] = fit(chunks, width)
        end
        ::continue::
    end
    if left > 0 then
        virt[#virt + 1] = fit({ { ("     … %d more: %s shows them all"):format(left, read_key()),
            "FzfkastenRefContext" } }, width)
    end
    return virt
end

-- Whether the references opened under a note are still on screen: their
-- window there and showing them. A window that went on to show something else
-- (`:b`, <C-o>, a picker started from it) closed nothing, so nothing said the
-- references were gone; taken as open, the note would never draw them again.
local function live(view)
    return view and view.win and vim.api.nvim_win_is_valid(view.win)
        and vim.api.nvim_buf_is_valid(view.buf)
        and vim.api.nvim_win_get_buf(view.win) == view.buf
end

local function draw(buf)
    if not vim.api.nvim_buf_is_valid(buf) then
        return
    end
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    if views[buf] and not live(views[buf]) then
        views[buf] = nil
    end
    if views[buf] or not is_note(buf) then
        return
    end
    local model = cache[utils.note_name(vim.api.nvim_buf_get_name(buf)) or ""]
    if not model or #model.rows == 0 then
        return
    end
    local width
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        local info = vim.fn.getwininfo(win)[1]
        if info then
            local w = info.width - info.textoff
            width = width and math.min(width, w) or w
        end
    end
    if not width then
        return
    end
    local last = vim.api.nvim_buf_line_count(buf) - 1
    vim.api.nvim_buf_set_extmark(buf, ns, last, 0, { virt_lines = M.virt_lines(model, width - 1) })
end

local function shown_notes()
    local out, seen = {}, {}
    for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        if not seen[buf] and is_note(buf) then
            seen[buf] = true
            out[#out + 1] = buf
        end
    end
    return out
end

--- Redraw every note on screen from what is known, without searching.
function M.redraw()
    for _, buf in ipairs(shown_notes()) do
        draw(buf)
    end
end

local function name_of(buf)
    return utils.note_name(vim.api.nvim_buf_get_name(buf))
end

local refresh_view -- defined below, with the buffer

--- Search again for every note on screen, and redraw each as its answer comes.
function M.refresh()
    for _, buf in ipairs(shown_notes()) do
        draw(buf)
        M.fetch(vim.api.nvim_buf_get_name(buf), function()
            draw(buf)
            if views[buf] then
                refresh_view(views[buf])
            end
        end)
    end
end

-- ---------------------------------------------------------------------------
-- The references as a buffer

local levels = {} -- references buf -> { [lnum] = fold level expression }

function M.foldexpr()
    local lv = levels[vim.api.nvim_get_current_buf()]
    return lv and lv[vim.v.lnum] or "0"
end

function M.foldtext()
    local line = vim.fn.getline(vim.v.foldstart)
    local lv = (levels[vim.api.nvim_get_current_buf()] or {})[vim.v.foldstart]
    local group = lv == ">1" and "FzfkastenRefSection" or "FzfkastenRefNote"
    local indent, rest = line:match("^(%s*)(.*)$")
    return { { indent, "Normal" }, { "▸ ", "FzfkastenRefBorder" }, { rest, group } }
end

local function row_text(row)
    if row.kind == "section" then
        return row.text
    elseif row.kind == "group" then
        return "  " .. row.text
    end
    return "      " .. row.text
end

local function fill(view)
    local model = view.model
    local lines, lv = {}, {}
    for i, row in ipairs(model.rows) do
        lines[i] = row_text(row)
        lv[i] = row.kind == "section" and ">1" or row.kind == "group" and ">2" or "2"
    end
    levels[view.buf] = lv
    vim.bo[view.buf].modifiable = true
    vim.api.nvim_buf_set_lines(view.buf, 0, -1, false, lines)
    vim.bo[view.buf].modifiable = false
    vim.bo[view.buf].modified = false

    vim.api.nvim_buf_clear_namespace(view.buf, ns_view, 0, -1)
    for i, row in ipairs(model.rows) do
        if row.kind == "section" then
            vim.api.nvim_buf_set_extmark(view.buf, ns_view, i - 1, 0,
                { end_col = #lines[i], hl_group = "FzfkastenRefSection" })
        elseif row.kind == "group" then
            vim.api.nvim_buf_set_extmark(view.buf, ns_view, i - 1, 2,
                { end_col = #lines[i], hl_group = "FzfkastenRefNote" })
        else
            local col = #lines[i] - #row.text
            local a = 1
            for _, c in ipairs(chunks_of(row.text, row.marks or {}, line_base(row))) do
                local hl = type(c[2]) == "table" and c[2][2] or c[2]
                vim.api.nvim_buf_set_extmark(view.buf, ns_view, i - 1, col + a - 1,
                    { end_col = col + a - 1 + #c[1], hl_group = hl })
                a = a + #c[1]
            end
        end
    end
end

-- Close in the window what the state says is closed. Inner folds first.
local function apply_folds(view)
    if not vim.api.nvim_win_is_valid(view.win) then
        return
    end
    vim.api.nvim_win_call(view.win, function()
        pcall(vim.cmd, "normal! zx")
        pcall(vim.cmd, "normal! zR")
        for _, kind in ipairs({ "group", "section" }) do
            for i, row in ipairs(view.model.rows) do
                if row.kind == kind and collapsed(view.model.name, row) then
                    pcall(vim.cmd, i .. "foldclose")
                end
            end
        end
    end)
end

-- Read back from the window what is folded, for the lines drawn under the note.
local function save_folds(view)
    if not vim.api.nvim_win_is_valid(view.win) or vim.api.nvim_win_get_buf(view.win) ~= view.buf then
        return
    end
    vim.api.nvim_win_call(view.win, function()
        local section_closed = false
        for i, row in ipairs(view.model.rows) do
            if row.kind == "section" then
                section_closed = vim.fn.foldclosed(i) == i
                set_collapsed(view.model.name, row, section_closed)
            elseif row.kind == "group" and not section_closed then
                set_collapsed(view.model.name, row, vim.fn.foldclosed(i) == i)
            end
        end
    end)
end

local function set_window_options(win)
    -- Local to this window and buffer, as :setlocal: set as :set, the global
    -- values would change too, and a new window would open folded by our
    -- expression; and setting foldminlines globally makes the treesitter fold
    -- code recompute every buffer it ever folded, wiped ones included.
    local wo = vim.wo[win][0]
    wo.foldmethod = "expr"
    wo.foldexpr = "v:lua.require'fzfkasten.references'.foldexpr()"
    wo.foldtext = "v:lua.require'fzfkasten.references'.foldtext()"
    wo.foldlevel = 99
    wo.foldenable = true
    wo.foldminlines = 0
    wo.number = false
    wo.relativenumber = false
    wo.signcolumn = "no"
    wo.wrap = false
    wo.list = false
    wo.spell = false
    wo.cursorline = true
    wo.winfixheight = true
end

local function close_view(view)
    if view.win and vim.api.nvim_win_is_valid(view.win) then
        -- The last window of a tab cannot be closed; leave it be then.
        pcall(vim.api.nvim_win_close, view.win, true)
    end
end

-- The references opened under a note go with the note: leave the note (for
-- another buffer, or to a line the references lead to) and they are put away;
-- come back to it and they open again as they were, the same height, the
-- same folds, the cursor where it was and in the window it was in. Only
-- closing them by hand (q, zk at the top, :close) forgets them.
local parked = {} -- note buf -> { height, cursor, focus = "refs"|"note" }

local function park(view, focus)
    if not (view.win and vim.api.nvim_win_is_valid(view.win)) then
        return
    end
    parked[view.note_buf] = {
        height = vim.api.nvim_win_get_height(view.win),
        cursor = vim.api.nvim_win_get_buf(view.win) == view.buf and vim.api.nvim_win_get_cursor(view.win)
            or view.last_cursor,
        focus = focus,
    }
    view.parking = true
    close_view(view)
end

--- Back up into the note.
function M.leave()
    for _, view in pairs(views) do
        if view.win == vim.api.nvim_get_current_win() then
            local note_win = view.note_win
            close_view(view)
            if vim.api.nvim_win_is_valid(note_win) then
                vim.api.nvim_set_current_win(note_win)
            end
            return true
        end
    end
    return false
end

local function current_view()
    local buf = vim.api.nvim_get_current_buf()
    for _, view in pairs(views) do
        if view.buf == buf then
            return view
        end
    end
end

-- Open the note at the line the cursor's row stands for, in the note's window.
local function jump()
    local view = current_view()
    if not view then return end
    local lnum = vim.api.nvim_win_get_cursor(0)[1]
    local row = view.model.rows[lnum]
    if not row then return end
    if row.kind == "section" then
        pcall(vim.cmd, "normal! za")
        return
    end
    local path = utils.join_path(config.options.home, row.rel)
    local note_win = view.note_win
    -- Put away, not closed: back in the note (<C-o>), they open again with
    -- the cursor on this row, to go on down the references.
    park(view, "refs")
    if vim.api.nvim_win_is_valid(note_win) then
        vim.api.nvim_set_current_win(note_win)
    end
    require('fzfkasten.buffer').edit(path)
    pcall(vim.api.nvim_win_set_cursor, 0, { row.lnum, 0 })
    pcall(vim.cmd, "normal! zv")
end

--- Turn the unlinked mentions on rows `first`..`last` of the references buffer
--- into links, writing the notes they are in.
---
--- Each note written goes on the task undo history (`u` here,
--- `:FzfKastenTaskUndo` anywhere): Vim's undo cannot reach a file it does not
--- hold in a buffer.
---
--- Refuses a note with unsaved changes in a buffer here, and a line that no
--- longer says what was found: what is written is decided from what was
--- shown, and if that is not what is there, the write would land on a line
--- you have not seen.
--- @return integer how many lines were linked
function M.link_rows(view, first, last)
    local name = view.model.name
    local by_path = {}
    for i = first, last do
        local row = view.model.rows[i]
        if row and row.role == "mention" then
            local path = utils.join_path(config.options.home, row.rel)
            by_path[path] = by_path[path] or {}
            table.insert(by_path[path], row)
        end
    end

    local done = 0
    for path, rows in pairs(by_path) do
        local bufnr = vim.fn.bufnr(path)
        local loaded = bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr)
        if loaded and vim.bo[bufnr].modified then
            vim.notify("[Fzfkasten] Buffer has unsaved changes: " .. path, vim.log.levels.WARN)
        else
            local ok, lines = pcall(vim.fn.readfile, path)
            local wrote, edits = false, {}
            for _, row in ipairs(ok and rows or {}) do
                local line = lines[row.lnum]
                local found = line and M.mentions(line, name)[1]
                if not line or line ~= row.raw or not found then
                    vim.notify(("[Fzfkasten] %s:%d has changed since it was found; left alone"):format(row.rel, row.lnum),
                        vim.log.levels.WARN)
                else
                    local written = line:sub(found[1], found[2])
                    local link = written == name and config.options.transform.insert_link(name)
                        or ("[[%s|%s]]"):format(name, written)
                    lines[row.lnum] = line:sub(1, found[1] - 1) .. link .. line:sub(found[2] + 1)
                    edits[#edits + 1] = { lineno = row.lnum, before = line, after = lines[row.lnum] }
                    wrote = true
                    done = done + 1
                end
            end
            if wrote then
                vim.fn.writefile(lines, path)
                -- On the task undo history: one undo puts back what one key
                -- did to this note, as long as nobody has changed it since.
                local first = table.remove(edits, 1)
                require('fzfkasten.tasks').remember(path, first.lineno, first.before, first.after,
                    #edits > 0 and edits or nil)
                if loaded then
                    pcall(vim.cmd, "checktime " .. bufnr)
                end
            end
        end
    end
    return done
end

local function link_action(first, last)
    local view = current_view()
    if not view then return end
    local n = M.link_rows(view, first, last)
    if n > 0 then
        vim.notify(("[Fzfkasten] Linked %d line%s"):format(n, n == 1 and "" or "s"))
        -- The mentions are links now: they move up into the linked section.
        M.refresh()
    end
end

local function key_list(v)
    if v == nil or v == false or v == "" then return {} end
    return type(v) == "table" and v or { v }
end

local function map_view_keys(view)
    local keys = vim.tbl_extend("force", { open = { "<CR>", "gf" }, link = "gl", undo = "u", close = "q",
        pass = { "<S-h>", "<S-l>", "[b", "]b" } }, options().keys or {})
    local function map(mode, lhs, fn, desc)
        vim.keymap.set(mode, lhs, fn, { buffer = view.buf, nowait = true, silent = true, desc = desc })
    end
    -- The keys that go to another buffer, pressed here, are pressed in the
    -- note's window: this buffer is no tab of its own, so a bufferline would
    -- not know where to go from it. Only a key mapped globally is passed.
    for _, lhs in ipairs(key_list(keys.pass)) do
        if vim.fn.maparg(lhs, "n") ~= "" or next(vim.fn.maparg(lhs, "n", false, true)) ~= nil then
            map("n", lhs, function()
                if not vim.api.nvim_win_is_valid(view.note_win) then return end
                view.passing = true
                vim.api.nvim_set_current_win(view.note_win)
                vim.api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
                view.passing = false
            end, "Fzfkasten: as in the note's window")
        end
    end
    for _, lhs in ipairs(key_list(keys.open)) do
        map("n", lhs, jump, "Fzfkasten: open the line this row stands for")
    end
    for _, lhs in ipairs(key_list(keys.undo)) do
        map("n", lhs, function()
            if require('fzfkasten.tasks').undo() then
                M.refresh()
            end
        end, "Fzfkasten: put back the last line a key rewrote")
    end
    for _, lhs in ipairs(key_list(keys.close)) do
        map("n", lhs, M.leave, "Fzfkasten: back up into the note")
    end
    for _, lhs in ipairs(key_list(keys.link)) do
        map("n", lhs, function()
            local l = vim.api.nvim_win_get_cursor(0)[1]
            link_action(l, l)
        end, "Fzfkasten: link this mention")
        map("x", lhs, function()
            local a, b = vim.fn.line("v"), vim.fn.line(".")
            vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
            link_action(math.min(a, b), math.max(a, b))
        end, "Fzfkasten: link the mentions selected")
    end
    -- At the top, where there is no fold above to go to, zk goes back up.
    map("n", "zk", function()
        local before = vim.api.nvim_win_get_cursor(0)
        pcall(vim.cmd, "normal! " .. vim.v.count1 .. "zk")
        if vim.deep_equal(before, vim.api.nvim_win_get_cursor(0)) then
            M.leave()
        end
    end, "Fzfkasten: previous fold, or back up into the note")
    -- Folding plugins that take zR/zM over leave this buffer alone; the native
    -- commands are what fold it.
    map("n", "zR", function() vim.cmd("normal! zR") end, "Open all folds")
    map("n", "zM", function() vim.cmd("normal! zM") end, "Close all folds")
end

refresh_view = function(view)
    if not vim.api.nvim_buf_is_valid(view.buf) then
        return
    end
    save_folds(view)
    local model = cache[view.model.name]
    if not model or #model.rows == 0 then
        local note_win = view.note_win
        if vim.api.nvim_get_current_win() == view.win and vim.api.nvim_win_is_valid(note_win) then
            vim.api.nvim_set_current_win(note_win)
        end
        close_view(view)
        return
    end
    view.model = model
    local cursor = vim.api.nvim_win_is_valid(view.win) and vim.api.nvim_win_get_cursor(view.win)
    fill(view)
    apply_folds(view)
    if cursor then
        cursor[1] = math.min(cursor[1], #model.rows)
        pcall(vim.api.nvim_win_set_cursor, view.win, cursor)
    end
end

local augroup

--- Go down into the references of the note in `note_win` (the current window
--- by default). Returns whether there were any to go into.
function M.enter(note_win, opts)
    opts = opts or {}
    note_win = note_win or vim.api.nvim_get_current_win()
    local note_buf = vim.api.nvim_win_get_buf(note_win)
    local existing = views[note_buf]
    if existing and live(existing) then
        vim.api.nvim_set_current_win(existing.win)
        return true
    end
    local model = cache[name_of(note_buf) or ""]
    if not model or #model.rows == 0 then
        return false
    end

    local buf = vim.api.nvim_create_buf(false, true)
    -- Not listed: it is part of the note's tab, not a tab of its own. The
    -- keys that go to another buffer are passed to the note's window
    -- (keys.pass), so they work from here as from the note.
    vim.bo[buf].buflisted = false
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].swapfile = false
    pcall(vim.api.nvim_buf_set_name, buf, "fzfkasten://references/" .. model.name)
    local view = { buf = buf, note_buf = note_buf, note_win = note_win, model = model }
    fill(view)
    vim.bo[buf].filetype = "fzfkasten-references"

    local share = tonumber(options().height) or 0.4
    local height = math.max(3, math.floor(vim.api.nvim_win_get_height(note_win) * share))
    height = math.min(height, #model.rows)
    height = tonumber(opts.height) or height
    view.win = vim.api.nvim_open_win(buf, true, { split = "below", win = note_win, height = math.max(height, 1) })
    set_window_options(view.win)
    -- A folding plugin that attaches to every buffer would fold this one by
    -- its own rules; it is ours.
    pcall(function() require('ufo').detach(buf) end)
    set_window_options(view.win)

    views[note_buf] = view
    vim.api.nvim_buf_clear_namespace(note_buf, ns, 0, -1)
    map_view_keys(view)
    -- Where the cursor was, for when the window has already gone on to
    -- another buffer by the time the references are put away.
    vim.api.nvim_create_autocmd("CursorMoved", {
        group = augroup,
        buffer = buf,
        callback = function() view.last_cursor = vim.api.nvim_win_get_cursor(0) end,
    })
    apply_folds(view)
    pcall(vim.api.nvim_win_set_cursor, view.win, opts.cursor or { 1, 0 })
    parked[note_buf] = nil

    vim.api.nvim_create_autocmd("WinClosed", {
        group = augroup,
        pattern = tostring(view.win),
        once = true,
        callback = function()
            save_folds(view)
            if views[note_buf] == view then
                views[note_buf] = nil
            end
            levels[buf] = nil
            vim.schedule(function() draw(note_buf) end)
        end,
    })
    return true
end

-- ---------------------------------------------------------------------------
-- The fold keys in a note

-- What a key does when this plugin's mapping is not in the way: the global
-- mapping (a folding plugin's zM, say), or Vim's own command.
local function run_global(lhs)
    for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
        if m.lhs == lhs then
            if m.callback then
                return pcall(m.callback)
            elseif m.rhs and m.rhs ~= "" then
                return vim.api.nvim_feedkeys(vim.keycode(m.rhs), m.noremap == 1 and "nx" or "mx", false)
            end
        end
    end
    pcall(vim.cmd, "normal! " .. lhs)
end

--- Fold (true) or unfold (false) the references of every note, as zM and zR
--- do. Unfolding opens every note's groups too, as zR opens every fold.
function M.fold_all(close)
    state.sections.notes = close
    state.sections.linked = close
    state.sections.unlinked = close
    if not close then
        state.groups = {}
    end
    for _, view in pairs(views) do
        if vim.api.nvim_win_is_valid(view.win) then
            vim.api.nvim_win_call(view.win, function() vim.cmd("normal! " .. (close and "zM" or "zR")) end)
        end
    end
    M.redraw()
end

--- Fold or unfold the references of the note in the current window, in one
--- go. For a key of its own when zM and zR are more than you want.
function M.toggle()
    local close = not state.sections.linked
    state.sections.notes = close
    state.sections.linked = close
    state.sections.unlinked = close or state.sections.unlinked
    M.redraw()
end

local function map_note_keys(buf)
    if vim.b[buf].fzfkasten_references_keys or options().fold_keys == false then
        return
    end
    vim.b[buf].fzfkasten_references_keys = true
    local function map(lhs, fn, desc)
        vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, desc = desc })
    end
    -- Below the last fold, where Vim's zj has nowhere to go, it goes into the
    -- references: they are the fold under the note.
    map("zj", function()
        local before = vim.api.nvim_win_get_cursor(0)
        pcall(vim.cmd, "normal! " .. vim.v.count1 .. "zj")
        if vim.deep_equal(before, vim.api.nvim_win_get_cursor(0)) then
            M.enter()
        end
    end, "Next fold, or down into the references")
    map("zM", function()
        run_global("zM")
        M.fold_all(true)
    end, "Close all folds, the references too")
    map("zR", function()
        run_global("zR")
        M.fold_all(false)
    end, "Open all folds, the references too")
end

-- ---------------------------------------------------------------------------

local timers = {}
local function debounce(key, delay, fn)
    timers[key] = timers[key] or uv.new_timer()
    timers[key]:stop()
    timers[key]:start(delay, 0, vim.schedule_wrap(fn))
end

function M.enable()
    define_groups()
    augroup = vim.api.nvim_create_augroup("fzfkasten-references", { clear = true })
    vim.api.nvim_create_autocmd("ColorScheme", { group = augroup, callback = define_groups })

    -- A note shown: draw what is known at once, then ask again.
    vim.api.nvim_create_autocmd("BufWinEnter", {
        group = augroup,
        callback = function(ev)
            -- A window that held a note with its references open now shows
            -- something else: the references are no longer about it.
            for note_buf, view in pairs(views) do
                if not live(view) then
                    -- The references' own window went to something else (the
                    -- next buffer of a bufferline, `:e`): that is where you
                    -- went, not a second window you asked for. Show it in
                    -- the note's window and close the split, as if the
                    -- references had been closed and you had gone there.
                    views[note_buf] = nil
                    local win, note_win = view.win, view.note_win
                    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_is_valid(note_win)
                        and win ~= note_win and vim.api.nvim_win_get_buf(win) == ev.buf then
                        parked[note_buf] = { height = vim.api.nvim_win_get_height(win), cursor = view.last_cursor,
                            focus = "refs" }
                        local went = ev.buf
                        vim.schedule(function()
                            if not (vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_is_valid(note_win)
                                and vim.api.nvim_buf_is_valid(went)) then
                                -- The note's window was closed meanwhile (:only):
                                -- nothing left to come back to.
                                parked[note_buf] = nil
                                return
                            end
                            view.parking = true
                            vim.api.nvim_win_set_buf(note_win, went)
                            pcall(vim.api.nvim_win_close, win, false)
                            if vim.api.nvim_win_is_valid(note_win) then
                                vim.api.nvim_set_current_win(note_win)
                            end
                            draw(note_buf)
                        end)
                    else
                        vim.schedule(function() draw(note_buf) end)
                    end
                elseif not vim.api.nvim_win_is_valid(view.note_win) then
                    close_view(view)
                elseif vim.api.nvim_win_get_buf(view.note_win) ~= note_buf then
                    -- The note's window went on to another buffer: put the
                    -- references away until the note is back.
                    local from_refs = view.passing or vim.api.nvim_get_current_win() == view.win
                    park(view, from_refs and "refs" or "note")
                end
            end
            if is_note(ev.buf) then
                map_note_keys(ev.buf)
                draw(ev.buf)
                M.fetch(vim.api.nvim_buf_get_name(ev.buf), function() draw(ev.buf) end)
                -- Back to a note whose references were put away: open them
                -- again as they were.
                local p = parked[ev.buf]
                if p and not views[ev.buf] then
                    local back_buf = ev.buf
                    vim.schedule(function()
                        local win = vim.api.nvim_get_current_win()
                        if vim.api.nvim_win_get_buf(win) ~= back_buf then
                            win = vim.fn.win_findbuf(back_buf)[1]
                        end
                        if not win or parked[back_buf] ~= p or views[back_buf] then
                            return
                        end
                        if M.enter(win, { height = p.height, cursor = p.cursor }) then
                            if p.focus == "note" then
                                vim.api.nvim_set_current_win(win)
                            end
                        else
                            parked[back_buf] = nil -- nothing refers to it any more
                        end
                    end)
                end
            end
        end,
    })
    -- A note gone from the buffer list: nothing to come back to.
    vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
        group = augroup,
        callback = function(ev) parked[ev.buf] = nil end,
    })
    -- The note's window closed: its references go with it.
    vim.api.nvim_create_autocmd("WinClosed", {
        group = augroup,
        callback = function(ev)
            local closed = tonumber(ev.match)
            for _, view in pairs(views) do
                if view.note_win == closed then
                    vim.schedule(function() close_view(view) end)
                end
            end
        end,
    })
    -- A note written may have gained or lost a link to any note on screen.
    vim.api.nvim_create_autocmd("BufWritePost", {
        group = augroup,
        callback = function(ev)
            if is_note(ev.buf) then
                debounce("refresh", 200, M.refresh)
            end
        end,
    })
    -- Back from elsewhere: a sync may have rewritten notes meanwhile.
    vim.api.nvim_create_autocmd("FocusGained", {
        group = augroup,
        callback = function() debounce("refresh", 200, M.refresh) end,
    })
    -- The last line moved, or the window changed width: draw again.
    vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
        group = augroup,
        callback = function(ev)
            if is_note(ev.buf) then
                debounce("draw" .. ev.buf, 150, function() draw(ev.buf) end)
            end
        end,
    })
    vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
        group = augroup,
        callback = function() debounce("redraw", 50, M.redraw) end,
    })

    for _, buf in ipairs(shown_notes()) do
        map_note_keys(buf)
    end
    M.refresh()
end

M._test = { ns = ns, cache = cache, state = state, views = views, running = running, parked = parked }

M.note_day = note_day
M.opening = opening
-- For the reading buffer (reading.lua), which lays the same rows out under
-- the note's own lines.
M.row_text = row_text
M.chunks_of = chunks_of
M.line_base = line_base
M.collapsed = collapsed
M.set_collapsed = set_collapsed
M.read_note = read_note
--- What is known of the references of `name`, without searching.
function M.model(name)
    return cache[name]
end

return M
