-- Colours for notes only: the windows showing a note take them, other
-- windows do not, and a window that stops showing a note gives them back.

local config = require("fzfkasten.config")
local nc = require("fzfkasten.note_colors")

describe("note_colors", function()
    local home
    before_each(function()
        home = vim.fn.resolve(vim.fn.tempname())
        vim.fn.mkdir(home, "p")
        config.setup({ home = home, note_colors = { ["@markup.list.markdown"] = { fg = 0x565f89 } } })
    end)
    after_each(function()
        pcall(vim.cmd, "silent! %bwipeout!")
        vim.fn.delete(home, "rf")
    end)

    local function ns() return vim.api.nvim_get_hl_ns({ winid = 0 }) end

    it("colours a note's window, not other markdown, and gives it back", function()
        local other = vim.fn.tempname() .. ".md"
        vim.fn.writefile({ "- x" }, other)
        vim.fn.writefile({ "- x" }, home .. "/n.md")
        vim.cmd("edit " .. home .. "/n.md")
        assert.are.same(nc.ns, ns())
        assert.are.same(0x565f89, vim.api.nvim_get_hl(nc.ns, { name = "@markup.list.markdown" }).fg)
        vim.cmd("edit " .. other)
        assert.are_not.same(nc.ns, ns())
        vim.fn.delete(other)
    end)

    it("gives the language server's tag colour the tag colour", function()
        config.setup({ home = home, note_colors = { FzfkastenNoteTag = { fg = 0x7dcfff } } })
        assert.are.same(0x7dcfff, vim.api.nvim_get_hl(nc.ns, { name = "@lsp.type.enumMember.markdown" }).fg)
    end)

    it("colours fzfkasten's own buffers too", function()
        local buf = vim.api.nvim_create_buf(true, true)
        vim.api.nvim_buf_set_name(buf, "fzfkasten://tags")
        vim.api.nvim_set_current_buf(buf)
        assert.are.same(nc.ns, ns())
    end)
end)
