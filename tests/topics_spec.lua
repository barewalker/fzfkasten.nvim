-- Topics (every line under a #tag) and tidying tags written two ways.
--
-- What has to hold: a tag is read only where it is a tag (not a link's
-- heading, a URL's fragment, an issue number); tags written two ways are
-- offered as one group, and codes that differ by a digit are not; a rewrite
-- changes only the tag and only in notes it may write, and undoes as one.

local config = require("fzfkasten.config")
local topics = require("fzfkasten.topics")
local utils = require("fzfkasten.utils")

local home

local function setup()
    home = vim.fn.resolve(vim.fn.tempname())
    vim.fn.mkdir(home, "p")
    config.setup({ home = home })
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

local function names(line)
    local out = {}
    for _, t in ipairs(topics.tags_in(line)) do out[#out + 1] = t.name end
    return out
end

describe("reading tags", function()
    before_each(setup)
    after_each(cleanup)

    it("reads tags, and not a link's heading, a URL's fragment, code or a number", function()
        assert.are.same({ "Atlas", "northwind" }, names("08:30 #Atlas weeding [[Atlas#setup]] (#northwind)"))
        assert.are.same({}, names("see https://x.org/p#part and `#define` and issue#12 and #12 and C#sharp"))
    end)
end)

describe("tags that look alike", function()
    before_each(setup)
    after_each(cleanup)

    local function groups(lines)
        note("a.md", lines)
        local out = {}
        for _, g in ipairs(topics.similar(topics.scan(utils.collection()))) do
            local forms = {}
            for _, f in ipairs(g.forms) do forms[#forms + 1] = f.form end
            table.sort(forms)
            out[#out + 1] = table.concat(forms, " ")
        end
        table.sort(out)
        return out
    end

    it("groups case, a typo and a year, and leaves different codes and short names apart", function()
        assert.are.same({
            "EXPO EXPO2026 EXPOS expo",
            "UNI uni",
            "acmecorp acmecrop",
        }, groups({
            "#UNI #uni #EXPO #expo #EXPOS #EXPO2026",
            "#acmecorp #acmecrop",
            "#B7-114 #B7-115 #CSI #CSV #Atlas",
        }))
    end)

    it("reads the group under the cursor off the buffer as edited", function()
        local lines = { "## expo", "#EXPO    6", "#expo    7", "#EXPO2026 12", "", "## x", "#x 1" }
        assert.are.same({ target = "expo", others = { "EXPO", "EXPO2026" } },
            topics.tidy_group_at(lines, 3))
        table.remove(lines, 4) -- dd'd out of the group
        assert.are.same({ target = "EXPO", others = { "expo" } }, topics.tidy_group_at(lines, 2))
        assert.is_nil(topics.tidy_group_at(lines, 1))
    end)

    it("reads the group past the lines listed under each spelling", function()
        local lines = { "## uni", "#UNI  2", "    2026-12-03 │ #UNI talk", "#uni  1", "    2026-12-01 │ #uni x", "" }
        assert.are.same({ target = "uni", others = { "UNI" } }, topics.tidy_group_at(lines, 4))
        -- A listed line is somewhere to go, not a spelling.
        assert.is_nil(topics.tidy_group_at(lines, 3))
    end)

    it("puts the cursor back on its line, or its group, when listed again", function()
        local old = { "help", "", "## uni", "#UNI  2", "    a │ #UNI x", "#uni  1", "    b │ #uni y", "", "## expo", "#EXPO 3" }
        -- The line is still there, further up: found by its text.
        local new = { "help", "", "## expo", "#EXPO 3", "", "## uni", "#UNI  2", "    a │ #UNI x", "#uni  1", "    b │ #uni y" }
        assert.are.same(10, topics.tidy_place(old, 7, new))
        -- Fixed by hand, so the line is gone: the group, if it is left.
        assert.are.same(7, topics.tidy_place(old, 7, { "help", "", "## expo", "#EXPO 3", "", "## uni", "#UNI  3", "#uni 0" }))
        -- The group is gone too: the first group, never a blank or the help.
        assert.are.same(4, topics.tidy_place(old, 7, { "help", "", "## expo", "#EXPO 3" }))
    end)

    it("shortens addresses in the listed lines", function()
        assert.are.same("- [ ] **asset** [03:04](…) #politics (…)",
            topics.shown_line("  - [ ] **asset** [03:04](https://x.fm/a/b.mp3#t=181) #politics (https://y.org)"))
    end)

    it("lists the lines each spelling is on, newest note first", function()
        note("2026-12-01.md", { "old #uni line" })
        note("2026-12-05.md", { "new #uni line #uni", "#UNI other" })
        local got = topics.usage(utils.collection(), { "uni", "UNI" })
        assert.are.same({ "new #uni line #uni", "old #uni line" },
            vim.tbl_map(function(u) return u.text end, got.uni))
        assert.are.same(1, #got.UNI)
        assert.are.same(2, got.UNI[1].lnum)
    end)
end)

describe("rewriting tags", function()
    before_each(setup)
    after_each(cleanup)

    it("rewrites only the tag, in every note, and undoes as one", function()
        local a = note("a.md", { "#uni meeting [[uni#notes]] #unix", "plain uni" })
        local b = note("b.md", { "- [ ] call #uni ^abc123" })
        local n = topics.merge({ "uni" }, "UNI")
        assert.are.same(2, n)
        assert.are.same({ "#UNI meeting [[uni#notes]] #unix", "plain uni" }, vim.fn.readfile(a))
        assert.are.same({ "- [ ] call #UNI ^abc123" }, vim.fn.readfile(b))
        assert.are.same(2, topics.undo())
        assert.are.same({ "#uni meeting [[uni#notes]] #unix", "plain uni" }, vim.fn.readfile(a))
        assert.are.same({ "- [ ] call #uni ^abc123" }, vim.fn.readfile(b))
    end)

    it("leaves a note with unsaved changes alone, and names it", function()
        local a = note("a.md", { "#uni" })
        vim.cmd("edit " .. vim.fn.fnameescape(a))
        vim.api.nvim_buf_set_lines(0, 0, 0, false, { "unsaved" })
        local n, skipped = topics.merge({ "uni" }, "UNI")
        assert.are.same(0, n)
        assert.are.same({ a }, skipped)
        assert.are.same({ "#uni" }, vim.fn.readfile(a))
    end)

    it("does not undo a line edited since", function()
        local a = note("a.md", { "#uni" })
        topics.merge({ "uni" }, "UNI")
        vim.fn.writefile({ "#UNI and more" }, a)
        assert.are.same(0, topics.undo())
        assert.are.same({ "#UNI and more" }, vim.fn.readfile(a))
    end)

    it("undoes rewrites one at a time, newest first", function()
        local a = note("a.md", { "#uni #expo" })
        topics.merge({ "uni" }, "UNI")
        topics.merge({ "expo" }, "EXPO")
        assert.are.same({ "#UNI #EXPO" }, vim.fn.readfile(a))
        topics.undo()
        assert.are.same({ "#UNI #expo" }, vim.fn.readfile(a))
        topics.undo()
        assert.are.same({ "#uni #expo" }, vim.fn.readfile(a))
        assert.is_nil(topics.undo())
    end)

    it("shows, for each spelling, how many lines and the newest one", function()
        note("2026-12-01.md", { "old #uni line" })
        note("2026-12-05.md", { "new #uni line", "#politics here" })
        local got = topics.samples({ "uni", "politics" })
        assert.are.same(2, got.uni.count)
        assert.are.same("2026-12-05", got.uni.note)
        assert.are.same("new #uni line", got.uni.text)
        assert.are.same(1, got.politics.count)
    end)

    it("adds a tag before a block id", function()
        assert.are.same("mail to Lee #rulerkit ^abc123", topics.add_tag("mail to Lee ^abc123", "#rulerkit"))
        assert.are.same("mail #rulerkit", topics.add_tag("mail  ", "#rulerkit"))
    end)
end)

describe("a topic", function()
    before_each(setup)
    after_each(cleanup)

    it("gathers tagged and linked lines newest day first, and lines naming it apart", function()
        note("2026-12-01.md", { "09:00 #RulerKit test", "- [[rulerkit]] call", "  - child" })
        note("2026-12-03.md", { "10:00 #rulerkit #lab ship" })
        note("2026-12-02.md", { "mail about rulerkit spec", "rulerkiter is another word" })
        note("rulerkit.md", { "rulerkit is the tool" })
        local m = topics.build(utils.collection(), "#rulerkit")
        local function at(hits)
            local out = {}
            for _, h in ipairs(hits) do out[#out + 1] = h.note.rel .. ":" .. h.lnum end
            return out
        end
        assert.are.same({ "2026-12-03.md:1", "2026-12-01.md:1", "2026-12-01.md:2" }, at(m.tagged))
        -- The note named for the topic is the topic, not a mention of it.
        assert.are.same({ "2026-12-02.md:1" }, at(m.untagged))
        assert.are.same({ { form = "lab", count = 1 } }, m.with)
    end)

    it("takes the note named for the topic as its note, and lists notes tagged as a whole", function()
        note("Globex.md", { "# Globex", "Summary written by hand", "#globex" })
        note("acme.md", { "Acme opening line", "", "# Tag", "#globex #garden" })
        note("2026-12-03.md", { "08:30 #globex weeding" })
        local m = topics.build(utils.collection(), "globex")
        assert.are.same("Globex.md", m.own.rel)
        assert.are.same({ "acme.md" }, vim.tbl_map(function(h) return h.note.rel end, m.notes))
        -- Neither the summary's lines nor a note's tag line are lines under it.
        assert.are.same({ "2026-12-03.md" }, vim.tbl_map(function(h) return h.note.rel end, m.tagged))
    end)

    it("lists a note tagged in its frontmatter as tagged whole, not as an untagged line", function()
        note("beta.md", { "---", "tags: [globex]", "---", "Beta" })
        note("gamma.md", { "---", "tags:", "  - globex", "---", "Gamma" })
        note("2026-12-03.md", { "08:30 #globex weeding" })
        local m = topics.build(utils.collection(), "globex")
        local rels = vim.tbl_map(function(h) return h.note.rel end, m.notes)
        table.sort(rels)
        assert.are.same({ "beta.md", "gamma.md" }, rels)
        assert.are.same({}, m.untagged)
        assert.are.same({ "2026-12-03.md" }, vim.tbl_map(function(h) return h.note.rel end, m.tagged))
    end)

    it("follows a tag to its note when there is one, and to the topic when not", function()
        local own = note("Globex.md", { "# Globex" })
        note("2026-12-03.md", { "08:30 #globex weeding #initech" })
        assert.is_true(topics.follow("globex"))
        assert.are.same("fzfkasten://read/Globex", vim.api.nvim_buf_get_name(0))
        assert.is_truthy(own)
        assert.is_true(topics.follow("initech"))
        assert.are.same("fzfkasten://topic/initech", vim.api.nvim_buf_get_name(0))
    end)

    it("shows the children of a tagged list item, and t tags an untagged line", function()
        note("2026-12-01.md", { "- #rulerkit call", "  - child" })
        local plain = note("2026-12-02.md", { "mail about rulerkit" })
        assert.is_true(topics.open("rulerkit"))
        local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
        assert.truthy(vim.tbl_contains(lines, "  - child"))
        local row
        for i, l in ipairs(lines) do if l == "mail about rulerkit" then row = i end end
        vim.api.nvim_win_set_cursor(0, { row, 0 })
        -- Coloured as a note: markdown, and a task's marks.
        assert.is_true(vim.b.fzfkasten_note)
        assert.is_true(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] ~= nil
            or not pcall(vim.treesitter.language.inspect, "markdown"))
        vim.api.nvim_feedkeys("t", "x", false)
        assert.are.same({ "mail about rulerkit #rulerkit" }, vim.fn.readfile(plain))
    end)
end)
