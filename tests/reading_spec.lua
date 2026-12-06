-- A note read whole: its own lines and what refers to it, in one buffer.
--
-- What has to hold: the cursor goes from the note's lines into its references
-- in one buffer; <CR> opens a line where it is written, the note's own lines in
-- the note; coming back lays the buffer out again from what the note now says;
-- and the note itself is never written.

local config = require("fzfkasten.config")
local refs = require("fzfkasten.references")
local reading = require("fzfkasten.reading")

local home

local function setup()
    home = vim.fn.resolve(vim.fn.tempname())
    vim.fn.mkdir(home, "p")
    config.setup({ home = home })
    for k in pairs(refs._test.cache) do refs._test.cache[k] = nil end
    refs._test.state.sections = { notes = false, linked = false, unlinked = true }
    refs._test.state.groups = {}
end

local function cleanup()
    -- A search still running would put its answer in the next test's cache.
    vim.wait(3000, function() return next(refs._test.running) == nil end)
    pcall(vim.cmd, "silent! only")
    pcall(vim.cmd, "silent! %bwipeout!")
    if home then
        vim.fn.delete(home, "rf")
        home = nil
    end
end

local function note(name, lines)
    local full = home .. "/" .. name
    vim.fn.mkdir(vim.fn.fnamemodify(full, ":h"), "p")
    vim.fn.writefile(lines, full)
    return full
end

local function shown()
    return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function line_of(text)
    for i, l in ipairs(shown()) do
        if l:find(text, 1, true) then return i end
    end
end

local function settle(name)
    vim.wait(3000, function() return refs._test.cache[name] ~= nil end)
    vim.wait(50)
end

