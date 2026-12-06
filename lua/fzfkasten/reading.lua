-- A note read whole: its own lines, and under them what refers to it, in one
-- buffer the cursor goes through from top to bottom.
--
-- Under a note in its own window the references are drawn as virtual lines,
-- which the cursor cannot reach, and `zj` opens them in a window of their own.
-- That is the way to work while writing. To read a subject's note with what has
-- gathered under it, this lays both out as one buffer: move, search, yank and
-- fold through all of it; <CR> on a line opens it where it is written. Nothing
-- is written to the note: the buffer is made from it, and made again when you
-- come back to it.
local config = require('fzfkasten.config')
local utils = require('fzfkasten.utils')

local M = {}

local ns = vim.api.nvim_create_namespace("fzfkasten-reading")
local views = {} -- buf -> { path, name, rows, levels }

local HELP = "<CR> open the line where it is written · gf follow a link or tag · za fold · R refresh · q back"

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

function M.foldexpr()
    local view = views[vim.api.nvim_get_current_buf()]
    return view and view.levels[vim.v.lnum] or "0"
end

function M.foldtext()
    local view = views[vim.api.nvim_get_current_buf()] or { levels = {} }
    local line = vim.fn.getline(vim.v.foldstart)
    local group = view.levels[vim.v.foldstart] == ">1" and "FzfkastenRefSection" or "FzfkastenRefNote"
    local indent, rest = line:match("^(%s*)(.*)$")
    return { { indent, "Normal" }, { "▸ ", "FzfkastenRefBorder" }, { rest, group } }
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
    if not view or not view.model then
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

-- Lay the note and its references out in `buf`.
local function render(buf)
    local view = views[buf]
    local body = body_of(view.path)
    -- The keys first: a virtual line above the first one is not shown when
    -- the window is scrolled to the top.
    local lines, rows, levels = { HELP }, {}, { "0" }
    local top = #lines
    for i, text in ipairs(body) do
        lines[top + i] = text
        rows[top + i] = { rel = view.rel, lnum = i }
        levels[top + i] = "0"
    end
    local model = refs().model(view.name)
    view.model = model
    if model and #model.rows > 0 then
        lines[#lines + 1] = ""
        levels[#lines] = "0"
        for _, row in ipairs(model.rows) do
            lines[#lines + 1] = refs().row_text(row)
            local n = #lines
            rows[n] = { rel = row.rel, lnum = row.lnum, ref = row }
            levels[n] = row.kind == "section" and ">1" or row.kind == "group" and ">2" or "2"
        end
    end
    view.rows, view.levels = rows, levels

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false

    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_col = #HELP, hl_group = "Comment" })
    -- The note's lines, coloured as markdown the way an embed is.
    local ok, marks = pcall(function() return require('fzfkasten.embed').highlight(body) end)
    if ok and marks then
        for i, text in ipairs(body) do
            if marks[i] then paint(buf, top + i, 0, text, marks[i]) end
        end
    end
    for i, row in pairs(rows) do
        local r = row.ref
        if r and r.kind == "section" then
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #lines[i], hl_group = "FzfkastenRefSection" })
        elseif r and r.kind == "group" then
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 2, { end_col = #lines[i], hl_group = "FzfkastenRefNote" })
        elseif r then
            paint(buf, i, #lines[i] - #r.text, r.text, r.marks, refs().line_base(r))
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
                pcall(vim.api.nvim_win_set_cursor, wins[1], { math.min(cursor[1], vim.api.nvim_buf_line_count(buf)), cursor[2] })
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
    local row = row_here(buf)
    if not row then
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

local function map_keys(buf)
    local function map(lhs, fn, desc)
        vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = "Fzfkasten: " .. desc })
    end
    map("<CR>", function() open_row(buf) end, "open the line where it is written")
    map("gf", function()
        local pickers = require('fzfkasten.pickers')
        local link = pickers.link_under_cursor()
        if (link and link ~= "") or require('fzfkasten.topics').tag_under_cursor() then
            pickers.goto_link()
        else
            open_row(buf)
        end
    end, "follow the link or tag under the cursor, else open the line")
    map("R", function() refresh(buf) end, "look the references up again")
    map("q", function()
        local alt = vim.fn.bufnr("#")
        if alt ~= -1 and alt ~= buf and vim.api.nvim_buf_is_valid(alt) and vim.bo[alt].buflisted then
            vim.api.nvim_set_current_buf(alt)
        else
            require('fzfkasten.buffer').edit(views[buf].path)
        end
    end, "back")
end

--- Open the note at `path` for reading, with what refers to it under it.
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
        vim.bo[buf].bufhidden = "hide"
        vim.bo[buf].swapfile = false
        pcall(vim.api.nvim_buf_set_name, buf, bufname)
        -- Coloured as a note: tags, task marks and the notes' own colours.
        vim.b[buf].fzfkasten_note = true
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
    end
    vim.api.nvim_set_current_buf(buf)
    pcall(function() require('ufo').detach(buf) end)
    vim.wo[0][0].wrap = vim.wo.wrap
    refresh(buf)
    pcall(vim.api.nvim_win_set_cursor, 0, { math.min(2, vim.api.nvim_buf_line_count(buf)), 0 })
    return true
end

M._test = { views = views, ns = ns }

return M
