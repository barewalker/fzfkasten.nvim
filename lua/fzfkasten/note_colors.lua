-- Colours of their own for the windows showing notes.
--
-- A note is markdown, so it takes the colorscheme's markdown colours, and a
-- change there changes every README too. `note_colors` gives notes their own:
-- groups set in a highlight namespace that only the windows showing a note (or
-- one of fzfkasten's own buffers) use. A group not named there falls through
-- to the colorscheme, so this is a few changes over it, not a scheme to write
-- whole.
local config = require('fzfkasten.config')

local M = {}

local ns = vim.api.nvim_create_namespace("fzfkasten-note-colors")
M.ns = ns

local function colours()
    return config.options.note_colors or {}
end

--- Whether `buf` gets the notes' colours: a note under `home`, a buffer that
--- shows one under another name (`b:fzfkasten_note`), or one of fzfkasten's
--- own (`fzfkasten://...`).
function M.wanted(buf)
    if not vim.api.nvim_buf_is_valid(buf) then
        return false
    end
    if vim.b[buf].fzfkasten_note then
        return true
    end
    local name = vim.api.nvim_buf_get_name(buf)
    if name:match("^fzfkasten:") then
        return true
    end
    local o = config.options
    return require('fzfkasten.tag_highlight').is_note(name, o.home or "", o.extension or "md")
end

-- The tag colour is drawn twice: by fzfkasten from the first redraw, and by
-- a markdown language server (marksman) over it once it has read the notes.
-- Named once, it is the colour of both.
local MIRROR = { FzfkastenNoteTag = "@lsp.type.enumMember.markdown" }

local function define()
    local all = vim.deepcopy(colours())
    for ours, theirs in pairs(MIRROR) do
        if all[ours] and all[theirs] == nil then
            all[theirs] = all[ours]
        end
    end
    for group, spec in pairs(all) do
        if type(group) == "string" and type(spec) == "table" then
            pcall(vim.api.nvim_set_hl, ns, group, spec)
        end
    end
end

--- Give `win` the notes' colours if it shows a note, and take them away if it
--- has them and no longer does.
function M.apply(win)
    win = win or vim.api.nvim_get_current_win()
    if not vim.api.nvim_win_is_valid(win) then
        return
    end
    local current = vim.api.nvim_get_hl_ns({ winid = win })
    if M.wanted(vim.api.nvim_win_get_buf(win)) then
        if current ~= ns then
            vim.api.nvim_win_set_hl_ns(win, ns)
        end
    elseif current == ns then
        vim.api.nvim_win_set_hl_ns(win, 0)
    end
end

function M.enable()
    local group = vim.api.nvim_create_augroup("fzfkasten-note-colors", { clear = true })
    if vim.tbl_isempty(colours()) then
        return
    end
    define()
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = define })
    vim.api.nvim_create_autocmd({ "BufWinEnter", "BufEnter", "WinEnter", "FileType" }, {
        group = group,
        callback = function() M.apply() end,
    })
    for _, win in ipairs(vim.api.nvim_list_wins()) do
        M.apply(win)
    end
end

return M
