-- The keys that run fzfkasten's commands get an icon in which-key's menu,
-- whatever keys they are, and keys made only for one filetype get theirs
-- in that buffer.

local config = require("fzfkasten.config")
local wk_icons = require("fzfkasten.which_key")

describe("which-key icons", function()
    local home, added
    before_each(function()
        home = vim.fn.tempname()
        vim.fn.mkdir(home, "p")
        added = {}
        package.loaded["which-key"] = {
            add = function(specs)
                for _, s in ipairs(specs) do added[#added + 1] = s end
            end,
        }
    end)
    after_each(function()
        package.loaded["which-key"] = nil
        pcall(vim.keymap.del, "n", "<leader>zf")
        pcall(vim.keymap.del, "n", "<leader>zz")
        pcall(vim.keymap.del, "x", "<leader>zx")
        vim.fn.delete(home, "rf")
    end)

    local function find(lhs)
        for _, s in ipairs(added) do
            if s[1] == vim.fn.keytrans((lhs:gsub("<leader>", " "))) then return s end
        end
    end

    vim.g.mapleader = " "

    it("gives each fzfkasten key the icon of its command, and leaves other keys alone", function()
        vim.keymap.set("n", "<leader>zf", "<cmd>FzfKastenFindNotes<CR>")
        vim.keymap.set("x", "<leader>zx", ":FzfKastenTaskToggle<CR>")
        vim.keymap.set("n", "<leader>zz", "<cmd>echo 1<CR>")
        config.setup({ home = home })
        -- setup() runs while Neovim starts; the keys are read once it has.
        vim.api.nvim_exec_autocmds("VimEnter", {})
        vim.wait(200, function() return #added > 0 end)

        local f = find("<leader>zf")
        assert.is_truthy(f)
        assert.are.same(wk_icons.icons.FindNotes, f.icon)
        assert.are.same("n", f.mode)
        local x = find("<leader>zx")
        assert.is_truthy(x)
        assert.are.same("x", x.mode)
        assert.are.same(wk_icons.icons.TaskToggle, x.icon)
        assert.is_nil(find("<leader>zz"))
    end)

    it("reads a buffer's own keys once its filetype is set", function()
        config.setup({ home = home })
        local buf = vim.api.nvim_create_buf(true, false)
        vim.api.nvim_set_current_buf(buf)
        vim.keymap.set("n", "<leader>za", "<cmd>FzfKastenAttach<CR>", { buffer = buf })
        vim.bo[buf].filetype = "markdown"
        assert.is_true(vim.wait(500, function() return find("<leader>za") ~= nil end))
        local a = find("<leader>za")
        assert.are.same(buf, a.buffer)
        assert.are.same(wk_icons.icons.Attach, a.icon)
        vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("adds none when turned off", function()
        vim.keymap.set("n", "<leader>zf", "<cmd>FzfKastenFindNotes<CR>")
        wk_icons._test.done[false] = nil
        config.setup({ home = home, which_key_icons = false })
        vim.api.nvim_exec_autocmds("VimEnter", {})
        vim.wait(100)
        assert.is_nil(find("<leader>zf"))
    end)
end)
