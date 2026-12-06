-- A note read whole: its own lines, and under them what refers to it, in one
-- buffer the cursor goes through from top to bottom.
--
-- Under a note in its own window the references are drawn as virtual lines,
-- which the cursor cannot reach. That is the way to work while writing. To
-- read a subject's note with what has gathered under it, this lays both out as
-- one buffer, the references drawn exactly as they are under the note: move,
-- search, yank and fold through all of it; <CR> on a line opens it where it is
-- written. Nothing is written to the note: the buffer is made from it, and
-- made again when you come back to it.
--
-- It is also what a #tag opens. With no note named for the tag, the note's
-- lines are one line offering to make it, and the rest is the same: the notes
-- tagged with it, the lines tagged or linked, the lines naming it untagged.
local config = require('fzfkasten.config')
local utils = require('fzfkasten.utils')

local M = {}

local ns = vim.api.nvim_create_namespace("fzfkasten-reading")
local views = {} -- buf -> { path, rel, name, missing, rows, levels, last }

local HELP = "<CR> open where it is written · gf follow a link or tag · t tag / gl link a mention · u undo · za fold · R refresh · q back"
local BAR = "▎ "
local INDENT = "     "

local function refs()
    return require('fzfkasten.references')
end

-- The note's lines: what its buffer holds if it is open (what you see while
-- writing, saved or not), else the file.
local function body_of(path)
    local buf = vim.fn.bufnr(path)
    if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
        return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    end
    local fd = io.open(path, "r")
    if not fd then
        return {}
    end
    local text = fd:read("*a") or ""
    fd:close()
    local lines = vim.split(text:gsub("\r\n", "\n"), "\n", { plain = true })
    if lines[#lines] == "" then
        lines[#lines] = nil
    end
    return lines
end

-- A row as text, the way it is drawn under the note (references.virt_lines).
local function row_text(row)
    if row.kind == "section" then
        return "── ▾ " .. row.text .. " ──"
    elseif row.kind == "group" then
        return INDENT .. row.text
    end
    return INDENT .. BAR .. row.text
end

function M.foldexpr()
    local view = views[vim.api.nvim_get_current_buf()]
    return view and view.levels[vim.v.lnum] or "0"
end

-- A closed fold reads as it does under the note: ▸ where ▾ was.
function M.foldtext()
    local view = views[vim.api.nvim_get_current_buf()] or { rows = {} }
    local row = (view.rows[vim.v.foldstart] or {}).ref or {}
    if row.kind == "section" then
        return { { "── ▸ ", "FzfkastenRefBorder" }, { row.text, "FzfkastenRefSection" }, { " ──", "FzfkastenRefBorder" } }
    end
    return { { "   ▸ ", "FzfkastenRefBorder" }, { row.text or vim.fn.getline(vim.v.foldstart), "FzfkastenRefNote" } }
end

-- Colour a line from per-byte marks.
local function paint(buf, i, col, text, marks, base)
    local a = 1
    for _, c in ipairs(refs().chunks_of(text, marks or {}, base)) do
        local hl = type(c[2]) == "table" and c[2][2] or c[2]
        if hl then
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, col + a - 1,
                { end_col = col + a - 1 + #c[1], hl_group = hl })
        end
        a = a + #c[1]
    end
end

-- Remember in the references' fold state what is folded here, so the
-- references under the note fold alike, and a new layout keeps them.
local function save_folds(buf)
    local view = views[buf]
    if not view then
        return
    end
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        vim.api.nvim_win_call(win, function()
            local section_closed = false
            for i, row in pairs(view.rows) do
                if row.ref and row.ref.kind == "section" then
                    section_closed = vim.fn.foldclosed(i) == i
                    refs().set_collapsed(view.name, row.ref, section_closed)
                elseif row.ref and row.ref.kind == "group" and not section_closed then
                    refs().set_collapsed(view.name, row.ref, vim.fn.foldclosed(i) == i)
                end
            end
        end)
        return
    end
end

local function apply_folds(buf)
    local view = views[buf]
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        vim.api.nvim_win_call(win, function()
            local wo = vim.wo[0][0]
            wo.foldmethod = "expr"
            wo.foldexpr = "v:lua.require'fzfkasten.reading'.foldexpr()"
            wo.foldtext = "v:lua.require'fzfkasten.reading'.foldtext()"
            wo.foldenable = true
            wo.foldminlines = 0
            wo.foldlevel = 99
            pcall(vim.cmd, "normal! zx")
            for _, kind in ipairs({ "group", "section" }) do
                for i, row in pairs(view.rows) do
                    if row.ref and row.ref.kind == kind and refs().collapsed(view.name, row.ref) then
                        pcall(vim.cmd, i .. "foldclose")
                    end
                end
            end
        end)
    end
end

--- What the lines tagged or linked to `name` say about it: how many, over
--- which days, and the other tags they carry, the most used first.
--- @return string|nil
function M.summary(model)
    if not model or (model.linked or 0) == 0 then
        return nil
    end
    local topics = require('fzfkasten.topics')
    local key = model.name:lower()
    local days, along, seen_rel = {}, {}, {}
    local n_notes = 0
    for _, row in ipairs(model.rows) do
        if row.kind == "group" and row.key and row.key:sub(1, 7) == "linked\0" and not seen_rel[row.rel] then
            seen_rel[row.rel] = true
            n_notes = n_notes + 1
            local d = refs().note_day(row.rel)
            if d then days[#days + 1] = d end
        elseif row.role == "hit" then
            local here = {}
            for _, t in ipairs(topics.tags_in(row.text)) do
                local k = t.name:lower()
                if k ~= key and not here[k] then
                    here[k] = true
                    along[k] = along[k] or { form = t.name, count = 0 }
                    along[k].count = along[k].count + 1
                end
            end
        end
    end
    local out = ("%s — %d line%s in %d note%s"):format(model.name, model.linked, model.linked == 1 and "" or "s",
        n_notes, n_notes == 1 and "" or "s")
    if #days > 0 then
        table.sort(days)
        out = out .. (" · %s … %s"):format(days[1], days[#days])
    end
    local list = vim.tbl_values(along)
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.form < b.form
    end)
    if #list > 0 then
        local parts = {}
        for i = 1, math.min(6, #list) do
            parts[i] = ("#%s %d"):format(list[i].form, list[i].count)
        end
        out = out .. " · along with " .. table.concat(parts, " · ")
    end
    return out
end

-- Lay the note and its references out in `buf`.
local function render(buf)
    local view = views[buf]
    if not view.missing and vim.fn.filereadable(view.path) == 0 and vim.fn.bufnr(view.path) == -1 then
        view.missing = true
    elseif view.missing and vim.fn.filereadable(view.path) == 1 then
        view.missing = false
    end
    local model = refs().model(view.name)
    view.model = model

    local lines, rows, levels, comment = {}, {}, {}, {}
    local function put(text, row, level)
        lines[#lines + 1] = text
        rows[#lines] = row
        levels[#lines] = level or "0"
    end
    put(HELP)
    comment[#lines] = true
    local summary = M.summary(model)
    if summary then
        put(summary)
        comment[#lines] = true
    end
    local top = #lines
    local body = {}
    if view.missing then
        put(("▶ No note %s yet — <CR> here to make one, to write over these lines"):format(view.name),
            { make = true })
        comment[#lines] = true
    else
        body = body_of(view.path)
        for i, text in ipairs(body) do
            put(text, { rel = view.rel, lnum = i })
        end
    end
    if model and #model.rows > 0 then
        put("")
        for _, row in ipairs(model.rows) do
            put(row_text(row), { rel = row.rel, lnum = row.lnum, ref = row },
                row.kind == "section" and ">1" or row.kind == "group" and ">2" or "2")
        end
    elseif not model then
        put("")
        put("   Looking for what refers to it…")
        comment[#lines] = true
    end
    view.rows, view.levels = rows, levels

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false

    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for i in pairs(comment) do
        vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #lines[i], hl_group = "Comment" })
    end
    -- The note's lines, coloured as markdown the way an embed is.
    local ok, marks = pcall(function() return require('fzfkasten.embed').highlight(body) end)
    if ok and marks then
        for i, text in ipairs(body) do
            if marks[i] then paint(buf, top + i, 0, text, marks[i]) end
        end
    end
    -- The references, coloured as they are under the note.
    for i, row in pairs(rows) do
        local r = row.ref
        if r and r.kind == "section" then
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #"── ▾ ", hl_group = "FzfkastenRefBorder" })
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, #"── ▾ ",
                { end_col = #"── ▾ " + #r.text, hl_group = "FzfkastenRefSection" })
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, #"── ▾ " + #r.text,
                { end_col = #lines[i], hl_group = "FzfkastenRefBorder" })
        elseif r and r.kind == "group" then
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, #INDENT, { end_col = #lines[i], hl_group = "FzfkastenRefNote" })
        elseif r then
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, #INDENT, { end_col = #INDENT + #BAR, hl_group = "FzfkastenRefBorder" })
            paint(buf, i, #INDENT + #BAR, r.text, r.marks, refs().line_base(r))
        end
    end
    apply_folds(buf)
end

-- Look the references up again, and lay the buffer out once they are known.
local function refresh(buf)
    local view = views[buf]
    if not view then
        return
    end
    save_folds(buf)
    render(buf)
    refs().fetch(view.path, function()
        if vim.api.nvim_buf_is_valid(buf) and views[buf] then
            local wins = vim.fn.win_findbuf(buf)
            local cursor = wins[1] and vim.api.nvim_win_get_cursor(wins[1])
            save_folds(buf)
            render(buf)
            if cursor then
                pcall(vim.api.nvim_win_set_cursor, wins[1],
                    { math.min(cursor[1], vim.api.nvim_buf_line_count(buf)), cursor[2] })
            end
        end
    end)
end

local function row_here(buf)
    local view = views[buf]
    return view and view.rows[vim.api.nvim_win_get_cursor(0)[1]], view
end

-- Open the line under the cursor where it is written.
local function open_row(buf)
    local row, view = row_here(buf)
    if not row then
        return
    end
    if row.make then
        require('fzfkasten.pickers').create_note(view.name)
        return
    end
    if row.ref and row.ref.kind == "section" then
        pcall(vim.cmd, "normal! za")
        return
    end
    require('fzfkasten.buffer').edit(utils.join_path(config.options.home, row.rel))
    pcall(vim.api.nvim_win_set_cursor, 0, { row.lnum or 1, 0 })
    pcall(vim.cmd, "normal! zv")
end

-- `t`: tag the mention under the cursor with the note's name.
local function tag_mention(buf)
    local row, view = row_here(buf)
    if not row or not row.ref or row.ref.role ~= "mention" then
        vim.notify("[Fzfkasten] t tags a line under \"" .. refs().labels().unlinked .. "\"", vim.log.levels.INFO)
        return
    end
    if view.name:find("[%s#%[%]]") then
        vim.notify("[Fzfkasten] \"" .. view.name .. "\" cannot be a tag; L makes the line a link instead",
            vim.log.levels.INFO)
        return
    end
    local topics = require('fzfkasten.topics')
    local path = utils.join_path(config.options.home, row.rel)
    local _, skipped = topics.rewrite({ [path] = { [row.lnum] = function(l) return topics.add_tag(l, "#" .. view.name) end } })
    if #skipped > 0 then
        vim.notify("[Fzfkasten] Save that note first: " .. skipped[1], vim.log.levels.WARN)
        return
    end
    view.last = "tag"
    refresh(buf)
end

-- `gl`: make the mentions on lines `first`..`last` links to the note.
local function link_mentions(buf, first, last)
    local view = views[buf]
    local by_line = {}
    for i = first, last do
        by_line[i] = view.rows[i] and view.rows[i].ref
    end
    local n = refs().link_rows({ model = { name = view.name, rows = by_line } }, first, last)
    if n > 0 then
        view.last = "link"
        vim.notify(("[Fzfkasten] Linked %d line%s"):format(n, n == 1 and "" or "s"))
        refresh(buf)
    end
end

local function map_keys(buf)
    local function map(mode, lhs, fn, desc)
        vim.keymap.set(mode, lhs, fn, { buffer = buf, nowait = true, silent = true, desc = "Fzfkasten: " .. desc })
    end
    map("n", "<CR>", function() open_row(buf) end, "open the line where it is written")
    map("n", "gf", function()
        local pickers = require('fzfkasten.pickers')
        local link = pickers.link_under_cursor()
        if (link and link ~= "") or require('fzfkasten.topics').tag_under_cursor() then
            pickers.goto_link()
        else
            open_row(buf)
        end
    end, "follow the link or tag under the cursor, else open the line")
    map("n", "t", function() tag_mention(buf) end, "tag this mention")
    -- The key the references under a note link with (references.keys.link).
    local link_keys = ((config.options.references or {}).keys or {}).link or "gl"
    link_keys = type(link_keys) == "table" and link_keys or link_keys == false and {} or { link_keys }
    for _, lhs in ipairs(link_keys) do
        map("n", lhs, function()
            local l = vim.api.nvim_win_get_cursor(0)[1]
            link_mentions(buf, l, l)
        end, "link this mention")
        map("x", lhs, function()
            local a, b = vim.fn.line("v"), vim.fn.line(".")
            vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
            link_mentions(buf, math.min(a, b), math.max(a, b))
        end, "link the mentions selected")
    end
    map("n", "u", function()
        local view = views[buf]
        local done = view.last == "link" and require('fzfkasten.tasks').undo()
            or view.last ~= "link" and require('fzfkasten.topics').undo()
        if done then refresh(buf) end
    end, "undo the last tagging or linking")
    map("n", "R", function() refresh(buf) end, "look the references up again")
    map("n", "q", function()
        local alt = vim.fn.bufnr("#")
        if alt ~= -1 and alt ~= buf and vim.api.nvim_buf_is_valid(alt) and vim.bo[alt].buflisted then
            vim.api.nvim_set_current_buf(alt)
        elseif not views[buf].missing then
            require('fzfkasten.buffer').edit(views[buf].path)
        end
    end, "back")
end

--- Open the note at `path` for reading, with what refers to it under it. The
--- note need not exist: the buffer then offers to make it.
--- @param path string|nil the note; the current one when nil
function M.open(path)
    path = path or vim.api.nvim_buf_get_name(0)
    local name = utils.note_name(path)
    if not name or name == "" then
        vim.notify("[Fzfkasten] Not a note.", vim.log.levels.WARN)
        return false
    end
    path = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
    local home = vim.fs.normalize(vim.fn.resolve(config.options.home)):gsub("/+$", "")
    local full = vim.fs.normalize(vim.fn.resolve(path))
    local rel = full:sub(1, #home + 1) == home .. "/" and full:sub(#home + 2) or path

    local bufname = "fzfkasten://read/" .. name
    local buf = vim.fn.bufnr("^" .. vim.fn.escape(bufname, "\\/.*$^~[]") .. "$")
    if buf == -1 or not views[buf] then
        buf = vim.api.nvim_create_buf(false, true)
        -- Listed, so a bufferline shows it as a tab from the start, as it
        -- does the task list: a place to switch back to.
        vim.bo[buf].buflisted = true
        vim.bo[buf].bufhidden = "hide"
        vim.bo[buf].swapfile = false
        pcall(vim.api.nvim_buf_set_name, buf, bufname)
        -- Coloured as a note: tags, task marks and the notes' own colours.
        vim.b[buf].fzfkasten_note = true
        vim.bo[buf].filetype = "fzfkasten-read"
        views[buf] = { path = path, rel = rel, name = name, rows = {}, levels = {} }
        map_keys(buf)
        -- Back from a note opened from here: lay it out again, since what was
        -- written there may have changed it.
        local first = true
        vim.api.nvim_create_autocmd("BufEnter", {
            buffer = buf,
            callback = function()
                if first then
                    first = false
                    return
                end
                vim.schedule(function() refresh(buf) end)
            end,
        })
        vim.api.nvim_create_autocmd("BufLeave", {
            buffer = buf,
            callback = function() save_folds(buf) end,
        })
        vim.api.nvim_create_autocmd("BufWipeout", {
            buffer = buf,
            callback = function() views[buf] = nil end,
        })
    else
        views[buf].path, views[buf].rel = path, rel
    end
    vim.api.nvim_set_current_buf(buf)
    pcall(function() require('ufo').detach(buf) end)
    refresh(buf)
    local start = 1
    for i, row in pairs(views[buf].rows) do
        if (row.lnum or row.make) and (start == 1 or i < start) then start = i end
    end
    pcall(vim.api.nvim_win_set_cursor, 0, { start, 0 })
    return true
end

--- Open what `tag` is about: its note read whole when there is one (any
--- case), else the same layout with a line offering to make the note.
function M.open_tag(tag)
    tag = tag:gsub("^#", "")
    local path = require('fzfkasten.topics').note_for(tag)
        or utils.join_path(config.options.home, tag .. "." .. config.options.extension)
    return M.open(path)
end

M._test = { views = views, ns = ns }

return M
