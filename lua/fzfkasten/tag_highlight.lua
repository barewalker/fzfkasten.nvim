-- #tags coloured in every note, from the first redraw.
--
-- A markdown language server such as marksman colours tags too, but only once
-- it has read the whole collection: a second or two after a fresh Neovim
-- opens a note, which is every time ttykasten (or a shell alias) opens one.
-- This colours them at once, with the tag pattern the rest of fzfkasten reads
-- tags with, in any buffer whose file is a note under `home`, however it was
-- opened. It sits just below the language server's priority, so where a
-- server colours the same text, the server has the last word.
local config = require('fzfkasten.config')

local M = {}

local ns = vim.api.nvim_create_namespace("fzfkasten-tags")
local PRIORITY = (vim.hl or vim.highlight).priorities.semantic_tokens - 1

-- marksman's tag colour, @lsp.type.enumMember, links to @constant, so linking
-- here too keeps the colour from changing when the server starts. A
-- colorscheme or `vim.api.nvim_set_hl(0, "FzfkastenNoteTag", ...)` restyles it.
--
-- The rest is a task's marks, in the colours the task list gives them, so a
-- task reads the same in the list, its preview and the note: the priority by
-- letter, `due:` by how near the day is, the stamps and the ^id faint.
local LINKS = {
    FzfkastenNoteTag = "@constant",
    FzfkastenNoteId = "Comment",
    FzfkastenNoteStamp = "Comment",
    FzfkastenNoteContext = "Identifier",
    FzfkastenPriority = "Statement",
    FzfkastenPriorityA = "DiagnosticError",
    FzfkastenPriorityB = "DiagnosticWarn",
    FzfkastenPriorityC = "DiagnosticInfo",
    FzfkastenOverdue = "Error",
    FzfkastenDueToday = "WarningMsg",
    FzfkastenDue = "Constant",
    FzfkastenDueLater = "Comment",
}

local function define_group()
    for group, link in pairs(LINKS) do
        vim.api.nvim_set_hl(0, group, { link = link, default = true })
    end
end

local function day_plus(today, days)
    local y, m, d = today:match("(%d+)-(%d+)-(%d+)")
    return os.date("%Y-%m-%d", os.time({ year = y, month = m, day = d + days, hour = 12 }))
end

--- The marks on `line` to colour, as 0-based `{ start, end_exclusive, group }`:
--- tags, the priority after a checkbox, `due:` (by how near it is to `today`,
--- YYYY-MM-DD; faint on a closed task), the other `key:value` stamps, `@context`
--- and a trailing `^id`.
function M.spans(line, today, tag_pattern)
    local out = {}
    for _, r in ipairs(M.ranges(line, tag_pattern or config.options.patterns.tag)) do
        out[#out + 1] = { r[1], r[2], "FzfkastenNoteTag" }
    end
    local box, mark = line:match("^(%s*[-*+]%s+%[(.)%]%s+)")
    local closed = mark and mark ~= " "
    if box then
        local s, letter, e = line:match("^()%((%u)%)()", #box + 1)
        if s then
            local g = ({ A = "FzfkastenPriorityA", B = "FzfkastenPriorityB", C = "FzfkastenPriorityC" })[letter]
            out[#out + 1] = { s - 1, e - 1, g or "FzfkastenPriority" }
        end
    end
    local week = day_plus(today, 7)
    for s, key, value, e in line:gmatch("()%f[%w](%a+):(%d%d%d%d%-%d%d%-%d%d[%dT:]*)()") do
        local group = "FzfkastenNoteStamp"
        if key == "due" and not closed then
            local d = value:sub(1, 10)
            group = d < today and "FzfkastenOverdue" or d == today and "FzfkastenDueToday"
                or d <= week and "FzfkastenDue" or "FzfkastenDueLater"
        end
        -- A stamp's time of day, written after a space (`done:2026-12-05 17:52`).
        local time_e = line:match("^ %d%d:%d%d()", e)
        out[#out + 1] = { s - 1, (time_e or e) - 1, group }
    end
    for s, e in line:gmatch("()%f[%w@]@[%w_-]+()") do
        local before = line:sub(s - 1, s - 1)
        if before == "" or before:match("[%s(]") then
            out[#out + 1] = { s - 1, e - 1, "FzfkastenNoteContext" }
        end
    end
    local id_s = line:match("%s()%^[%w-]+%s*$")
    if id_s then
        out[#out + 1] = { id_s - 1, #line:gsub("%s+$", ""), "FzfkastenNoteId" }
    end
    return out
end

--- Where `pattern` (a Lua pattern, `patterns.tag`) matches in `line`, as
--- 0-based `{ start, end_exclusive }` byte ranges, left to right.
function M.ranges(line, pattern)
    local out, init = {}, 1
    while true do
        local s, e = line:find(pattern, init)
        if not s then
            return out
        end
        if e >= s then
            out[#out + 1] = { s - 1, e }
        end
        init = math.max(e, s) + 1
    end
end

--- Whether `name`, a buffer's full path, is a note: under `home`, with the
--- notes' extension.
function M.is_note(name, home, extension)
    home = home:gsub("/+$", "")
    local ext = "." .. extension
    return home ~= ""
        and name:sub(1, #home + 1) == home .. "/"
        and name:sub(-#ext) == ext
end

-- A note, or a buffer that shows one under another name (the task list's
-- preview) and says so with `b:fzfkasten_note`.
local function note_buffer(buf)
    if vim.b[buf].fzfkasten_note then
        return true
    end
    local o = config.options
    return M.is_note(vim.api.nvim_buf_get_name(buf), o.home or "", o.extension or "md")
end

function M.enable()
    define_group()
    vim.api.nvim_create_autocmd("ColorScheme", {
        group = vim.api.nvim_create_augroup("fzfkasten-tags", { clear = true }),
        callback = define_group,
    })
    vim.api.nvim_set_decoration_provider(ns, {
        on_win = function(_, _, buf)
            return note_buffer(buf)
        end,
        on_line = function(_, _, buf, row)
            local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
            if not line then
                return
            end
            for _, r in ipairs(M.spans(line, os.date("%Y-%m-%d"))) do
                vim.api.nvim_buf_set_extmark(buf, ns, row, r[1], {
                    end_col = r[2],
                    hl_group = r[3],
                    ephemeral = true,
                    priority = PRIORITY,
                })
            end
        end,
    })
end

return M
