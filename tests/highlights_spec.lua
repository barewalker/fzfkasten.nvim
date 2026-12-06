-- Colours given in `highlights` are set, and set again after a colorscheme
-- clears them.

local config = require("fzfkasten.config")

describe("highlights", function()
    local home
    before_each(function()
        home = vim.fn.tempname()
        vim.fn.mkdir(home, "p")
    end)
    after_each(function() vim.fn.delete(home, "rf") end)

    local function fg(group)
        return vim.api.nvim_get_hl(0, { name = group, link = false }).fg
    end

    it("sets them over the defaults, and again after :colorscheme", function()
        config.setup({ home = home, highlights = { FzfkastenNoteTag = { fg = 0x123456 } } })
        assert.are.same(0x123456, fg("FzfkastenNoteTag"))
        vim.cmd("colorscheme default")
        assert.are.same(0x123456, fg("FzfkastenNoteTag"))
    end)
end)