describe("reading a note whole", function()
    before_each(setup)
    after_each(cleanup)

    it("lays the note's lines and its references out in one buffer", function()
        local own = note("Globex.md", { "# Globex", "Summary by hand" })
        note("acme.md", { "Acme opening line", "", "# Tag", "#globex" })
        note("lognote/2026-12-03.md", { "# Log", "- 08:30 #globex weeding", "  - 3 h by the pond" })
        assert.is_true(reading.open(own))
        settle("Globex")
        assert.are.same("fzfkasten://read/Globex", vim.api.nvim_buf_get_name(0))
        assert.is_not_nil(line_of("Summary by hand"))
        assert.is_not_nil(line_of("Notes tagged (1)"))
        assert.is_not_nil(line_of("Acme opening line"))
        assert.is_true(line_of("- 3 h by the pond") > line_of("Summary by hand"))
        assert.is_false(vim.bo.modifiable)
        assert.is_true(vim.bo.buflisted)
    end)

    it("opens a reference where it is written, and the note's own line in the note", function()
        local own = note("Globex.md", { "# Globex", "Summary by hand" })
        local log = note("lognote/2026-12-03.md", { "# Log", "- 08:30 #globex weeding" })
        reading.open(own)
        settle("Globex")
        vim.api.nvim_win_set_cursor(0, { line_of("08:30 #globex weeding"), 0 })
        vim.cmd("execute \"normal \\<CR>\"")
        assert.are.same(log, vim.api.nvim_buf_get_name(0))
        assert.are.same(2, vim.fn.line("."))
        reading.open(own)
        vim.api.nvim_win_set_cursor(0, { line_of("Summary by hand"), 0 })
        vim.cmd("execute \"normal \\<CR>\"")
        assert.are.same(own, vim.api.nvim_buf_get_name(0))
        assert.are.same(2, vim.fn.line("."))
    end)

    it("shows what the note says now when you come back to it", function()
        local own = note("Globex.md", { "# Globex", "Summary by hand" })
        note("lognote/2026-12-03.md", { "- #globex weeding" })
        reading.open(own)
        settle("Globex")
        local read_buf = vim.api.nvim_get_current_buf()
        vim.api.nvim_win_set_cursor(0, { line_of("Summary by hand"), 0 })
        vim.cmd("execute \"normal \\<CR>\"")
        vim.api.nvim_buf_set_lines(0, -1, -1, false, { "A line written just now" })
        vim.api.nvim_set_current_buf(read_buf)
        vim.wait(500, function() return line_of("A line written just now") ~= nil end)
        assert.is_not_nil(line_of("A line written just now"))
        assert.is_not_nil(line_of("#globex weeding"))
        -- The note on disk is as it was: nothing was written to it.
        assert.are.same({ "# Globex", "Summary by hand" }, vim.fn.readfile(own))
    end)

    it("leaves L to the buffer list: <S-l> is L, and a bufferline goes to the next buffer with it", function()
        local own = note("Globex.md", { "# Globex" })
        reading.open(own)
        assert.are.same("", vim.fn.maparg("L", "n"))
        assert.is_truthy(vim.fn.maparg("gl", "n"):len() > 0 or vim.fn.maparg("gl", "n", false, true).callback ~= nil)
    end)

    it("draws the references as they are drawn under the note", function()
        local own = note("Globex.md", { "# Globex" })
        note("lognote/2026-12-03.md", { "- #globex weeding", "  - 3 h by the pond" })
        reading.open(own)
        settle("Globex")
        assert.is_not_nil(line_of("── ▾ Linked references (1) ──"))
        assert.is_not_nil(line_of("     2026-12-03"))
        assert.is_not_nil(line_of("     ▎ - #globex weeding"))
        assert.is_not_nil(line_of("     ▎   - 3 h by the pond"))
        -- What the lines say about it, above.
        assert.is_not_nil(line_of("Globex — 1 line in 1 note · 2026-12-03"))
    end)

    it("t tags a mention, gl links one, u puts the line back", function()
        local own = note("Globex.md", { "# Globex" })
        local a = note("a.md", { "mail about globex" })
        local b = note("b.md", { "call globex" })
        refs._test.state.sections.unlinked = false
        reading.open(own)
        settle("Globex")
        vim.api.nvim_win_set_cursor(0, { line_of("mail about globex"), 0 })
        vim.api.nvim_feedkeys("t", "x", false)
        assert.are.same({ "mail about globex #Globex" }, vim.fn.readfile(a))
        vim.wait(3000, function() return line_of("call globex") ~= nil and line_of("mail about globex #Globex") ~= nil end)
        vim.api.nvim_feedkeys("u", "x", false)
        assert.are.same({ "mail about globex" }, vim.fn.readfile(a))
        vim.wait(3000, function() return line_of("call globex") ~= nil end)
        vim.api.nvim_win_set_cursor(0, { line_of("call globex"), 0 })
        vim.api.nvim_feedkeys("gl", "x", false)
        assert.are.same({ "call [[Globex|globex]]" }, vim.fn.readfile(b))
    end)

    it("lists every mention, however many are drawn under the note", function()
        config.options.references.max_unlinked = 2
        local own = note("Globex.md", { "# Globex" })
        for i = 1, 5 do note(("n%d.md"):format(i), { "globex " .. i }) end
        refs._test.state.sections.unlinked = false
        reading.open(own)
        settle("Globex")
        for i = 1, 5 do assert.is_not_nil(line_of("▎ globex " .. i), table.concat(shown(), "\n")) end
        local virt = {}
        for _, v in ipairs(refs.virt_lines(refs.model("Globex"), 200)) do
            local t = ""
            for _, c in ipairs(v) do t = t .. c[1] end
            virt[#virt + 1] = t
        end
        local text = table.concat(virt, "\n")
        assert.is_truthy(text:find("… 3 more", 1, true), text)
    end)

    it("offers to make the note when the tag has none", function()
        note("lognote/2026-12-03.md", { "- #initech weeding" })
        reading.open_tag("initech")
        settle("initech")
        assert.is_not_nil(line_of("No note initech yet"))
        assert.is_not_nil(line_of("▎ - #initech weeding"))
        vim.api.nvim_win_set_cursor(0, { line_of("No note initech yet"), 0 })
        vim.cmd("execute \"normal \\<CR>\"")
        assert.are.same(home .. "/initech.md", vim.api.nvim_buf_get_name(0))
    end)

    it("is where gf on a tag leads when the tag has a note", function()
        local own = note("Globex.md", { "# Globex" })
        note("lognote/2026-12-03.md", { "- #globex weeding" })
        assert.is_true(require("fzfkasten.topics").follow("globex"))
        assert.are.same("fzfkasten://read/Globex", vim.api.nvim_buf_get_name(0))
        assert.is_truthy(own)
    end)
end)
