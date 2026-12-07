-- Icons for the fzfkasten keys in which-key's menu.
--
-- The plugin maps no keys of its own: you choose them. So the icons are not
-- tied to a key but to the command a key runs. Whatever key runs
-- `:FzfKastenFindNotes` gets the magnifier, under <leader>k or anywhere else.
-- Keys are read once Neovim has started, and again for each buffer whose
-- filetype brings keys of its own (lazy.nvim's `ft = "markdown"` keys).
--
-- A key whose command is not in the table below is left alone. Set
-- `which_key_icons = false` to add none.
local M = {}

-- Colours by what the command is about: finding and reading notes blue,
-- links cyan, tags purple (as #tags are drawn in a note), attachments grey,
-- days and weeks green, tasks orange.
-- Nerd Font code points, written as numbers: the glyphs themselves sit in a
-- private-use area that some editors and terminals drop on the way.
local function u(code) return vim.fn.nr2char(code) end

M.icons = {
    Panel = { icon = u(0xf09d1), color = "azure" },
    NotePanel = { icon = u(0xf09d1), color = "azure" },

    FindNotes = { icon = u(0xf002), color = "blue" },
    SearchContent = { icon = u(0xf002), color = "blue" },
    Recent = { icon = u(0xf1da), color = "blue" },
    NewNote = { icon = u(0xf044), color = "blue" },
    Read = { icon = u(0xf06e), color = "blue" },
    RenameNote = { icon = u(0xf040), color = "blue" },

    Insert = { icon = u(0xf0c1), color = "cyan" },
    InsertLineLink = { icon = u(0xf0c1), color = "cyan" },
    YankLink = { icon = u(0xf0c5), color = "cyan" },
    LinkToDaily = { icon = u(0xf0c5), color = "cyan" },
    YankEmbed = { icon = u(0xf10d), color = "cyan" },
    ShowBacklinks = { icon = u(0xf112), color = "cyan" },
    References = { icon = u(0xf112), color = "cyan" },
    ReferencesToggle = { icon = u(0xf112), color = "cyan" },
    FollowLink = { icon = u(0xf0c1), color = "cyan" },
    GotoLink = { icon = u(0xf0c1), color = "cyan" },

    Tags = { icon = u(0xf292), color = "purple" },
    SearchByTag = { icon = u(0xf292), color = "purple" },
    Topic = { icon = u(0xf02b), color = "purple" },
    TagTidy = { icon = u(0xf0d0), color = "purple" },

    Attach = { icon = u(0xf0c6), color = "grey" },
    AttachLink = { icon = u(0xf03e), color = "grey" },
    OpenAttachment = { icon = u(0xf0c6), color = "grey" },

    Daily = { icon = u(0xf073), color = "green" },
    Weekly = { icon = u(0xf133), color = "green" },
    WeekNotes = { icon = u(0xf133), color = "green" },
    Log = { icon = u(0xf02d), color = "green" },
    WeekDigest = { icon = u(0xf1ea), color = "green" },
    Agenda = { icon = u(0xf274), color = "green" },
    FindDailyNotes = { icon = u(0xf073), color = "green" },
    FindWeeklyNotes = { icon = u(0xf133), color = "green" },
    PickDailyDate = { icon = u(0xf073), color = "green" },

    Tasks = { icon = u(0xf0ae), color = "orange" },
    TaskList = { icon = u(0xf0ae), color = "orange" },
    TaskInbox = { icon = u(0xf01c), color = "orange" },
    TaskListInbox = { icon = u(0xf01c), color = "orange" },
    TaskAdd = { icon = u(0xf0e7), color = "orange" },
    TaskToggle = { icon = u(0xf14a), color = "orange" },
    TaskCancel = { icon = u(0xf05e), color = "red" },
    TaskDue = { icon = u(0xf017), color = "orange" },
    TaskUndo = { icon = u(0xf0e2), color = "yellow" },
    TaskTag = { icon = u(0xf024), color = "orange" },
    TaskMove = { icon = u(0xf047), color = "orange" },
}

local MODES = { "n", "x", "v", "i" }

-- The command a mapping runs, as the key of M.icons, or nil.
function M.command_of(map)
    local rhs = map.rhs or ""
    return rhs:match("FzfKasten(%a+)")
end

-- which-key specs for the fzfkasten keys among `maps`.
function M.specs(maps, buffer)
    local out = {}
    for _, map in ipairs(maps) do
        local name = M.command_of(map)
        local icon = name and M.icons[name]
        if icon then
            out[#out + 1] = {
                vim.fn.keytrans(map.lhs),
                mode = map.mode == " " and "n" or map.mode,
                buffer = buffer,
                icon = { icon = icon.icon, color = icon.color },
            }
        end
    end
    return out
end

local function keymaps(buffer)
    local maps = {}
    for _, mode in ipairs(MODES) do
        local list = buffer and vim.api.nvim_buf_get_keymap(buffer, mode) or vim.api.nvim_get_keymap(mode)
        for _, map in ipairs(list) do
            map.mode = map.mode ~= "" and #map.mode == 1 and map.mode or mode
            maps[#maps + 1] = map
        end
    end
    return maps
end

local done = {} -- buffers already read, and false for the global keys

local function add(buffer)
    local ok, wk = pcall(require, "which-key")
    if not ok then return end
    local specs = M.specs(keymaps(buffer), buffer)
    if #specs > 0 then
        wk.add(specs)
    end
end

function M.enable()
    local group = vim.api.nvim_create_augroup("fzfkasten-which-key", { clear = true })
    local function global()
        if done[false] then return end
        done[false] = true
        add(nil)
    end
    if vim.v.vim_did_enter == 1 then
        vim.schedule(global)
    else
        vim.api.nvim_create_autocmd("VimEnter", { group = group, once = true, callback = function() vim.schedule(global) end })
    end
    -- Keys given only to one kind of buffer are made when its filetype is
    -- set; read them just after.
    vim.api.nvim_create_autocmd("FileType", {
        group = group,
        callback = function(ev)
            vim.schedule(function()
                if done[ev.buf] or not vim.api.nvim_buf_is_valid(ev.buf) then return end
                done[ev.buf] = true
                add(ev.buf)
            end)
        end,
    })
    vim.api.nvim_create_autocmd("BufWipeout", {
        group = group,
        callback = function(ev) done[ev.buf] = nil end,
    })
end

M._test = { done = done }

return M
