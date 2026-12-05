-- Linking to a line of another note from where you are writing.
--
-- What has to hold: the id goes onto the line that was picked and nowhere else;
-- a line already carrying one keeps it; a line changed since it was listed is
-- left alone; and a note open here is changed through its buffer, so edits not
-- yet saved there survive.

local config = require("fzfkasten.config")
local pickers = require("fzfkasten.pickers")

local home

local function setup(opts)
    home = vim.fn.resolve(vim.fn.tempname())
    vim.fn.mkdir(home, "p")
    config.setup(vim.tbl_deep_extend("force", { home = home }, opts or {}))
end

local function cleanup()
    pcall(vim.cmd, "silent! %bwipeout!")
    if home then
        vim.fn.delete(home, "rf")
        home = nil
    end
end

local function note(name, lines)
    local full = home .. "/" .. name
    vim.fn.writefile(lines, full)
    return full
end

describe("line_link", function()
    before_each(function() setup() end)
    after_each(cleanup)

    it("mints an id on the picked line of a note not open, and links to it", function()
        local path = note("minutes.md", { "# Minutes", "- budget agreed" })
        local text = pickers.line_link(path, 2, "- budget agreed")
        local lines = vim.fn.readfile(path)
        local id = lines[2]:match("%^(%w+)$")
        assert.is_not_nil(id)
        assert.are.same("# Minutes", lines[1])
        assert.are.same("[[minutes#^" .. id .. "]]", text)
    end)

    it("reuses an id the line already carries, writing nothing", function()
        local path = note("minutes.md", { "- budget agreed ^abc123" })
        local before = vim.fn.getftime(path)
        assert.are.same("[[minutes#^abc123]]", pickers.line_link(path, 1, "- budget agreed ^abc123"))
        assert.are.same({ "- budget agreed ^abc123" }, vim.fn.readfile(path))
        assert.are.same(before, vim.fn.getftime(path))
    end)

    it("makes an embed when asked", function()
        local path = note("minutes.md", { "- budget agreed ^abc123" })
        assert.are.same("![[minutes#^abc123]]", pickers.line_link(path, 1, nil, true))
    end)

    it("leaves a line alone that changed since it was listed", function()
        local path = note("minutes.md", { "- budget agreed, then revised" })
        local text, why = pickers.line_link(path, 1, "- budget agreed")
        assert.is_nil(text)
        assert.truthy(why:find("changed"))
        assert.are.same({ "- budget agreed, then revised" }, vim.fn.readfile(path))
    end)

    it("goes through the buffer of a note open here, keeping its unsaved edits", function()
        local path = note("minutes.md", { "- budget agreed" })
        vim.cmd("edit " .. vim.fn.fnameescape(path))
        vim.api.nvim_buf_set_lines(0, 0, 0, false, { "unsaved line" })
        local text = pickers.line_link(path, 2, nil)
        local buf = vim.api.nvim_buf_get_lines(0, 0, -1, false)
        assert.are.same("unsaved line", buf[1])
        local id = buf[2]:match("%^(%w+)$")
        assert.are.same("[[minutes#^" .. id .. "]]", text)
        -- Unsaved before, so it is left unsaved: writing it would save the
        -- user's edits for them.
        assert.are.same({ "- budget agreed" }, vim.fn.readfile(path))
        assert.is_true(vim.bo.modified)
    end)

    it("writes a buffer that had nothing unsaved, so the id is on disk", function()
        local path = note("minutes.md", { "- budget agreed" })
        vim.cmd("edit " .. vim.fn.fnameescape(path))
        pickers.line_link(path, 1, nil)
        assert.truthy(vim.fn.readfile(path)[1]:match("%^%w+$"))
        assert.is_false(vim.bo.modified)
    end)

    it("carries the line's text when block_id.alias is on", function()
        setup({ block_id = { alias = true } })
        local path = note("minutes.md", { "- budget agreed #todo ^abc123" })
        assert.are.same("[[minutes#^abc123|budget agreed]]", pickers.line_link(path, 1, nil))
    end)
end)
