-- What refers to a note, drawn under it and opened with the fold keys.
--
-- What has to hold: a link is told from a mention the way every other part of
-- the plugin tells it; a line comes with the list items it sits under; what is
-- folded inside the opened buffer is what is drawn under the note; and linking
-- a mention writes the line it was found on and no other.

local config = require("fzfkasten.config")
local refs = require("fzfkasten.references")

local home

local function setup(opts)
    home = vim.fn.resolve(vim.fn.tempname())
    vim.fn.mkdir(home, "p")
    config.setup(vim.tbl_deep_extend("force", { home = home }, opts or {}))
    for k in pairs(refs._test.cache) do refs._test.cache[k] = nil end
    refs._test.state.sections = { linked = false, unlinked = true }
    refs._test.state.groups = {}
end

local function cleanup()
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

-- The text drawn under the current buffer, one string per virtual line.
local function drawn()
    local out = {}
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, refs._test.ns, 0, -1, { details = true })) do
        for _, virt in ipairs(m[4].virt_lines or {}) do
            local text = ""
            for _, chunk in ipairs(virt) do
                text = text .. chunk[1]
            end
            out[#out + 1] = text
        end
    end
    return out
end

local function open(path)
    vim.cmd("edit " .. vim.fn.fnameescape(path))
end

-- Wait for the search the opening started, and for what it draws.
local function settle()
    local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t:r")
    vim.wait(3000, function() return refs._test.cache[name] ~= nil end)
    vim.wait(50)
end

local function has(list, needle)
    for _, s in ipairs(list) do
        if s:find(needle, 1, true) then return true end
    end
    return false
end

describe("telling a link from a mention", function()
    before_each(function() setup() end)
    after_each(cleanup)

    it("reads every way of writing a link to the note, and only those", function()
        assert.is_true(refs.links_to("see [[Atlas]]", "Atlas"))
        assert.is_true(refs.links_to("see [[Atlas|the tester]]", "Atlas"))
        assert.is_true(refs.links_to("see [[Atlas#Results]]", "Atlas"))
        assert.is_true(refs.links_to("see [[dir/Atlas]]", "Atlas"))
        assert.is_true(refs.links_to("see [[Atlas.md]]", "Atlas"))
        assert.is_true(refs.links_to("see ![[Atlas#^ab12cd]]", "Atlas"))
        assert.is_false(refs.links_to("see [[Atlas-old]]", "Atlas"))
        assert.is_false(refs.links_to("see Atlas", "Atlas"))
    end)

    it("finds a mention as a word, in any case, and not inside a link", function()
        assert.are.same({ { 5, 9 } }, refs.mentions("the atlas demo", "Atlas"))
        assert.are.same({}, refs.mentions("B120 is another", "B12"))
        assert.are.same({ { 1, 3 } }, refs.mentions("B12 visit", "B12"))
        assert.are.same({}, refs.mentions("[[Atlas-old]] only", "Atlas"))
        assert.are.same({ { 15, 19 } }, refs.mentions("[[Atlas-old]] Atlas", "Atlas"))
    end)

    it("does not take the name in a #tag for a mention, which L would break", function()
        assert.are.same({}, refs.mentions("08:30 #atlas weeding", "Atlas"))
        assert.are.same({}, refs.mentions("#Atlas-2026 plan", "Atlas"))
        assert.are.same({ { 8, 12 } }, refs.mentions("#demo, atlas again", "Atlas"))
    end)

    it("finds a Japanese name wherever it is written", function()
        local s = "今日は会議でした"
        assert.are.same(1, #refs.mentions(s, "会議"))
    end)
end)

describe("the context of a line", function()
    before_each(function() setup() end)
    after_each(cleanup)

    it("brings the items it is nested under and those nested under it", function()
        local lines = {
            "# Heading",
            "- trip",
            "  - prepare",
            "    - bring [[Atlas]]",
            "      - spare heater",
            "  - book a room",
        }
        local parents, last = refs.context(lines, 4)
        assert.are.same({ 1, 2, 3 }, parents)
        assert.are.same(5, last)
    end)

    it("stops at a heading, and takes it", function()
        local lines = { "- outer", "## Section", "  - [[Atlas]]" }
        local parents = refs.context(lines, 3)
        assert.are.same({ 2 }, parents)
    end)

    it("takes the heading over a line written straight under it", function()
        local lines = { "# Project", "", "- [[Atlas]]" }
        assert.are.same({ 1 }, (refs.context(lines, 3)))
    end)

    it("caps what comes along under it", function()
        local lines = { "- [[Atlas]]", "  - a", "  - b", "  - c" }
        local _, last = refs.context(lines, 1, 2)
        assert.are.same(3, last)
    end)
end)

describe("building the rows", function()
    before_each(function() setup() end)
    after_each(cleanup)

    it("leaves the note itself out, and puts the newest note first", function()
        local files = {
            ["2026-01-01 old.md"] = { "- [[Atlas]] early" },
            ["2026-11-18 new.md"] = { "- [[Atlas]] late" },
            ["Atlas.md"] = { "[[Atlas]] myself" },
        }
        local hits = {
            { rel = "2026-01-01 old.md", lnum = 1, text = files["2026-01-01 old.md"][1] },
            { rel = "2026-11-18 new.md", lnum = 1, text = files["2026-11-18 new.md"][1] },
            { rel = "Atlas.md", lnum = 1, text = files["Atlas.md"][1] },
        }
        local model = refs.build("Atlas", "Atlas.md", hits, function(rel) return files[rel] end)
        assert.are.same(2, model.linked)
        local groups = {}
        for _, row in ipairs(model.rows) do
            if row.kind == "group" then groups[#groups + 1] = row.text end
        end
        assert.are.same({ "2026-11-18 new", "2026-01-01 old" }, groups)
    end)

    it("leaves the mentions of a note named by a date alone out", function()
        local hits = { { rel = "active.md", lnum = 1, text = "- [ ] spec #todo due:2026-12-06" } }
        local read = function() return { hits[1].text } end
        assert.are.same(0, refs.build("2026-12-06", nil, hits, read).unlinked)
        assert.are.same(0, refs.build("2026-W49", nil,
            { { rel = "a.md", lnum = 1, text = "done in 2026-W49" } }, read).unlinked)
        -- A name that only starts with a date is still a name.
        assert.are.same(1, refs.build("2026-11-18 visit", nil,
            { { rel = "a.md", lnum = 1, text = "see 2026-11-18 visit notes" } }, read).unlinked)
    end)

    -- rg's hits for a name are every line holding it: build them from files.
    local function from(files, name)
        local hits = {}
        for rel, lines in pairs(files) do
            for lnum, text in ipairs(lines) do
                if text:lower():find(name:lower(), 1, true) then
                    hits[#hits + 1] = { rel = rel, lnum = lnum, text = text }
                end
            end
        end
        return refs.build(name, name .. ".md", hits, function(rel) return files[rel] end)
    end
    local function groups(model, section)
        local out, current = {}, nil
        for _, row in ipairs(model.rows) do
            if row.kind == "section" then current = row.key end
            if row.kind == "group" and current == section then out[#out + 1] = row.text end
        end
        table.sort(out)
        return out
    end

    it("takes a line tagged with the name as a reference, and a #tag-name or a word in a tag not", function()
        local model = from({
            ["2026-12-03.md"] = { "08:30 #Atlas weeding #globex" },
            ["2026-12-04.md"] = { "09:00 #Atlas-lab tidy", "10:00 #atlas demo" },
        }, "Atlas")
        assert.are.same(2, model.linked)
        assert.are.same({ "2026-12-03", "2026-12-04" }, groups(model, "linked"))
        assert.are.same(0, model.unlinked)
    end)

    it("lists a note tagged as a whole once, by name, apart from the tagged lines", function()
        local model = from({
            ["globex.md"] = { "# globex", "Seeds and tools for the vegetable beds.", "", "# Tag", "#Atlas #garden" },
            ["acme.md"] = { "---", "title: acme", "tags: [Atlas, demo]", "---", "Acme notes" },
            ["initech.md"] = { "---", "tags:", "  - other", "  - atlas", "---", "Initech" },
            ["2026-12-03.md"] = { "08:30 #Atlas weeding" },
            ["Atlas.md"] = { "# Atlas", "#Atlas" },
        }, "Atlas")
        assert.are.same(3, model.notes)
        assert.are.same({ "acme", "globex", "initech" }, groups(model, "notes"))
        assert.are.same({ "2026-12-03" }, groups(model, "linked"))
        -- The note's opening line comes along, past the title and the tags.
        local shown = {}
        for _, row in ipairs(model.rows) do
            if row.kind == "line" and row.rel == "globex.md" then shown[#shown + 1] = row.text end
        end
        assert.are.same({ "Seeds and tools for the vegetable beds." }, shown)
    end)

    it("takes a line of tags in a daily for the day's line, unless under a Tag heading", function()
        local daily = { "# 2026-12-03", "#Atlas", "- weeding 3 h" }
        assert.is_false(refs.note_tag(daily, 2, "Atlas", "lognote/2026-12-03.md"))
        assert.is_true(refs.note_tag({ "# log", "", "# Tag", "#Atlas" }, 4, "Atlas", "2026-W49.md"))
        -- A note whose name only starts with a date is a note on a subject.
        assert.is_true(refs.note_tag({ "# visit", "#Atlas" }, 2, "Atlas", "2026-11-18 visit.md"))
    end)

    it("does not take a list item outside the frontmatter for a note's tags", function()
        assert.is_false(refs.note_tag({ "# x", "tags:", "- atlas" }, 3, "Atlas"))
        assert.is_false(refs.note_tag({ "---", "tags: [a]", "author:", "  - atlas", "---" }, 4, "Atlas"))
        assert.is_true(refs.note_tag({ "---", "tags: atlas", "---" }, 2, "Atlas"))
    end)

    it("leaves the mentions of a short name out", function()
        local hits = { { rel = "a.md", lnum = 1, text = "AB is here" } }
        local model = refs.build("AB", nil, hits, function() return { "AB is here" } end)
        assert.are.same(0, model.unlinked)
    end)
end)

describe("under the note", function()
    before_each(function() setup() end)
    after_each(cleanup)

    it("draws the lines that link here, with their context, and counts the mentions", function()
        local target = note("Atlas.md", { "# Atlas", "body" })
        note("2026-11-18 visit.md", { "- demo", "  - bring [[Atlas]] cover", "    - spare heater" })
        note("other.md", { "the Atlas was mentioned" })
        open(target)
        settle()
        local d = drawn()
        assert.is_true(has(d, "Linked references (1)"), vim.inspect(d))
        assert.is_true(has(d, "2026-11-18 visit"))
        assert.is_true(has(d, "- demo"))
        assert.is_true(has(d, "bring [[Atlas]] cover"))
        assert.is_true(has(d, "spare heater"))
        -- Mentions start folded: counted, not listed.
        assert.is_true(has(d, "▸ Unlinked mentions (1)"), vim.inspect(d))
        assert.is_false(has(d, "the Atlas was mentioned"))
    end)

    it("draws nothing for a note nothing refers to", function()
        local target = note("lonely.md", { "alone" })
        open(target)
        settle()
        assert.are.same({}, drawn())
    end)

    it("folds with zM and unfolds with zR, as the note's own folds do", function()
        local target = note("Atlas.md", { "body" })
        note("a.md", { "- [[Atlas]] here" })
        open(target)
        settle()
        vim.cmd("normal zM")
        local d = drawn()
        assert.is_true(has(d, "▸ Linked references (1)"), vim.inspect(d))
        assert.is_false(has(d, "[[Atlas]] here"))
        vim.cmd("normal zR")
        d = drawn()
        assert.is_true(has(d, "[[Atlas]] here"))
        assert.is_true(has(d, "▾ Unlinked") or not has(d, "Unlinked"))
    end)
end)

describe("the hint at their top", function()
    after_each(function()
        pcall(vim.keymap.del, "n", "<leader>xv")
        cleanup()
    end)

    it("names zj and the key mapped to read the note whole, or the command", function()
        setup()
        assert.is_truthy(refs.hint():find("zj", 1, true))
        assert.is_truthy(refs.hint():find(":FzfKastenRead", 1, true))
        vim.g.mapleader = " "
        vim.keymap.set("n", "<leader>xv", "<cmd>FzfKastenRead<CR>")
        assert.is_truthy(refs.hint():find("<Space>xv", 1, true), refs.hint())
        setup({ references = { hint = false } })
        assert.is_nil(refs.hint())
        local target = note("Atlas.md", { "only line" })
        note("a.md", { "- [[Atlas]] here" })
        open(target)
        settle()
        assert.is_false(has(drawn(), "zj"))
    end)
end)

describe("going down into the references", function()
    before_each(function() setup() end)
    after_each(cleanup)

    it("zj below the last fold opens them under the note, and zk at the top comes back", function()
        local target = note("Atlas.md", { "only line" })
        note("a.md", { "- [[Atlas]] here" })
        open(target)
        settle()
        local note_win = vim.api.nvim_get_current_win()
        vim.cmd("normal zj")
        assert.are_not.equal(note_win, vim.api.nvim_get_current_win())
        assert.are.same("fzfkasten-references", vim.bo.filetype)
        -- Part of the note's tab, not a tab of its own.
        assert.is_false(vim.bo.buflisted)
        assert.are.same("Linked references (1)", vim.fn.getline(1))
        -- While it is open, nothing is drawn twice under the note.
        assert.are.same(0, #vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(note_win), refs._test.ns, 0, -1, {}))
        vim.cmd("normal zk")
        assert.are.equal(note_win, vim.api.nvim_get_current_win())
        assert.are.same(1, #vim.api.nvim_list_wins())
        vim.wait(50)
        assert.is_true(has(drawn(), "[[Atlas]] here"))
    end)

    it("draws them under the note again when their window went on to another buffer", function()
        local target = note("Atlas.md", { "only line" })
        local other = note("b.md", { "other" })
        note("a.md", { "- [[Atlas]] here" })
        open(target)
        settle()
        refs.enter()
        -- The references' window shows something else; nothing closed it.
        vim.cmd("edit " .. vim.fn.fnameescape(other))
        vim.cmd("only")
        vim.cmd("buffer " .. vim.fn.bufnr(target))
        vim.wait(100)
        assert.is_true(has(drawn(), "[[Atlas]] here"), vim.inspect(drawn()))
    end)

    it("going on to another buffer from them closes the split, that buffer shown where the note was", function()
        local target = note("Atlas.md", { "only line" })
        local other = note("b.md", { "other" })
        note("a.md", { "- [[Atlas]] here" })
        vim.cmd("edit " .. vim.fn.fnameescape(other))
        open(target)
        settle()
        assert.is_true(refs.enter())
        assert.are.same(2, #vim.api.nvim_list_wins())
        vim.cmd("buffer " .. vim.fn.bufnr(other)) -- what a bufferline's next buffer does
        vim.wait(200, function() return #vim.api.nvim_list_wins() == 1 end)
        assert.are.same(1, #vim.api.nvim_list_wins())
        assert.are.same(other, vim.api.nvim_buf_get_name(0))
    end)

    describe("go with the note", function()
        local target, other
        local function wins() return #vim.api.nvim_list_wins() end
        local function back()
            vim.cmd("buffer " .. vim.fn.bufnr(target))
            vim.wait(300, function() return wins() == 2 end)
        end
        before_each(function()
            target = note("Atlas.md", { "only line" })
            other = note("b.md", { "other" })
            note("a.md", { "- [[Atlas]] here", "- [[Atlas]] there" })
            vim.cmd("edit " .. vim.fn.fnameescape(other))
            open(target)
            settle()
        end)
        after_each(function() pcall(vim.keymap.del, "n", "<S-l>") end)

        it("put away when the note's window goes elsewhere, back as they were with the note", function()
            local note_win = vim.api.nvim_get_current_win()
            refs.enter()
            vim.api.nvim_win_set_height(0, 4)
            vim.api.nvim_win_set_cursor(0, { 3, 0 })
            vim.api.nvim_set_current_win(note_win)
            vim.cmd("buffer " .. vim.fn.bufnr(other))
            vim.wait(200, function() return wins() == 1 end)
            assert.are.same(1, wins())
            back()
            assert.are.same(2, wins())
            -- The cursor back in the note's window, where it was.
            assert.are.same(note_win, vim.api.nvim_get_current_win())
            local view = refs._test.views[vim.api.nvim_get_current_buf()]
            assert.are.same(4, vim.api.nvim_win_get_height(view.win))
            assert.are.same(3, vim.api.nvim_win_get_cursor(view.win)[1])
        end)

        it("forgotten when closed by hand", function()
            refs.enter()
            vim.cmd("normal q")
            vim.cmd("buffer " .. vim.fn.bufnr(other))
            vim.cmd("buffer " .. vim.fn.bufnr(target))
            vim.wait(200)
            assert.are.same(1, wins())
        end)

        it("put away when a row is opened, back on that row with the note", function()
            refs.enter()
            vim.api.nvim_win_set_cursor(0, { 4, 0 }) -- "- [[Atlas]] there"
            vim.cmd("execute \"normal \\<CR>\"")
            assert.are.same(1, wins())
            assert.is_truthy(vim.api.nvim_buf_get_name(0):find("a.md", 1, true))
            back()
            assert.are.same("fzfkasten-references", vim.bo.filetype)
            assert.are.same(4, vim.fn.line("."))
        end)

        it("passes the keys that go to another buffer to the note's window", function()
            -- As a bufferline's next buffer: from a buffer not in the list,
            -- it does not know where it is and does nothing.
            vim.keymap.set("n", "<S-l>", function()
                if vim.bo.buflisted then vim.cmd("bnext") end
            end)
            refs.enter()
            assert.are.same("fzfkasten-references", vim.bo.filetype)
            vim.api.nvim_feedkeys(vim.keycode("<S-l>"), "x", false)
            vim.wait(200, function() return wins() == 1 end)
            assert.are.same(1, wins())
            assert.are_not.same(target, vim.api.nvim_buf_get_name(0))
            back()
            assert.are.same("fzfkasten-references", vim.bo.filetype)
        end)
    end)

    it("sets its window's options for itself alone, leaving the global ones", function()
        vim.go.foldmethod, vim.go.foldminlines, vim.go.number, vim.go.wrap = "manual", 1, true, true
        local before = { vim.go.foldmethod, vim.go.foldminlines, vim.go.number, vim.go.wrap }
        -- A buffer folded by treesitter, then wiped: setting foldminlines
        -- globally made the treesitter fold code look at it again, and fail.
        local folded = note("c.md", { "# c", "text" })
        vim.cmd("edit " .. vim.fn.fnameescape(folded))
        pcall(function()
            vim.wo[0][0].foldmethod = "expr"
            vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
            vim.treesitter.start(0, "markdown")
            vim.fn.foldlevel(1)
        end)
        local target = note("Atlas.md", { "only line" })
        note("a.md", { "- [[Atlas]] here" })
        open(target)
        vim.cmd("bwipeout! " .. vim.fn.bufnr(folded))
        settle()
        assert.is_true(refs.enter())
        assert.are.same(before, { vim.go.foldmethod, vim.go.foldminlines, vim.go.number, vim.go.wrap })
    end)

    it("draws under the note what was folded inside", function()
        local target = note("Atlas.md", { "only line" })
        note("a.md", { "- [[Atlas]] here" })
        open(target)
        settle()
        refs.enter()
        vim.api.nvim_win_set_cursor(0, { 2, 0 }) -- the group of a.md
        vim.cmd("normal! zc")
        vim.cmd("normal q")
        vim.wait(50)
        local d = drawn()
        assert.is_true(has(d, "▸ a"), vim.inspect(d))
        assert.is_false(has(d, "[[Atlas]] here"))
    end)

    it("opens the line a row stands for", function()
        local target = note("Atlas.md", { "only line" })
        local other = note("a.md", { "first", "- [[Atlas]] here" })
        open(target)
        settle()
        refs.enter()
        vim.api.nvim_win_set_cursor(0, { 3, 0 })
        vim.cmd("execute \"normal \\<CR>\"")
        assert.are.same(other, vim.api.nvim_buf_get_name(0))
        assert.are.same(2, vim.api.nvim_win_get_cursor(0)[1])
        assert.are.same(1, #vim.api.nvim_list_wins())
    end)
end)

describe("linking a mention", function()
    before_each(function() setup() end)
    after_each(cleanup)

    local function view_for(target)
        open(target)
        settle()
        refs._test.state.sections.unlinked = false
        refs.enter()
        for buf, view in pairs(refs._test.views) do
            if buf == vim.fn.bufnr(target) then return view end
        end
    end

    local function row_of(view, role)
        for i, row in ipairs(view.model.rows) do
            if row.role == role then return i end
        end
    end

    it("writes the link where the name stands, keeping how it was written", function()
        local target = note("Atlas.md", { "body" })
        local other = note("b.md", { "keep", "the atlas was here and Atlas again" })
        local view = view_for(target)
        local i = row_of(view, "mention")
        assert.are.same(1, refs.link_rows(view, i, i))
        assert.are.same({ "keep", "the [[Atlas|atlas]] was here and Atlas again" }, vim.fn.readfile(other))
    end)

    it("is put back by u, which Vim's own undo could not do", function()
        local target = note("Atlas.md", { "body" })
        local other = note("b.md", { "Atlas one", "and Atlas two" })
        local view = view_for(target)
        local first, last
        for i, row in ipairs(view.model.rows) do
            if row.role == "mention" then
                first = first or i
                last = i
            end
        end
        assert.are.same(2, refs.link_rows(view, first, last))
        assert.are.same({ "[[Atlas]] one", "and [[Atlas]] two" }, vim.fn.readfile(other))
        vim.cmd("normal u")
        assert.are.same({ "Atlas one", "and Atlas two" }, vim.fn.readfile(other))
    end)

    it("leaves a line alone that changed since it was found", function()
        local target = note("Atlas.md", { "body" })
        local other = note("b.md", { "Atlas mentioned" })
        local view = view_for(target)
        vim.fn.writefile({ "Atlas mentioned, and edited since" }, other)
        local i = row_of(view, "mention")
        assert.are.same(0, refs.link_rows(view, i, i))
        assert.are.same({ "Atlas mentioned, and edited since" }, vim.fn.readfile(other))
    end)

    it("refuses a note with unsaved changes", function()
        local target = note("Atlas.md", { "body" })
        local other = note("b.md", { "Atlas mentioned" })
        vim.cmd("badd " .. vim.fn.fnameescape(other))
        local ob = vim.fn.bufnr(other)
        vim.fn.bufload(ob)
        vim.api.nvim_buf_set_lines(ob, 0, 0, false, { "unsaved" })
        local view = view_for(target)
        local i = row_of(view, "mention")
        assert.are.same(0, refs.link_rows(view, i, i))
        assert.are.same({ "Atlas mentioned" }, vim.fn.readfile(other))
    end)
end)
