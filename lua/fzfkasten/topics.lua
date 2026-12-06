-- Topics: every line filed under a #tag, gathered in one place, and a way to
-- tidy the tags themselves.
--
-- A journal is written by the day, and read back by subject. The day's lines
-- carry tags (#Atlas, #northwind) for exactly that, but a tag search only lists
-- them; this puts them in one buffer, newest day first, so a subject's history
-- reads straight through. Lines that name the subject without its tag are
-- listed under it, one key from being tagged.
--
-- Tags written two ways (#UNI and #uni, #acmecorp and #acmecrop) split a
-- subject in two. `tidy` lists the tags that look alike and rewrites a group to
-- one spelling.
local config = require('fzfkasten.config')
local utils = require('fzfkasten.utils')

local M = {}

local ns = vim.api.nvim_create_namespace("fzfkasten-topics")

-- ---------------------------------------------------------------------------
-- Reading tags

-- Characters a tag may follow. Not a word character, so `issue#12` and a URL's
-- `page#part` are not tags.
local function may_precede(c)
    return c == "" or c:match("[%s%(%[{,;:>\"'*_]") ~= nil
end

--- The tags on `line`, as { { s, e, name } } with byte positions of `#name`.
--- Text inside `[[links]]` and `code` is not read: `[[note#heading]]` names a
--- heading, not a tag. A name has to hold a letter, so `#1` is not one.
function M.tags_in(line)
    local masked = line
        :gsub("%[%[.-%]%]", function(s) return (" "):rep(#s) end)
        :gsub("`[^`]*`", function(s) return (" "):rep(#s) end)
        :gsub("%a[%w+.-]*://%S+", function(s) return (" "):rep(#s) end)
    local out = {}
    for s, name, e in masked:gmatch("()#([%w_-]+)()") do
        if may_precede(masked:sub(s - 1, s - 1)) and name:match("%a") then
            out[#out + 1] = { s = s, e = e - 1, name = name }
        end
    end
    return out
end

--- Every tag in the collection: `{ [key] = { forms = { [name] = n }, count, hits } }`,
--- keyed by the name in lower case, so #UNI and #uni are one subject. A hit is
--- `{ note, lnum }`, once per line however often the tag is on it.
function M.scan(collection)
    local tags = {}
    for _, note in ipairs(collection) do
        for lnum, line in pairs(note.lines) do
            local seen = {}
            for _, t in ipairs(M.tags_in(line)) do
                local key = t.name:lower()
                local entry = tags[key]
                if not entry then
                    entry = { key = key, forms = {}, count = 0, hits = {} }
                    tags[key] = entry
                end
                entry.forms[t.name] = (entry.forms[t.name] or 0) + 1
                if not seen[key] then
                    seen[key] = true
                    entry.count = entry.count + 1
                    entry.hits[#entry.hits + 1] = { note = note, lnum = lnum }
                end
            end
        end
    end
    return tags
end

-- The spelling written most, for showing a subject and for tagging a line.
local function main_form(entry)
    local best, n = entry.key, -1
    for form, c in pairs(entry.forms) do
        if c > n or (c == n and form < best) then
            best, n = form, c
        end
    end
    return best
end

-- ---------------------------------------------------------------------------
-- Writing lines back

-- The rewrites made, newest last, for `u`: each is
-- { { path, changes = { { lnum, before, after } } } }. Kept for the session.
local history = {}
local HISTORY_MAX = 30

--- Rewrite lines of notes. `edits` is `{ [path] = { [lnum] = fn(line) -> line } }`.
--- A note open with unsaved changes is skipped and named: writing the file under
--- them would leave the buffer and the disk disagreeing. Returns the number of
--- lines changed and the notes skipped.
function M.rewrite(edits)
    local batch, changed, skipped = {}, 0, {}
    for path, fns in pairs(edits) do
        local buf = vim.fn.bufnr(path)
        local loaded = buf ~= -1 and vim.api.nvim_buf_is_loaded(buf)
        if loaded and vim.bo[buf].modified then
            skipped[#skipped + 1] = path
        else
            local ok, lines = pcall(vim.fn.readfile, path)
            if ok then
                local changes = {}
                for lnum, fn in pairs(fns) do
                    local before = lines[lnum]
                    local after = before and fn(before)
                    if after and after ~= before then
                        lines[lnum] = after
                        changes[#changes + 1] = { lnum = lnum, before = before, after = after }
                    end
                end
                if #changes > 0 then
                    vim.fn.writefile(lines, path)
                    batch[#batch + 1] = { path = path, changes = changes }
                    changed = changed + #changes
                    if loaded then
                        vim.schedule(function() pcall(vim.cmd, "checktime " .. buf) end)
                    end
                end
            end
        end
    end
    if #batch > 0 then
        history[#history + 1] = batch
        if #history > HISTORY_MAX then table.remove(history, 1) end
    end
    return changed, skipped
end

--- Put back what the last rewrite changed, line by line; a line edited since is
--- left as it is. Pressed again, the one before. Returns the number put back,
--- or nil when there is nothing.
function M.undo()
    local last_batch = table.remove(history)
    if not last_batch then
        return nil
    end
    local back = 0
    for _, file in ipairs(last_batch) do
        local ok, lines = pcall(vim.fn.readfile, file.path)
        local buf = vim.fn.bufnr(file.path)
        local dirty = buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified
        if ok and not dirty then
            local n = 0
            for _, c in ipairs(file.changes) do
                if lines[c.lnum] == c.after then
                    lines[c.lnum] = c.before
                    n = n + 1
                end
            end
            if n > 0 then
                vim.fn.writefile(lines, file.path)
                back = back + n
                if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
                    vim.schedule(function() pcall(vim.cmd, "checktime " .. buf) end)
                end
            end
        end
    end
    return back
end

--- `line` with `tag` (written with its #) added at the end, before a block id.
function M.add_tag(line, tag)
    local body, id = line:match("^(.-)%s+(%^[%w-]+)%s*$")
    if body then
        return body .. " " .. tag .. " " .. id
    end
    return (line:gsub("%s+$", "")) .. " " .. tag
end

--- `line` with every tag spelled `from` (no #) written `to` instead.
function M.retag(line, from, to)
    local out, last = {}, 1
    for _, t in ipairs(M.tags_in(line)) do
        if t.name == from then
            out[#out + 1] = line:sub(last, t.s - 1) .. "#" .. to
            last = t.e + 1
        end
    end
    out[#out + 1] = line:sub(last)
    return table.concat(out)
end

-- ---------------------------------------------------------------------------
-- Tags that look alike

local function distance(a, b)
    if a == b then return 0 end
    local la, lb = #a, #b
    local prev = {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        local cur = { [0] = i }
        local ca = a:byte(i)
        for j = 1, lb do
            local cost = ca == b:byte(j) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        end
        prev = cur
    end
    return prev[lb]
end

-- What is left of a tag when case, separators and a trailing year or number
-- are taken off: #EXPO2026, #expo and #Expo all come to "expo".
-- A name that is mostly a number (#P2505-02, a project code) keeps its digits:
-- without them every such code would be the same tag.
local function core(key)
    local c = key:gsub("[-_]", "")
    local stripped = c:gsub("%d+$", "")
    return #stripped >= 3 and stripped or c
end

-- How far apart two cores may be and still be one tag misspelt: none for short
-- names, where one letter is a different word.
local function near(a, b)
    -- A digit apart is another thing (P2505-02, P2506-02), not a typo.
    if a:match("%d") or b:match("%d") then
        return false
    end
    local n = math.min(#a, #b)
    local allow = n >= 8 and 2 or n >= 4 and 1 or 0
    return math.abs(#a - #b) <= allow and distance(a, b) <= allow
end

--- Groups of tags that look like one tag written differently, as
--- `{ { name, forms = { { form, count } } } }`, the most used group first. A
--- tag with one spelling and nothing like it is in no group.
function M.similar(tags)
    local keys = vim.tbl_keys(tags)
    table.sort(keys)
    local parent = {}
    local function find(k)
        while parent[k] and parent[k] ~= k do k = parent[k] end
        return k
    end
    local function join(a, b)
        local ra, rb = find(a), find(b)
        if ra ~= rb then parent[rb] = ra end
    end
    for _, k in ipairs(keys) do parent[k] = k end
    local cores = {}
    for _, k in ipairs(keys) do cores[k] = core(k) end
    for i = 1, #keys do
        for j = i + 1, #keys do
            local a, b = cores[keys[i]], cores[keys[j]]
            if a == b or near(a, b) then
                join(keys[i], keys[j])
            end
        end
    end

    local by_root = {}
    for _, k in ipairs(keys) do
        local r = find(k)
        by_root[r] = by_root[r] or {}
        for form, n in pairs(tags[k].forms) do
            table.insert(by_root[r], { form = form, count = n })
        end
    end
    local groups = {}
    for _, forms in pairs(by_root) do
        if #forms > 1 then
            table.sort(forms, function(x, y)
                if x.count ~= y.count then return x.count > y.count end
                return x.form < y.form
            end)
            local total = 0
            for _, f in ipairs(forms) do total = total + f.count end
            groups[#groups + 1] = { name = forms[1].form:lower(), forms = forms, total = total }
        end
    end
    table.sort(groups, function(x, y)
        if x.total ~= y.total then return x.total > y.total end
        return x.name < y.name
    end)
    return groups
end

-- ---------------------------------------------------------------------------
-- The topic buffer

local function is_date_name(name)
    return name:match("^%d%d%d%d%-%d%d%-%d%d$") or name:match("^%d%d%d%d%-W%d%d$")
end

local function note_name(note)
    return vim.fn.fnamemodify(note.rel, ":t:r")
end

-- The lines under a hit that belong to it: the items of a list item.
local function children(note, lnum)
    local lines = note.lines
    local _, last = require('fzfkasten.references').context(lines, lnum, 8)
    local out = {}
    for j = lnum + 1, last do
        out[#out + 1] = { lnum = j, text = lines[j] or "" }
    end
    return out
end

local function links_to_key(line, key)
    for inner in line:gmatch(config.options.patterns.link) do
        if (utils.split_link(inner) or ""):lower() == key then
            return true
        end
    end
    return false
end

--- What a topic shows: the lines tagged `key` or linking to a note of that
--- name, and the lines naming it without either. Each is `{ note, lnum }`.
function M.build(collection, key)
    key = key:lower():gsub("^#", "")
    local tagged, untagged, notes, own = {}, {}, {}, nil
    local entry = { key = key, forms = {} }
    local refs = require('fzfkasten.references')
    for _, note in ipairs(collection) do
        -- The note named for the topic is its summary: shown as the topic's
        -- note, not cut up into lines.
        local is_own = note_name(note):lower() == key
        if is_own then own = own or note end
        local listed = false
        for lnum, line in pairs(is_own and {} or note.lines) do
            local has = false
            for _, t in ipairs(M.tags_in(line)) do
                if t.name:lower() == key then
                    has = true
                    entry.forms[t.name] = (entry.forms[t.name] or 0) + 1
                end
            end
            -- A tag, or what could be the frontmatter's tags (written without
            -- #), may tag the whole note.
            local maybe = has or ((line:match("^tags%s*:") or line:match("^%s*%-%s"))
                and line:lower():find(key, 1, true))
            if maybe and refs.note_tag(note.lines, lnum, key, note.rel) then
                -- The whole note is tagged: listed once, by name.
                if not listed then
                    listed = true
                    notes[#notes + 1] = { note = note, lnum = lnum }
                end
            elseif has or links_to_key(line, key) then
                tagged[#tagged + 1] = { note = note, lnum = lnum }
            elseif #key >= 3 and not is_date_name(key) and note_name(note):lower() ~= key
                and #refs.mentions(line, key) > 0 then
                untagged[#untagged + 1] = { note = note, lnum = lnum }
            end
        end
    end
    local function order(a, b)
        local da, db = refs.note_day(a.note.rel), refs.note_day(b.note.rel)
        if da ~= db then
            if da and db then return da > db end
            return da ~= nil
        end
        if a.note.rel ~= b.note.rel then return a.note.rel < b.note.rel end
        return a.lnum < b.lnum
    end
    table.sort(tagged, order)
    table.sort(untagged, order)
    table.sort(notes, order)
    entry.tag = next(entry.forms) and main_form(entry) or key
    -- What else is on these lines, for narrowing a subject down.
    local along = {}
    for _, hit in ipairs(tagged) do
        local seen = {}
        for _, t in ipairs(M.tags_in(hit.note.lines[hit.lnum])) do
            local k = t.name:lower()
            if k ~= key and not seen[k] then
                seen[k] = true
                along[k] = along[k] or { form = t.name, count = 0 }
                along[k].count = along[k].count + 1
            end
        end
    end
    local with = vim.tbl_values(along)
    table.sort(with, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.form < b.form
    end)
    return { key = key, tag = entry.tag, forms = entry.forms, tagged = tagged, untagged = untagged,
        with = with, notes = notes, own = own }
end

local views = {} -- buf -> { model, rows }

local function render(buf, model)
    local lines, rows, marks = {}, {}, {}
    local function put(text, row, hl)
        lines[#lines + 1] = text
        rows[#lines] = row
        if hl then marks[#marks + 1] = { #lines - 1, hl } end
    end
    local days = {}
    for _, h in ipairs(model.tagged) do days[h.note.rel] = true end
    local first, last
    for _, h in ipairs(model.tagged) do
        local d = require('fzfkasten.references').note_day(h.note.rel)
        if d then
            first = (not first or d < first) and d or first
            last = (not last or d > last) and d or last
        end
    end
    local span = first and (" · " .. first .. (first ~= last and (" … " .. last) or "")) or ""
    put(("#%s — %d lines in %d notes%s"):format(model.tag, #model.tagged, vim.tbl_count(days), span), nil, "Title")
    local forms = {}
    for form, n in pairs(model.forms) do forms[#forms + 1] = ("#%s %d"):format(form, n) end
    table.sort(forms)
    if #forms > 1 then
        put("Written as: " .. table.concat(forms, " · ") .. "   (:FzfKastenTagTidy to make them one)", nil, "WarningMsg")
    end
    if #model.with > 0 then
        local w = {}
        for i = 1, math.min(8, #model.with) do
            w[#w + 1] = ("#%s %d"):format(model.with[i].form, model.with[i].count)
        end
        put("Along with: " .. table.concat(w, " · "), nil, "Comment")
    end
    put("<CR> open the line · t tag an untagged line · u undo · q close", nil, "Comment")
    put("", nil)
    if model.own then
        put(("▶ The note %s — <CR> to open it, to read and write the summary"):format(note_name(model.own)),
            { kind = "own", note = model.own, lnum = 1 }, "Directory")
    else
        put(("▶ No note #%s yet — <CR> here to make one, to write a summary over these lines"):format(model.tag),
            { kind = "own" }, "Comment")
    end
    if #model.notes > 0 then
        put("", nil)
        put(("── Notes tagged #%s (%d) ──"):format(model.tag, #model.notes), nil, "Title")
        local refs = require('fzfkasten.references')
        for _, h in ipairs(model.notes) do
            local lines = {}
            for j = 1, #h.note.lines do lines[j] = h.note.lines[j] or "" end
            put("## " .. note_name(h.note), { note = h.note, lnum = 1 }, "Directory")
            for _, j in ipairs(refs.opening(lines, 1)) do
                put(lines[j], { note = h.note, lnum = j })
            end
        end
    end

    local function section(hits, kind)
        local current
        for _, h in ipairs(hits) do
            if h.note ~= current then
                current = h.note
                put("", nil)
                put("## " .. note_name(h.note), { note = h.note, lnum = h.lnum }, "Directory")
            end
            local row = { note = h.note, lnum = h.lnum, kind = kind }
            put(h.note.lines[h.lnum] or "", row)
            if kind == "tagged" then
                for _, c in ipairs(children(h.note, h.lnum)) do
                    put(c.text, { note = h.note, lnum = c.lnum })
                end
            end
        end
    end
    if #model.tagged > 0 then
        put("", nil)
        put(("── Lines under #%s (%d) ──"):format(model.tag, #model.tagged), nil, "Title")
    end
    section(model.tagged, "tagged")
    if #model.untagged > 0 then
        put("", nil)
        put(("── Untagged lines naming it (%d) — t to tag ──"):format(#model.untagged), nil, "Title")
        section(model.untagged, "untagged")
    end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, m in ipairs(marks) do
        vim.api.nvim_buf_set_extmark(buf, ns, m[1], 0, { line_hl_group = m[2] })
    end
    for i, text in ipairs(lines) do
        for _, t in ipairs(M.tags_in(text)) do
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, t.s - 1,
                { end_col = t.e, hl_group = "FzfkastenNoteTag" })
        end
    end
    views[buf] = { model = model, rows = rows }
end

local function refresh(buf)
    local view = views[buf]
    if not view or not vim.api.nvim_buf_is_valid(buf) then return end
    local cursor = vim.api.nvim_win_get_cursor(0)
    render(buf, M.build(utils.collection(), view.model.key))
    pcall(vim.api.nvim_win_set_cursor, 0, cursor)
end

local function row_here(buf)
    local view = views[buf]
    return view and view.rows[vim.api.nvim_win_get_cursor(0)[1]], view
end

local function map_keys(buf)
    local function map(lhs, fn, desc)
        vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, desc = desc })
    end
    local function open()
        local row, view = row_here(buf)
        if not row then return end
        if row.kind == "own" and not row.note then
            require('fzfkasten.pickers').create_note(view.model.tag)
            return
        elseif row.kind == "own" then
            require('fzfkasten.reading').open(row.note.path)
            return
        end
        require('fzfkasten.buffer').edit(row.note.path)
        pcall(vim.api.nvim_win_set_cursor, 0, { row.lnum, 0 })
        vim.cmd("normal! zv")
    end
    map("<CR>", open, "Open the line")
    map("gf", open, "Open the line")
    map("t", function()
        local row, view = row_here(buf)
        if not row or row.kind ~= "untagged" then
            vim.notify("[Fzfkasten] t tags a line under \"Untagged lines\"", vim.log.levels.INFO)
            return
        end
        local tag = "#" .. view.model.tag
        local _, skipped = M.rewrite({ [row.note.path] = { [row.lnum] = function(l) return M.add_tag(l, tag) end } })
        if #skipped > 0 then
            vim.notify("[Fzfkasten] Save that note first: " .. skipped[1], vim.log.levels.WARN)
        end
        refresh(buf)
    end, "Tag this line")
    map("u", function()
        local n = M.undo()
        vim.notify(n and ("[Fzfkasten] Put back " .. n .. " line(s)") or "[Fzfkasten] Nothing to undo",
            vim.log.levels.INFO)
        refresh(buf)
    end, "Undo the last tagging")
    map("q", function()
        if #vim.api.nvim_list_bufs() > 1 then pcall(vim.cmd, "bprevious") end
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end, "Close")
end

--- Open the topic of `tag` (with or without #) in this window.
function M.open(tag)
    local model = M.build(utils.collection(), tag)
    if #model.tagged == 0 and #model.untagged == 0 and #model.notes == 0 and not model.own then
        vim.notify("[Fzfkasten] Nothing is filed under #" .. model.key, vim.log.levels.INFO)
        return false
    end
    local name = "fzfkasten://topic/" .. model.key
    local buf = vim.fn.bufnr(name)
    if buf == -1 then
        buf = vim.api.nvim_create_buf(true, true)
        vim.api.nvim_buf_set_name(buf, name)
        vim.bo[buf].bufhidden = "hide"
        vim.bo[buf].swapfile = false
        map_keys(buf)
    end
    vim.api.nvim_set_current_buf(buf)
    render(buf, model)
    vim.bo[buf].filetype = "fzfkasten-topic"
    -- The lines are a note's lines, so coloured as a note's: markdown by its
    -- parser, started on the buffer rather than by filetype (which would
    -- bring a language server and the rest along to a buffer of no file),
    -- and a task's marks by `tag_highlight`.
    vim.b[buf].fzfkasten_note = true
    pcall(vim.treesitter.start, buf, "markdown")
    vim.wo.foldenable = false
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    return true
end

--- The note named for `tag` (any case), or nil.
function M.note_for(tag)
    local embed = require('fzfkasten.embed')
    local exact = embed.notes_named(tag)[1]
    if exact then
        return exact
    end
    local key = tag:lower()
    for _, path in ipairs(embed.list_now()) do
        if vim.fn.fnamemodify(path, ":t:r"):lower() == key then
            return path
        end
    end
end

--- Where a #tag leads: its note, when there is one, read with what has
--- gathered under it (what you wrote over the topic, then the topic's lines);
--- else the topic itself.
function M.follow(tag)
    local path = M.note_for(tag)
    if path then
        return require('fzfkasten.reading').open(path)
    end
    return M.open(tag)
end

--- The tag under the cursor (without #), or nil.
function M.tag_under_cursor()
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2] + 1
    for _, t in ipairs(M.tags_in(line)) do
        if col >= t.s and col <= t.e then
            return t.name
        end
    end
end

--- Choose a tag, the most used first, and open its topic. Enter is all it takes.
function M.pick()
    local tags = M.scan(utils.collection())
    local list = vim.tbl_values(tags)
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.key < b.key
    end)
    local items = {}
    for _, e in ipairs(list) do
        items[#items + 1] = ("#%s\t%d"):format(main_form(e), e.count)
    end
    local fzf = require('fzf-lua')
    fzf.fzf_exec(items, vim.tbl_deep_extend("force", config.options.fzf or {}, {
        prompt = "Topic> ",
        fzf_opts = { ["--delimiter"] = "\t", ["--tabstop"] = "24", ["--no-sort"] = true },
        actions = {
            ["default"] = function(selected)
                if selected and selected[1] then
                    M.open((selected[1]:match("^#([^\t]+)")))
                end
            end,
        },
    }))
end

--- `:FzfKastenTopic [tag]`: the tag given, else the one under the cursor, else
--- a list to choose from.
function M.command(arg)
    arg = arg and vim.trim(arg) or ""
    if arg ~= "" then
        return M.open(arg)
    end
    local here = M.tag_under_cursor()
    if here then
        return M.open(here)
    end
    M.pick()
end

-- ---------------------------------------------------------------------------
-- The tidy buffer

local TIDY_HELP = {
    "Tags that look like one tag written differently.",
    "<CR> on a spelling: rewrite the rest of its group to it (asks for each, showing a line it is on).",
    "zo / za on a spelling: the lines it is on · gf or <CR> on one: go there to fix it by hand.",
    "Not one tag? dd its line out of the group first. A spelling not listed? Write it on a new line, then <CR> on it.",
    "u: undo the last rewrite (again: the one before) · R: list again · q: close",
}
local USAGE_MAX = 50
local ns_loc = vim.api.nvim_create_namespace("fzfkasten-topics-where")
local where = {} -- buf -> { [extmark id] = { path, lnum } }

--- The lines each of `forms` is on, newest note first:
--- `{ [form] = { { note, path, lnum, text } } }`.
function M.usage(collection, forms)
    local wanted, out = {}, {}
    for _, f in ipairs(forms) do wanted[f] = true; out[f] = {} end
    for _, note in ipairs(collection) do
        for lnum, line in pairs(note.lines) do
            local seen = {}
            for _, t in ipairs(M.tags_in(line)) do
                if wanted[t.name] and not seen[t.name] then
                    seen[t.name] = true
                    table.insert(out[t.name], { note = note, path = note.path, lnum = lnum, text = line })
                end
            end
        end
    end
    local day = require('fzfkasten.references').note_day
    for _, list in pairs(out) do
        table.sort(list, function(a, b)
            local da, db = day(a.note.rel) or "", day(b.note.rel) or ""
            if da ~= db then return da > db end
            if a.note.rel ~= b.note.rel then return a.note.rel < b.note.rel end
            return a.lnum < b.lnum
        end)
    end
    return out
end

--- Folds of the tidy buffer: a spelling opens one, the lines it is on are in it.
function M.tidy_fold(lnum)
    local l = vim.fn.getline(lnum)
    if l:match("^#[%w_-]") then return ">1" end
    if l:match("^    ") then return "1" end
    return "0"
end

function M.tidy_foldtext()
    local n = vim.v.foldend - vim.v.foldstart
    return vim.fn.getline(vim.v.foldstart) .. (n > 0 and ("   ▸ %d line(s), zo to see"):format(n) or "")
end

local function tidy_render(buf)
    local collection = utils.collection()
    local groups = M.similar(M.scan(collection))
    local forms = {}
    for _, g in ipairs(groups) do
        for _, f in ipairs(g.forms) do forms[#forms + 1] = f.form end
    end
    local used = M.usage(collection, forms)
    local lines, locs, heads = vim.deepcopy(TIDY_HELP), {}, {}
    for _, g in ipairs(groups) do
        lines[#lines + 1] = ""
        lines[#lines + 1] = "## " .. g.name
        heads[#heads + 1] = #lines
        for _, f in ipairs(g.forms) do
            lines[#lines + 1] = ("#%-24s %d"):format(f.form, f.count)
            for i, u in ipairs(used[f.form] or {}) do
                if i > USAGE_MAX then
                    lines[#lines + 1] = ("    … %d more"):format(#used[f.form] - USAGE_MAX)
                    break
                end
                lines[#lines + 1] = ("    %s │ %s"):format(note_name(u.note), M.shown_line(u.text))
                locs[#lines] = { path = u.path, lnum = u.lnum }
            end
        end
    end
    if #groups == 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "(no tags look alike)"
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modified = false
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.api.nvim_buf_clear_namespace(buf, ns_loc, 0, -1)
    for i = 1, #TIDY_HELP do
        vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { line_hl_group = i == 1 and "Title" or "Comment" })
    end
    for _, h in ipairs(heads) do
        vim.api.nvim_buf_set_extmark(buf, ns, h - 1, 0, { line_hl_group = "Directory" })
    end
    -- Where each usage line points, on a mark that moves with the line when
    -- lines above it are deleted.
    where[buf] = {}
    for row, loc in pairs(locs) do
        local id = vim.api.nvim_buf_set_extmark(buf, ns_loc, row - 1, 0, {})
        where[buf][id] = loc
        local text = lines[row]
        local bar = text:find("│", 1, true)
        if bar then
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0, { end_col = bar - 1, hl_group = "Comment" })
        end
        for _, t in ipairs(M.tags_in(text)) do
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, t.s - 1, { end_col = t.e, hl_group = "FzfkastenNoteTag" })
        end
    end
end

--- Where the cursor should go when the list is made again: the line it was
--- on, by its text; else the group it was in; else the first group. A fix made
--- by hand can take lines, or a whole group, away. Returns a row.
function M.tidy_place(old, row, new)
    local here = old[row]
    local head
    for i = row, 1, -1 do
        if (old[i] or ""):match("^## ") then head = old[i]; break end
    end
    local first_group
    for i, l in ipairs(new) do
        if here and l == here and here ~= "" then return i end
        if not first_group and l:match("^## ") then first_group = i end
    end
    for i, l in ipairs(new) do
        if head and l == head then return math.min(i + 1, #new) end
    end
    return first_group and math.min(first_group + 1, #new) or 1
end

-- Folds of the tidy buffer, set on this buffer in this window only, so a note
-- opened here keeps its own. Set again on every return: going to a note and
-- back puts the window's options back to what the note had.
local function tidy_folds()
    pcall(function() require('ufo').detach(vim.api.nvim_get_current_buf()) end)
    local wo = vim.wo[0][0]
    wo.foldmethod = "expr"
    wo.foldexpr = "v:lua.require'fzfkasten.topics'.tidy_fold(v:lnum)"
    wo.foldtext = "v:lua.require'fzfkasten.topics'.tidy_foldtext()"
    wo.foldenable = true
    wo.foldlevel = 0
    wo.wrap = false
end

--- A line as the tidy list shows it: addresses shortened, which in a line of
--- links can be most of it.
function M.shown_line(text)
    return (vim.trim(text)
        :gsub("%]%(%a[%w+.-]*://[^)%s]*%)", "](…)")
        :gsub("%f[%w]%a[%w+.-]*://[^%s)]+", "…"))
end

local function tidy_rerender(buf, row)
    local old = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    row = row or vim.api.nvim_win_get_cursor(0)[1]
    tidy_render(buf)
    local new = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local place = M.tidy_place(old, row, new)
    local win = vim.api.nvim_get_current_win()
    pcall(vim.api.nvim_win_set_cursor, win, { place, 0 })
    -- Come back by <C-o>, Vim puts the cursor where the jump list says once
    -- the buffer is entered, after this; put it right again after that.
    vim.schedule(function()
        if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
            pcall(vim.api.nvim_win_set_cursor, win, { place, 0 })
        end
    end)
end

-- The note line a usage line of the tidy buffer points at, or nil.
local function tidy_location(buf, row)
    local marks = vim.api.nvim_buf_get_extmarks(buf, ns_loc, { row - 1, 0 }, { row - 1, -1 }, {})
    for _, m in ipairs(marks) do
        local loc = (where[buf] or {})[m[1]]
        if loc then return loc end
    end
end

local function tidy_jump(buf)
    local loc = tidy_location(buf, vim.api.nvim_win_get_cursor(0)[1])
    if not loc then return false end
    require('fzfkasten.buffer').edit(loc.path)
    pcall(vim.api.nvim_win_set_cursor, 0, { loc.lnum, 0 })
    vim.cmd("normal! zv")
    return true
end

--- The group the cursor is in, read off the buffer as it stands (so a line
--- deleted or added by hand counts): `{ target, others = { form } }`.
function M.tidy_group_at(lines, lnum)
    local function form_of(l) return l and l:match("^#([%w_-]+)") end
    local function in_group(l) return l and l ~= "" and not l:match("^## ") end
    local target = form_of(lines[lnum])
    if not target then return nil end
    local first, last = lnum, lnum
    while first > 1 and in_group(lines[first - 1]) do first = first - 1 end
    while last < #lines and in_group(lines[last + 1]) do last = last + 1 end
    local others = {}
    for i = first, last do
        local f = form_of(lines[i])
        if f and f ~= target then others[#others + 1] = f end
    end
    return { target = target, others = others }
end

--- For each of `forms`, how many lines carry it and the newest one:
--- `{ [form] = { count, note, text } }`.
function M.samples(forms)
    local wanted, out = {}, {}
    for _, f in ipairs(forms) do wanted[f] = true end
    local day = require('fzfkasten.references').note_day
    for _, note in ipairs(utils.collection()) do
        for _, line in pairs(note.lines) do
            for _, t in ipairs(M.tags_in(line)) do
                if wanted[t.name] then
                    local o = out[t.name] or { count = 0 }
                    o.count = o.count + 1
                    local d = day(note.rel) or ""
                    if not o.day or d > o.day then
                        o.day, o.note, o.text = d, note_name(note), line
                    end
                    out[t.name] = o
                    break
                end
            end
        end
    end
    return out
end

--- Rewrite every tag spelled one of `froms` to `to`, across the collection.
function M.merge(froms, to)
    local wanted = {}
    for _, f in ipairs(froms) do wanted[f] = true end
    local edits = {}
    for _, note in ipairs(utils.collection()) do
        for lnum, line in pairs(note.lines) do
            for _, t in ipairs(M.tags_in(line)) do
                if wanted[t.name] then
                    edits[note.path] = edits[note.path] or {}
                    edits[note.path][lnum] = function(l)
                        for f in pairs(wanted) do l = M.retag(l, f, to) end
                        return l
                    end
                    break
                end
            end
        end
    end
    return M.rewrite(edits)
end

function M.tidy()
    local name = "fzfkasten://tags"
    local buf = vim.fn.bufnr(name)
    if buf == -1 then
        buf = vim.api.nvim_create_buf(true, true)
        vim.api.nvim_buf_set_name(buf, name)
        vim.bo[buf].bufhidden = "hide"
        vim.bo[buf].swapfile = false
        vim.bo[buf].buftype = "nofile"
        local function map(lhs, fn, desc)
            vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, desc = desc })
        end
        map("gf", function() tidy_jump(buf) end, "Go to the line, to fix it by hand")
        map("<CR>", function()
            if tidy_jump(buf) then return end
            local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
            local g = M.tidy_group_at(lines, vim.api.nvim_win_get_cursor(0)[1])
            if not g then
                vim.notify("[Fzfkasten] <CR> works on a #spelling (rewrite its group to it) or a line under one (go there)",
                    vim.log.levels.INFO)
                return
            end
            if #g.others == 0 then
                vim.notify("[Fzfkasten] Nothing else in this group to rewrite", vim.log.levels.INFO)
                return
            end
            -- One spelling at a time, with a line it is on: a tag that means
            -- something else shows itself here, and is answered No.
            local samples = M.samples(g.others)
            local chosen = {}
            for _, form in ipairs(g.others) do
                local s = samples[form]
                local ask = ("#%s → #%s ?   (%d line(s))\n\n  %s"):format(form, g.target,
                    s and s.count or 0, s and (s.note .. ": " .. vim.trim(s.text)) or "")
                local answer = vim.fn.confirm(ask, "&Yes\n&No\n&Cancel", 1)
                if answer == 1 then
                    chosen[#chosen + 1] = form
                elseif answer ~= 2 then
                    return
                end
            end
            if #chosen == 0 then return end
            local n, skipped = M.merge(chosen, g.target)
            local msg = ("[Fzfkasten] Rewrote %d line(s) to #%s"):format(n, g.target)
            if #skipped > 0 then
                msg = msg .. "; not saved, so left alone: " .. table.concat(skipped, ", ")
            end
            vim.notify(msg, #skipped > 0 and vim.log.levels.WARN or vim.log.levels.INFO)
            tidy_rerender(buf)
        end, "Rewrite the group to this spelling")
        map("u", function()
            local n = M.undo()
            vim.notify(n and ("[Fzfkasten] Put back " .. n .. " line(s)") or "[Fzfkasten] Nothing to undo",
                vim.log.levels.INFO)
            tidy_rerender(buf)
        end, "Undo the last rewrite")
        map("R", function() tidy_rerender(buf) end, "List again")
        -- Back from fixing a line by hand: list again, so what was fixed is
        -- gone from the list. A buffer edited here (dd) is left as it is.
        vim.api.nvim_create_autocmd("BufEnter", {
            buffer = buf,
            callback = function()
                tidy_folds()
                if vim.b[buf].fzfkasten_left and not vim.bo[buf].modified then
                    -- Where the cursor was on leaving: on entering, it is not
                    -- back there yet.
                    tidy_rerender(buf, vim.b[buf].fzfkasten_row)
                end
                vim.b[buf].fzfkasten_left = false
            end,
        })
        vim.api.nvim_create_autocmd("BufLeave", {
            buffer = buf,
            callback = function()
                vim.b[buf].fzfkasten_left = true
                vim.b[buf].fzfkasten_row = vim.api.nvim_win_get_cursor(0)[1]
            end,
        })
        map("q", function()
            if #vim.api.nvim_list_bufs() > 1 then pcall(vim.cmd, "bprevious") end
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end, "Close")
    end
    vim.api.nvim_set_current_buf(buf)
    vim.bo[buf].filetype = "fzfkasten-tags"
    -- A task's marks in the listed lines (tags, due, ids) as in a note. Not
    -- markdown: the listed lines are indented, which markdown reads as code.
    vim.b[buf].fzfkasten_note = true
    tidy_render(buf)
    tidy_folds()
    vim.api.nvim_win_set_cursor(0, { math.min(#TIDY_HELP + 2, vim.api.nvim_buf_line_count(buf)), 0 })
end

return M
